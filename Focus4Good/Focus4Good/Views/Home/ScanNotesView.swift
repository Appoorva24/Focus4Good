import AVFoundation
import PhotosUI
import SwiftUI
import UIKit
import Vision
import VisionKit

// MARK: - Scan Notes View
/// Uses Apple VisionKit (`VNDocumentCameraViewController`) or Photos (`PhotosPicker`)
/// paired with Vision (`VNRecognizeTextRequest`) to scan handwritten notes and parse
/// structured task drafts for explicit user review before saving.

struct ScanNotesView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var showDocumentScanner = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isProcessing = false
    @State private var parsedTasks: [ScannedTask] = []
    @State private var showReview = false
    @State private var scanError: String?
    @State private var showCameraPermissionAlert = false

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.pageGradient.ignoresSafeArea()

                VStack(spacing: 28) {
                    Spacer()

                    ZStack {
                        Circle()
                            .fill(AppTheme.orange.opacity(0.12))
                            .frame(width: 120, height: 120)
                        Image(systemName: "doc.text.viewfinder")
                            .font(.system(size: 52))
                            .foregroundStyle(AppTheme.orange)
                    }

                    VStack(spacing: 10) {
                        Text("Scan Handwritten Notes")
                            .font(.title2.bold())
                            .foregroundStyle(AppTheme.warmTextPrimary)

                        Text("Scan a handwritten task list or import a photo.\nDates, times, and durations are detected for your review.")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.warmTextSecondary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)
                    }
                    .padding(.horizontal, 24)

                    if isProcessing {
                        HStack(spacing: 10) {
                            ProgressView()
                                .tint(AppTheme.orange)
                            Text("Recognizing handwriting…")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(AppTheme.warmTextSecondary)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.85))
                                .shadow(color: AppTheme.orange.opacity(0.08), radius: 6, y: 2)
                        )
                    }

                    if let error = scanError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }

                    Spacer()

                    VStack(spacing: 12) {
                        Button {
                            handleCameraScanTap()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "camera.fill")
                                    .font(.title3)
                                Text("Open Camera Scanner")
                                    .font(.headline)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 56)
                            .background(
                                Capsule().fill(
                                    LinearGradient(
                                        colors: [AppTheme.orange, Color(hex: "F4845F")],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                            )
                            .shadow(color: AppTheme.orange.opacity(0.3), radius: 10, y: 4)
                        }
                        .disabled(isProcessing)

                        PhotosPicker(
                            selection: $selectedPhotoItem,
                            matching: .images,
                            photoLibrary: .shared()
                        ) {
                            HStack(spacing: 8) {
                                Image(systemName: "photo.on.rectangle")
                                    .font(.subheadline.weight(.semibold))
                                Text("Choose Photo from Library")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .foregroundStyle(AppTheme.orange)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(
                                Capsule()
                                    .fill(AppTheme.orange.opacity(0.08))
                                    .overlay(
                                        Capsule()
                                            .stroke(AppTheme.orange.opacity(0.6), lineWidth: 1.5)
                                    )
                            )
                        }
                        .disabled(isProcessing)
                    }
                    .padding(.horizontal, 32)
                    .padding(.bottom, 40)
                }
            }
            .navigationTitle("Scan Notes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(AppTheme.warmTextSecondary)
                }
            }
            .sheet(isPresented: $showDocumentScanner) {
                DocumentScannerView(
                    onProcessingStateChange: { processing in
                        isProcessing = processing
                    },
                    onComplete: { lines in
                        processRecognizedLines(lines)
                    },
                    onCancel: {
                        isProcessing = false
                    },
                    onError: { error in
                        isProcessing = false
                        scanError = "Camera scan failed: \(error.localizedDescription)"
                    }
                )
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task { await processSelectedPhoto(newItem) }
            }
            .alert("Camera Access Needed", isPresented: $showCameraPermissionAlert) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Allow camera access in Settings to scan handwritten notes, or choose an existing photo from your library.")
            }
            .navigationDestination(isPresented: $showReview) {
                ScannedTasksReviewView(scannedTasks: $parsedTasks, onDismissAll: {
                    dismiss()
                })
            }
        }
    }

    // MARK: - Camera & Photo Handling

    private func handleCameraScanTap() {
        scanError = nil

        guard VNDocumentCameraViewController.isSupported else {
            scanError = "Document camera scanning isn't supported on this device. Try choosing a photo from your library instead."
            return
        }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            showDocumentScanner = true
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                Task { @MainActor in
                    if granted {
                        showDocumentScanner = true
                    } else {
                        scanError = "Camera access was declined. You can enable it in Settings or import a photo."
                    }
                }
            }
        case .denied, .restricted:
            showCameraPermissionAlert = true
        @unknown default:
            scanError = "Camera access is unavailable on this device."
        }
    }

    private func processSelectedPhoto(_ item: PhotosPickerItem) async {
        scanError = nil
        isProcessing = true
        defer {
            isProcessing = false
            selectedPhotoItem = nil
        }

        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                scanError = "Could not load the selected image. Please try another photo."
                return
            }

            let lines = try await VisionTextRecognizer.recognizeLines(from: image)
            processRecognizedLines(lines)
        } catch {
            scanError = "Failed to read handwritten text: \(error.localizedDescription)"
        }
    }

    private func processRecognizedLines(_ lines: [RecognizedTextLine]) {
        let tasks = HandwrittenTaskParser.parse(lines: lines)
        if tasks.isEmpty {
            scanError = "No clear tasks were recognized. Try brighter lighting or clearer handwriting."
        } else {
            scanError = nil
            parsedTasks = tasks
            showReview = true
        }
    }
}

// MARK: - Recognized Line & Scanned Task Draft Model

struct RecognizedTextLine: Equatable {
    var text: String
    var confidence: Float
}

struct ScannedTask: Identifiable {
    let id = UUID()
    var title: String
    var rawText: String
    var scheduledDate: Date?
    var scheduledTime: Date?
    var estimatedDuration: Int?
    var priority: UserTask.Priority = .none
    var difficulty: UserTask.Difficulty = .none
    var confidence: Float = 1.0
    var reviewHints: [String] = []
    var isSelected: Bool = true

    var needsReview: Bool {
        !reviewHints.isEmpty
    }
}

// MARK: - Vision Text Recognition Helper

enum VisionTextRecognizer {
    static func recognizeLines(from image: UIImage) async throws -> [RecognizedTextLine] {
        guard let cgImage = image.cgImage else { return [] }

        return try await withCheckedThrowingContinuation { continuation in
            let lock = NSLock()
            var hasResumed = false
            let safeResume: (Result<[RecognizedTextLine], Error>) -> Void = { result in
                lock.lock()
                defer { lock.unlock() }
                guard !hasResumed else { return }
                hasResumed = true
                continuation.resume(with: result)
            }

            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    safeResume(.failure(error))
                    return
                }

                let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
                let lines: [RecognizedTextLine] = observations.compactMap { obs in
                    guard let top = obs.topCandidates(1).first else { return nil }
                    return RecognizedTextLine(text: top.string, confidence: top.confidence)
                }
                safeResume(.success(lines))
            }

            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: cgImageOrientation(for: image), options: [:])
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try handler.perform([request])
                } catch {
                    safeResume(.failure(error))
                }
            }
        }
    }

    private static func cgImageOrientation(for image: UIImage) -> CGImagePropertyOrientation {
        switch image.imageOrientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}

// MARK: - Handwritten Note Parser

enum HandwrittenTaskParser {

    static func parse(lines: [RecognizedTextLine], referenceDate: Date = Date(), calendar: Calendar = .current) -> [ScannedTask] {
        var expanded: [RecognizedTextLine] = []
        for entry in lines {
            for subline in entry.text.components(separatedBy: .newlines) {
                expanded.append(RecognizedTextLine(text: subline, confidence: entry.confidence))
            }
        }

        var results: [ScannedTask] = []
        var sectionDate: Date?
        var sectionDateNote: String?

        for line in expanded {
            let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 else { continue }

            // Check if the line is purely a date header (e.g. "Today:", "Tomorrow:", "May 12:")
            if trimmed.hasSuffix(":"), let headerDate = extractStandaloneDateHeader(from: trimmed, referenceDate: referenceDate, calendar: calendar) {
                sectionDate = headerDate
                sectionDateNote = "Date taken from heading — please verify"
                continue
            }

            // Skip generic non-task headings like "Tasks:" or "To do:"
            if trimmed.hasSuffix(":"), trimmed.split(separator: " ").count <= 2 {
                continue
            }

            if var draft = parseSingleLine(
                trimmed,
                confidence: line.confidence,
                referenceDate: referenceDate,
                calendar: calendar
            ) {
                if draft.scheduledDate == nil, let sectionDate {
                    draft.scheduledDate = sectionDate
                    if let sectionDateNote {
                        draft.reviewHints.append(sectionDateNote)
                    }
                }
                results.append(draft)
            }
        }

        return results
    }

    static func parseSingleLine(
        _ rawLine: String,
        confidence: Float,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> ScannedTask? {
        var working = stripListPrefix(from: rawLine)
        guard working.count >= 2 else { return nil }

        var reviewHints: [String] = []
        if confidence < 0.60 {
            reviewHints.append("Low handwriting clarity")
        }

        // 1. Duration (e.g. "1h 30m", "1.5 hrs", "45 min", "30m")
        var estimatedDuration: Int?
        if let durationMatch = extractDuration(from: &working) {
            estimatedDuration = durationMatch
        }

        // 2. Priority / Difficulty tags (only explicit tags/parentheses/trailing markers)
        let (priority, difficulty) = extractMetadataTags(from: &working)

        // 3. Time (e.g. "at 4:30 pm", "9am", "14:30", "4:30")
        let timeExtraction = extractTime(from: &working, referenceDate: referenceDate, calendar: calendar)
        if timeExtraction.ambiguousMeridiem {
            reviewHints.append("Confirm AM/PM")
        }

        // 4. Date (e.g. "today", "tomorrow", "Friday", "12/05", "May 12")
        let dateExtraction = extractDate(from: &working, referenceDate: referenceDate, calendar: calendar)
        if dateExtraction.ambiguousFormat {
            reviewHints.append("Confirm date format")
        }

        // 5. Clean leftover boundary punctuation in title
        let cleanedTitle = cleanTaskTitle(working)
        guard !cleanedTitle.isEmpty, cleanedTitle.count >= 2 else { return nil }

        if cleanedTitle.count <= 3 || cleanedTitle.contains("?") || cleanedTitle.contains("\u{FFFD}") {
            reviewHints.append("Verify task name")
        }

        return ScannedTask(
            title: cleanedTitle,
            rawText: rawLine,
            scheduledDate: dateExtraction.date,
            scheduledTime: timeExtraction.time,
            estimatedDuration: estimatedDuration,
            priority: priority,
            difficulty: difficulty,
            confidence: confidence,
            reviewHints: reviewHints,
            isSelected: true
        )
    }

    // MARK: - Field Extractors

    private static func stripListPrefix(from input: String) -> String {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns = [
            #"^(?:\[[ xX\.\checkmark]?\]\s*)"#,
            #"^[•\-\–\—\*>\□☐☑✓✔]+\s*"#,
            #"^\d{1,2}[\.\)\-]\s*"#
        ]
        var changed = true
        while changed {
            changed = false
            for pattern in patterns {
                if let range = text.range(of: pattern, options: .regularExpression) {
                    text = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    changed = true
                }
            }
        }
        return text
    }

    private static func extractDuration(from text: inout String) -> Int? {
        // Compound hours + minutes: "1h 30m", "1 hr 15 min"
        let compoundPattern = #"(?i)\b(\d+(?:\.\d+)?)\s*(?:hrs?|hours?|h)\s*(?:(\d{1,2})\s*(?:mins?|minutes?|m))?\b"#
        if let regex = try? NSRegularExpression(pattern: compoundPattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) {
            let fullRange = Range(match.range, in: text)
            let hoursStr = Range(match.range(at: 1), in: text).map { String(text[$0]) }
            let minsStr = Range(match.range(at: 2), in: text).map { String(text[$0]) }

            if let hours = hoursStr.flatMap(Double.init) {
                let extraMins = minsStr.flatMap(Int.init) ?? 0
                let total = Int((hours * 60).rounded()) + extraMins
                if (5...480).contains(total), let fullRange {
                    text.removeSubrange(fullRange)
                    return total
                }
            }
        }

        // Minutes only: "45 min", "30 mins", "25m"
        let minutePattern = #"(?i)\b(\d{1,3})\s*(?:minutes?|mins?|m)\b"#
        if let regex = try? NSRegularExpression(pattern: minutePattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) {
            let fullRange = Range(match.range, in: text)
            let minsStr = Range(match.range(at: 1), in: text).map { String(text[$0]) }
            if let mins = minsStr.flatMap(Int.init), (5...480).contains(mins), let fullRange {
                text.removeSubrange(fullRange)
                return mins
            }
        }

        return nil
    }

    private static func extractMetadataTags(from text: inout String) -> (UserTask.Priority, UserTask.Difficulty) {
        var priority: UserTask.Priority = .none
        var difficulty: UserTask.Difficulty = .none

        let tagRules: [(pattern: String, priority: UserTask.Priority?, difficulty: UserTask.Difficulty?)] = [
            (#"(?i)(?:\(|\[|,|\-|\s|^)(?:high\s*priority|!high|#high|\(high\)|\[high\])(?:\)|\]|\s|$)"#, .high, nil),
            (#"(?i)(?:\(|\[|,|\-|\s|^)(?:medium\s*priority|!medium|#medium)(?:\)|\]|\s|$)"#, .medium, nil),
            (#"(?i)(?:\(|\[|,|\-|\s|^)(?:low\s*priority|!low|#low)(?:\)|\]|\s|$)"#, .low, nil),
            (#"(?i)(?:\(|\[|,|\-\s*|#)(easy)(?:\)|\]|\s|$)"#, nil, .easy),
            (#"(?i)(?:\(|\[|,|\-\s*|#)(hard)(?:\)|\]|\s|$)"#, nil, .hard),
            (#"(?i)(?:\(|\[|,|\-\s*|#)(medium)(?:\)|\]|\s|$)"#, nil, .medium)
        ]

        for rule in tagRules {
            if let regex = try? NSRegularExpression(pattern: rule.pattern),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let range = Range(match.range, in: text) {
                if let p = rule.priority, priority == .none { priority = p }
                if let d = rule.difficulty, difficulty == .none { difficulty = d }
                text.removeSubrange(range)
            }
        }

        return (priority, difficulty)
    }

    private static func extractTime(
        from text: inout String,
        referenceDate: Date,
        calendar: Calendar
    ) -> (time: Date?, ambiguousMeridiem: Bool) {
        // 1. Explicit AM/PM with minutes: "4:30 pm", "at 9:15am"
        let amPmMinPattern = #"(?i)(?:\b(?:at|@)\s+)?\b(\d{1,2})[:\.](\d{2})\s*(am|pm)\b"#
        if let result = matchTimeRegex(amPmMinPattern, in: &text, hasAmPm: true, hasMinutes: true, referenceDate: referenceDate, calendar: calendar) {
            return (result.time, false)
        }

        // 2. Explicit AM/PM hour only: "9am", "at 4 pm"
        let amPmHourPattern = #"(?i)(?:\b(?:at|@)\s+)?\b(\d{1,2})\s*(am|pm)\b"#
        if let result = matchTimeRegex(amPmHourPattern, in: &text, hasAmPm: true, hasMinutes: false, referenceDate: referenceDate, calendar: calendar) {
            return (result.time, false)
        }

        // 3. 24-hour or ambiguous HH:MM: "14:30", "09:00", "4:30"
        let bareTimePattern = #"(?i)(?:\b(?:at|@)\s+)?\b([01]?\d|2[0-3]):([0-5]\d)\b"#
        if let result = matchTimeRegex(bareTimePattern, in: &text, hasAmPm: false, hasMinutes: true, referenceDate: referenceDate, calendar: calendar) {
            let hour = calendar.component(.hour, from: result.time)
            let isAmbiguous = (1...12).contains(hour) && !result.hadLeadingZero
            return (result.time, isAmbiguous)
        }

        return (nil, false)
    }

    private static func matchTimeRegex(
        _ pattern: String,
        in text: inout String,
        hasAmPm: Bool,
        hasMinutes: Bool,
        referenceDate: Date,
        calendar: Calendar
    ) -> (time: Date, hadLeadingZero: Bool)? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let fullRange = Range(match.range, in: text),
              let hourRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        let hourString = String(text[hourRange])
        guard var hour = Int(hourString) else { return nil }
        let hadLeadingZero = hourString.count == 2 && hourString.hasPrefix("0")

        let minute: Int
        if hasMinutes, let minRange = Range(match.range(at: 2), in: text), let m = Int(text[minRange]) {
            minute = m
        } else {
            minute = 0
        }

        guard minute >= 0 && minute < 60 else { return nil }

        if hasAmPm {
            let meridiemIdx = hasMinutes ? 3 : 2
            guard (1...12).contains(hour),
                  let amPmRange = Range(match.range(at: meridiemIdx), in: text) else { return nil }
            let meridiem = text[amPmRange].lowercased()
            if meridiem == "pm" && hour < 12 { hour += 12 }
            if meridiem == "am" && hour == 12 { hour = 0 }
        } else {
            guard (0...23).contains(hour) else { return nil }
        }

        guard let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: referenceDate) else {
            return nil
        }
        text.removeSubrange(fullRange)
        return (date, hadLeadingZero)
    }

    private static func extractStandaloneDateHeader(from line: String, referenceDate: Date, calendar: Calendar) -> Date? {
        var mutable = String(line.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        let extracted = extractDate(from: &mutable, referenceDate: referenceDate, calendar: calendar)
        if let date = extracted.date, cleanTaskTitle(mutable).isEmpty {
            return date
        }
        return nil
    }

    private static func extractDate(
        from text: inout String,
        referenceDate: Date,
        calendar: Calendar
    ) -> (date: Date?, ambiguousFormat: Bool) {
        let startOfToday = calendar.startOfDay(for: referenceDate)

        // 1. Relative keywords
        let relativePatterns: [(pattern: String, dayOffset: Int)] = [
            (#"(?i)(?:\b(?:on|for)\s+)?\btoday\b"#, 0),
            (#"(?i)(?:\b(?:on|for)\s+)?\b(?:tomorrow|tmrw|tmr)\b"#, 1)
        ]
        for rule in relativePatterns {
            if let regex = try? NSRegularExpression(pattern: rule.pattern),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let range = Range(match.range, in: text),
               let resolved = calendar.date(byAdding: .day, value: rule.dayOffset, to: startOfToday) {
                text.removeSubrange(range)
                return (resolved, false)
            }
        }

        // 2. Weekday names (Sunday=1...Saturday=7)
        let weekdays: [(pattern: String, weekday: Int)] = [
            (#"(?i)(?:\b(?:on|next)\s+)?\b(?:sunday|sun)\b"#, 1),
            (#"(?i)(?:\b(?:on|next)\s+)?\b(?:monday|mon)\b"#, 2),
            (#"(?i)(?:\b(?:on|next)\s+)?\b(?:tuesday|tue|tues)\b"#, 3),
            (#"(?i)(?:\b(?:on|next)\s+)?\b(?:wednesday|wed)\b"#, 4),
            (#"(?i)(?:\b(?:on|next)\s+)?\b(?:thursday|thu|thur|thurs)\b"#, 5),
            (#"(?i)(?:\b(?:on|next)\s+)?\b(?:friday|fri)\b"#, 6),
            (#"(?i)(?:\b(?:on|next)\s+)?\b(?:saturday|sat)\b"#, 7)
        ]
        for rule in weekdays {
            if let regex = try? NSRegularExpression(pattern: rule.pattern),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let range = Range(match.range, in: text) {
                let matchedText = text[range].lowercased()
                let isNext = matchedText.contains("next")
                let currentWeekday = calendar.component(.weekday, from: startOfToday)
                var delta = rule.weekday - currentWeekday
                if delta < 0 { delta += 7 }
                if isNext && delta < 7 { delta += 7 }
                if let resolved = calendar.date(byAdding: .day, value: delta, to: startOfToday) {
                    text.removeSubrange(range)
                    return (resolved, false)
                }
            }
        }

        // 3. Explicit numeric date (MM/dd or MM/dd/yyyy)
        let numericDatePattern = #"(?:\b(?:on|due)\s+)?\b(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?\b"#
        if let regex = try? NSRegularExpression(pattern: numericDatePattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let fullRange = Range(match.range, in: text),
           let firstRange = Range(match.range(at: 1), in: text),
           let secondRange = Range(match.range(at: 2), in: text),
           let first = Int(text[firstRange]),
           let second = Int(text[secondRange]) {

            var year = calendar.component(.year, from: startOfToday)
            if let yearRange = Range(match.range(at: 3), in: text), let parsedYear = Int(text[yearRange]) {
                year = parsedYear < 100 ? 2000 + parsedYear : parsedYear
            }

            // Support M/D (default) or D/M when M > 12
            let month: Int
            let day: Int
            var ambiguous = false
            if (1...12).contains(first) && (1...31).contains(second) {
                month = first
                day = second
                if second <= 12 && first != second {
                    ambiguous = true
                }
            } else if first > 12 && (1...31).contains(first) && (1...12).contains(second) {
                month = second
                day = first
            } else {
                return (nil, false)
            }

            var comps = DateComponents(year: year, month: month, day: day)
            if let date = calendar.date(from: comps) {
                let normalized = calendar.startOfDay(for: date)
                // If year wasn't specified and date is >30 days in the past, roll forward a year
                if match.range(at: 3).location == NSNotFound,
                   let daysAgo = calendar.dateComponents([.day], from: normalized, to: startOfToday).day,
                   daysAgo > 30 {
                    comps.year = year + 1
                    if let nextYearDate = calendar.date(from: comps) {
                        text.removeSubrange(fullRange)
                        return (calendar.startOfDay(for: nextYearDate), ambiguous)
                    }
                }
                text.removeSubrange(fullRange)
                return (normalized, ambiguous)
            }
        }

        // 4. Month-name dates via NSDataDetector (e.g. "May 12", "12 Jun")
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) {
            let matches = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
            if let match = matches.first,
               let date = match.date,
               let range = Range(match.range, in: text) {
                text.removeSubrange(range)
                return (calendar.startOfDay(for: date), false)
            }
        }

        return (nil, false)
    }

    private static func cleanTaskTitle(_ input: String) -> String {
        var cleaned = input
        // Remove empty brackets/parentheses left behind after token extraction
        cleaned = cleaned.replacingOccurrences(of: #"\(\s*\)|\[\s*\]"#, with: " ", options: .regularExpression)
        // Collapse repeated spaces
        cleaned = cleaned.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        // Trim stray separators & whitespace from start/end
        let trimSet = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–—,.;:|/@"))
        cleaned = cleaned.trimmingCharacters(in: trimSet)
        // Strip dangling prepositions at end like "Call Mom at" or "Submit report on"
        if let trailingPrep = cleaned.range(of: #"(?i)\s+(?:at|on|for|by|@)$"#, options: .regularExpression) {
            cleaned.removeSubrange(trailingPrep)
            cleaned = cleaned.trimmingCharacters(in: trimSet)
        }
        return cleaned
    }
}

// MARK: - Document Scanner (VNDocumentCameraViewController wrapper)

struct DocumentScannerView: UIViewControllerRepresentable {
    var onProcessingStateChange: (Bool) -> Void
    var onComplete: ([RecognizedTextLine]) -> Void
    var onCancel: () -> Void
    var onError: (Error) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentScannerView

        init(_ parent: DocumentScannerView) {
            self.parent = parent
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFinishWith scan: VNDocumentCameraScan
        ) {
            controller.dismiss(animated: true)
            parent.onProcessingStateChange(true)

            Task {
                do {
                    var allLines: [RecognizedTextLine] = []
                    for pageIndex in 0..<scan.pageCount {
                        let image = scan.imageOfPage(at: pageIndex)
                        let lines = try await VisionTextRecognizer.recognizeLines(from: image)
                        allLines.append(contentsOf: lines)
                    }
                    await MainActor.run {
                        parent.onProcessingStateChange(false)
                        parent.onComplete(allLines)
                    }
                } catch {
                    await MainActor.run {
                        parent.onProcessingStateChange(false)
                        parent.onError(error)
                    }
                }
            }
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            controller.dismiss(animated: true)
            parent.onCancel()
        }

        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController,
            didFailWithError error: Error
        ) {
            controller.dismiss(animated: true)
            parent.onError(error)
        }
    }
}

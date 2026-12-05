import Foundation
import Speech
import AVFoundation
import Observation

@Observable
@MainActor
final class SpeechRecognizer {

    var transcript: String = ""
    var isListening: Bool = false
    var errorMessage: String?
    var isPermissionError: Bool = false

    // MARK: - Legacy SFSpeechRecognizer State
    private var recognizer: SFSpeechRecognizer?
    private var audioEngine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    // MARK: - iOS 26+ SpeechAnalyzer State (Any stored property holds type-erased Any? for iOS 18 compatibility)
    private var modernInputContinuation: Any?
    private var modernAnalyzer: Any?
    private var modernResultsTask: Task<Void, Never>?
    private var isUsingModernAnalyzer = false

    // MARK: - Lifecycle State
    private var activeSessionID = UUID()
    private var isStarting = false
    private var isStoppingManually = false
    private var hasRetriedWithUSLocale = false
    private var hasRetriedOnDevice = false
    private var stopGraceTask: Task<Void, Never>?

    init() {
        recognizer = Self.makeAvailableRecognizer(preferUSFirst: Self.isSimulator)
    }

    private static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    private static func makeAvailableRecognizer(preferUSFirst: Bool) -> SFSpeechRecognizer? {
        let localeIdentifiers: [String] = preferUSFirst
            ? ["en-US", Locale.current.identifier, "en-IN", "en-GB"]
            : [Locale.current.identifier, "en-IN", "en-US", "en-GB"]

        var seen = Set<String>()
        var candidates: [SFSpeechRecognizer] = []
        for id in localeIdentifiers {
            let normalized = id.replacingOccurrences(of: "_", with: "-")
            guard !seen.contains(normalized) else { continue }
            seen.insert(normalized)
            if let rec = SFSpeechRecognizer(locale: Locale(identifier: id)) {
                candidates.append(rec)
            }
        }

        if let available = candidates.first(where: { $0.isAvailable }) {
            return available
        }
        return candidates.first
    }

    // MARK: - Controls

    func startListening() {
        guard !isStarting else { return }
        isStarting = true
        errorMessage = nil
        isPermissionError = false
        transcript = ""
        hasRetriedWithUSLocale = false
        hasRetriedOnDevice = false

        Task { @MainActor in
            defer { self.isStarting = false }

            guard await requestSpeechPermission(),
                  await requestMicrophonePermission() else { return }

            await startBestAvailablePipeline()
        }
    }

    func stopListening() {
        guard isListening || audioEngine != nil || task != nil || isUsingModernAnalyzer else { return }
        isStoppingManually = true
        isListening = false

        if isUsingModernAnalyzer {
            if #available(iOS 26.0, *) {
                stopModernAnalyzerGracefully()
                return
            }
        }

        stopAudioEngineOnly()
        request?.endAudio()

        let stoppingSessionID = activeSessionID
        stopGraceTask?.cancel()
        stopGraceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 750_000_000)
            guard let self, self.activeSessionID == stoppingSessionID else { return }
            self.teardownRecognitionTaskAndSession()
        }
    }

    func cancelListening() {
        isStoppingManually = true
        isListening = false
        activeSessionID = UUID()
        stopGraceTask?.cancel()
        stopGraceTask = nil
        teardownAll()
    }

    private func stopAudioEngineOnly() {
        if let engine = audioEngine {
            if engine.isRunning {
                engine.stop()
            }
            engine.inputNode.removeTap(onBus: 0)
        }
        audioEngine = nil
    }

    private func teardownRecognitionTaskAndSession() {
        stopGraceTask?.cancel()
        stopGraceTask = nil
        task?.finish()
        task = nil
        request = nil
        isListening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func teardownAll() {
        stopGraceTask?.cancel()
        stopGraceTask = nil
        stopAudioEngineOnly()

        if #available(iOS 26.0, *) {
            (modernInputContinuation as? AsyncStream<AnalyzerInput>.Continuation)?.finish()
            modernInputContinuation = nil
            modernResultsTask?.cancel()
            modernResultsTask = nil
            if let analyzer = modernAnalyzer as? SpeechAnalyzer {
                Task { await analyzer.cancelAndFinishNow() }
            }
            modernAnalyzer = nil
        }
        isUsingModernAnalyzer = false

        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isListening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Permissions

    private func requestSpeechPermission() async -> Bool {
        let currentStatus = SFSpeechRecognizer.authorizationStatus()
        let status: SFSpeechRecognizerAuthorizationStatus
        if currentStatus == .notDetermined {
            status = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
        } else {
            status = currentStatus
        }

        switch status {
        case .authorized:
            return true
        case .denied, .restricted:
            isPermissionError = true
            errorMessage = "Speech recognition is denied. Please enable it in Settings → Privacy & Security → Speech Recognition."
            return false
        default:
            isPermissionError = true
            errorMessage = "Speech recognition is not available on this device."
            return false
        }
    }

    private func requestMicrophonePermission() async -> Bool {
        let granted = await AVAudioApplication.requestRecordPermission()
        if !granted {
            isPermissionError = true
            errorMessage = "Microphone access is denied. Please enable it in Settings → Privacy & Security → Microphone."
        }
        return granted
    }

    // MARK: - Pipeline Selection

    private func startBestAvailablePipeline() async {
        teardownAll()
        let sessionID = UUID()
        activeSessionID = sessionID
        isStoppingManually = false

        // Stop any conflicting in-app playback/TTS before claiming microphone input.
        ASMRAudioService.shared.stop()
        DeepFocusAudioService.shared.stop()
        BreatheAudioService.shared.stopAll()
        JPMRAudioService.shared.stopAll()

        if #available(iOS 26.0, *) {
            if await tryStartModernSpeechAnalyzer(sessionID: sessionID) {
                return
            }
            guard activeSessionID == sessionID else { return }
        }

        beginLegacyRecording(sessionID: sessionID, forceUSLocale: false, forceOnDevice: false)
    }

    // MARK: - Tier 1: iOS 26+ On-Device SpeechAnalyzer + SpeechTranscriber (No API Key)

    @available(iOS 26.0, *)
    private func tryStartModernSpeechAnalyzer(sessionID: UUID) async -> Bool {
        guard SpeechTranscriber.isAvailable else { return false }

        var supportedLocale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current)
        if supportedLocale == nil {
            supportedLocale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US"))
        }
        guard let locale = supportedLocale else { return false }

        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        let status = await AssetInventory.status(forModules: [transcriber])
        if status == .unsupported {
            return false
        }

        if status != .installed {
            do {
                if let installer = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                    try await installer.downloadAndInstall()
                }
            } catch {
                return false
            }
        }

        guard activeSessionID == sessionID else { return false }

        do {
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.record, mode: .measurement, options: [])
            } catch {
                try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
            }
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            return false
        }

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        inputNode.removeTap(onBus: 0)
        let tapFormat = inputNode.outputFormat(forBus: 0)
        guard tapFormat.sampleRate > 0, tapFormat.channelCount > 0 else {
            return false
        }

        let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
        let analyzer = SpeechAnalyzer(modules: [transcriber])

        do {
            if let analyzerFormat {
                try await analyzer.prepareToAnalyze(in: analyzerFormat)
            }
        } catch {
            return false
        }

        guard activeSessionID == sessionID else { return false }

        let (inputSequence, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        Self.attachModernAudioTap(
            on: inputNode,
            tapFormat: tapFormat,
            targetFormat: analyzerFormat,
            continuation: continuation
        )

        audioEngine = engine
        modernAnalyzer = analyzer
        modernInputContinuation = continuation
        isUsingModernAnalyzer = true

        modernResultsTask = Task { @MainActor [weak self] in
            var finalizedPrefix = ""
            do {
                for try await result in transcriber.results {
                    guard let self, self.activeSessionID == sessionID else { break }
                    let piece = String(result.text.characters)
                    if result.isFinal {
                        finalizedPrefix = Self.appendSegment(finalizedPrefix, piece)
                        if !finalizedPrefix.isEmpty {
                            self.transcript = finalizedPrefix
                        }
                    } else {
                        let combined = Self.appendSegment(finalizedPrefix, piece)
                        if !combined.isEmpty {
                            self.transcript = combined
                        }
                    }
                }
            } catch {
                guard let self, self.activeSessionID == sessionID, !self.isStoppingManually else { return }
                // If modern analyzer fails before capturing text, transparently fall back to SFSpeechRecognizer
                if self.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let retrySessionID = UUID()
                    self.activeSessionID = retrySessionID
                    self.beginLegacyRecording(sessionID: retrySessionID, forceUSLocale: false, forceOnDevice: false)
                } else {
                    self.teardownAll()
                }
            }
        }

        do {
            engine.prepare()
            try engine.start()
            try await analyzer.start(inputSequence: inputSequence)
            isListening = true
            errorMessage = nil
            return true
        } catch {
            teardownAll()
            activeSessionID = sessionID
            return false
        }
    }

    @available(iOS 26.0, *)
    private func stopModernAnalyzerGracefully() {
        stopAudioEngineOnly()
        (modernInputContinuation as? AsyncStream<AnalyzerInput>.Continuation)?.finish()
        modernInputContinuation = nil

        let analyzer = modernAnalyzer as? SpeechAnalyzer
        let stoppingSessionID = activeSessionID

        Task { @MainActor [weak self] in
            if let analyzer {
                try? await analyzer.finalizeAndFinishThroughEndOfInput()
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard let self, self.activeSessionID == stoppingSessionID else { return }
            self.teardownAll()
        }
    }

    private static func appendSegment(_ base: String, _ segment: String) -> String {
        let trimmedBase = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSeg = segment.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedBase.isEmpty { return trimmedSeg }
        if trimmedSeg.isEmpty { return trimmedBase }
        return "\(trimmedBase) \(trimmedSeg)"
    }

    // MARK: - Tier 2: Legacy SFSpeechRecognizer Fallback

    private func beginLegacyRecording(sessionID: UUID, forceUSLocale: Bool, forceOnDevice: Bool) {
        teardownAll()
        activeSessionID = sessionID
        isStoppingManually = false
        isUsingModernAnalyzer = false

        if forceUSLocale {
            recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        } else if recognizer == nil || recognizer?.isAvailable == false {
            recognizer = Self.makeAvailableRecognizer(preferUSFirst: Self.isSimulator)
        }

        guard let recognizer, recognizer.isAvailable else {
            isPermissionError = false
            errorMessage = "Speech recognizer is unavailable. Please enable Dictation in Settings."
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.record, mode: .measurement, options: [])
            } catch {
                try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
            }
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            isPermissionError = false
            errorMessage = "Could not configure audio session: \(error.localizedDescription)"
            return
        }

        let engine = AVAudioEngine()
        audioEngine = engine

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if forceOnDevice && recognizer.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        }
        request = req

        let inputNode = engine.inputNode
        inputNode.removeTap(onBus: 0)

        let outputFormat = inputNode.outputFormat(forBus: 0)
        let inputFormat = inputNode.inputFormat(forBus: 0)
        let hasValidOutput = outputFormat.sampleRate > 0 && outputFormat.channelCount > 0
        let hasValidInput = inputFormat.sampleRate > 0 && inputFormat.channelCount > 0

        guard hasValidOutput || hasValidInput else {
            isPermissionError = false
            errorMessage = "No microphone input detected. Check Simulator → I/O → Audio Input."
            teardownAll()
            return
        }

        let tapFormat = hasValidOutput ? outputFormat : inputFormat
        Self.attachLegacyAudioTap(on: inputNode, format: tapFormat, request: req)

        task = Self.startRecognitionTask(
            recognizer: recognizer,
            request: req
        ) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self, self.activeSessionID == sessionID else { return }
                self.handleLegacyRecognitionEvent(
                    result: result,
                    error: error,
                    recognizer: recognizer,
                    sessionID: sessionID
                )
            }
        }

        do {
            engine.prepare()
            try engine.start()
            isListening = true
            errorMessage = nil
        } catch {
            isPermissionError = false
            errorMessage = "Could not start recording: \(error.localizedDescription)"
            teardownAll()
        }
    }

    private func handleLegacyRecognitionEvent(
        result: SFSpeechRecognitionResult?,
        error: Error?,
        recognizer: SFSpeechRecognizer,
        sessionID: UUID
    ) {
        guard activeSessionID == sessionID else { return }

        if let result {
            let spoken = result.bestTranscription.formattedString
            if !spoken.isEmpty {
                transcript = spoken
            }
        }

        if let error {
            if isStoppingManually {
                teardownRecognitionTaskAndSession()
                return
            }

            let nsError = error as NSError
            let desc = error.localizedDescription.lowercased()

            if nsError.code == 216 || nsError.code == 301 {
                teardownAll()
                return
            }

            let normalizedLocale = recognizer.locale.identifier.replacingOccurrences(of: "_", with: "-")
            if !hasRetriedWithUSLocale,
               normalizedLocale != "en-US",
               (desc.contains("initialize recognizer") || nsError.code == 300 || nsError.code == 1101) {
                hasRetriedWithUSLocale = true
                let nextSession = UUID()
                beginLegacyRecording(sessionID: nextSession, forceUSLocale: true, forceOnDevice: false)
                return
            }

            if !hasRetriedOnDevice,
               recognizer.supportsOnDeviceRecognition,
               (nsError.code == 300 || nsError.code == 1101 || nsError.code == 203 || desc.contains("internet") || desc.contains("network")) {
                hasRetriedOnDevice = true
                let nextSession = UUID()
                beginLegacyRecording(sessionID: nextSession, forceUSLocale: hasRetriedWithUSLocale, forceOnDevice: true)
                return
            }

            if nsError.code == 1110 || desc.contains("no speech") {
                if transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    isPermissionError = false
                    errorMessage = "No speech detected. Tap the mic and speak clearly."
                }
                teardownAll()
                return
            }

            isPermissionError = false
            if Self.isSimulator && (desc.contains("initialize recognizer") || nsError.code == 300 || nsError.code == 1101) {
                errorMessage = "Simulator speech service couldn't start. Enable Dictation in Mac System Settings → Keyboard → Dictation, or tap the keyboard mic."
            } else {
                errorMessage = "Could not transcribe voice: \(error.localizedDescription)"
            }
            teardownAll()
        } else if result?.isFinal == true {
            teardownAll()
        }
    }

    // MARK: - Nonisolated Audio & Recognition Callbacks

    @available(iOS 26.0, *)
    nonisolated private static func attachModernAudioTap(
        on inputNode: AVAudioInputNode,
        tapFormat: AVAudioFormat,
        targetFormat: AVAudioFormat?,
        continuation: AsyncStream<AnalyzerInput>.Continuation
    ) {
        let converter: AVAudioConverter? = {
            guard let targetFormat, targetFormat != tapFormat else { return nil }
            return AVAudioConverter(from: tapFormat, to: targetFormat)
        }()

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: tapFormat) { buffer, _ in
            if let converter, let targetFormat {
                let ratio = targetFormat.sampleRate / max(tapFormat.sampleRate, 1)
                let capacity = max(1, AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1)
                guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else {
                    return
                }
                var consumed = false
                var convError: NSError?
                converter.convert(to: converted, error: &convError) { _, outStatus in
                    if consumed {
                        outStatus.pointee = .noDataNow
                        return nil
                    }
                    consumed = true
                    outStatus.pointee = .haveData
                    return buffer
                }
                if convError == nil && converted.frameLength > 0 {
                    continuation.yield(AnalyzerInput(buffer: converted))
                }
            } else {
                continuation.yield(AnalyzerInput(buffer: buffer))
            }
        }
    }

    nonisolated private static func attachLegacyAudioTap(
        on inputNode: AVAudioInputNode,
        format: AVAudioFormat,
        request: SFSpeechAudioBufferRecognitionRequest
    ) {
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
    }

    nonisolated private static func startRecognitionTask(
        recognizer: SFSpeechRecognizer,
        request: SFSpeechAudioBufferRecognitionRequest,
        handler: @escaping @Sendable (SFSpeechRecognitionResult?, Error?) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            handler(result, error)
        }
    }
}

import AVFoundation
import Foundation
import Observation
import Speech

@Observable
@MainActor
final class SpeechRecognizer {

    enum RecordingState: Equatable {
        case idle
        case requestingPermission
        case recording
        case processing
        case permissionDenied
        case unavailable
        case error
    }

    var transcript: String = ""
    var isListening: Bool = false
    var state: RecordingState = .idle
    var errorMessage: String?
    var isPermissionError: Bool = false

    // MARK: - Speech & Audio Pipeline
    private var recognizer: SFSpeechRecognizer?
    private var audioEngine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    // MARK: - Lifecycle State
    private var activeSessionID = UUID()
    private var isStarting = false
    private var isStoppingManually = false
    private var hasRetriedWithUSLocale = false
    private var hasRetriedOnDevice = false
    private var stopGraceTask: Task<Void, Never>?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?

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
        guard !isStarting, state != .recording, state != .processing else { return }
        isStarting = true
        errorMessage = nil
        isPermissionError = false
        transcript = ""
        hasRetriedWithUSLocale = false
        hasRetriedOnDevice = false
        state = .requestingPermission

        Task { @MainActor in
            defer { self.isStarting = false }

            guard await requestSpeechPermission(),
                  await requestMicrophonePermission() else { return }

            beginRecordingSession()
        }
    }

    func stopListening() {
        guard state == .recording || isListening || audioEngine != nil || task != nil else { return }
        isStoppingManually = true
        isListening = false
        state = .processing

        stopAudioEngineOnly()
        request?.endAudio()

        let stoppingSessionID = activeSessionID
        stopGraceTask?.cancel()
        stopGraceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard let self, self.activeSessionID == stoppingSessionID else { return }
            self.finalizeAndReset()
        }
    }

    func cancelListening() {
        isStoppingManually = true
        isListening = false
        activeSessionID = UUID()
        stopGraceTask?.cancel()
        stopGraceTask = nil
        teardownAll(nextState: .idle)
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
            state = .permissionDenied
            errorMessage = "Speech recognition is denied. Please enable it in Settings → Privacy & Security → Speech Recognition."
            return false
        default:
            isPermissionError = false
            state = .unavailable
            errorMessage = "Speech recognition is not available on this device."
            return false
        }
    }

    private func requestMicrophonePermission() async -> Bool {
        let currentPermission = AVAudioApplication.shared.recordPermission
        let granted: Bool
        switch currentPermission {
        case .granted:
            granted = true
        case .denied:
            granted = false
        case .undetermined:
            granted = await AVAudioApplication.requestRecordPermission()
        @unknown default:
            granted = await AVAudioApplication.requestRecordPermission()
        }

        if !granted {
            isPermissionError = true
            state = .permissionDenied
            errorMessage = "Microphone access is denied. Please enable it in Settings → Privacy & Security → Microphone."
        }
        return granted
    }

    // MARK: - Recording Pipeline

    private func beginRecordingSession() {
        teardownAll(nextState: .requestingPermission)
        let sessionID = UUID()
        activeSessionID = sessionID
        isStoppingManually = false

        // Stop any conflicting in-app playback/TTS before claiming microphone input.
        ASMRAudioService.shared.stop()
        DeepFocusAudioService.shared.stop()
        BreatheAudioService.shared.stopAll()
        JPMRAudioService.shared.stopAll()

        startRecognitionPipeline(sessionID: sessionID, forceUSLocale: false, forceOnDevice: false)
    }

    private func startRecognitionPipeline(sessionID: UUID, forceUSLocale: Bool, forceOnDevice: Bool) {
        teardownAll(nextState: .requestingPermission)
        activeSessionID = sessionID
        isStoppingManually = false

        if forceUSLocale {
            recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        } else if recognizer == nil || recognizer?.isAvailable == false {
            recognizer = Self.makeAvailableRecognizer(preferUSFirst: Self.isSimulator)
        }

        guard let recognizer, recognizer.isAvailable else {
            isPermissionError = false
            state = .unavailable
            errorMessage = "Speech recognizer is unavailable. Please enable Dictation in Settings."
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
            } catch {
                try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .duckOthers])
            }
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            isPermissionError = false
            state = .error
            errorMessage = "Could not configure audio session: \(error.localizedDescription)"
            return
        }

        installAudioSessionObservers(for: sessionID)

        let engine = AVAudioEngine()
        audioEngine = engine

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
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
            state = .unavailable
            errorMessage = "No microphone input detected. Check Simulator → I/O → Audio Input."
            teardownAll(nextState: .unavailable)
            return
        }

        let tapFormat = hasValidOutput ? outputFormat : inputFormat
        Self.attachAudioTap(on: inputNode, format: tapFormat, request: req)

        task = Self.startRecognitionTask(
            recognizer: recognizer,
            request: req
        ) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self, self.activeSessionID == sessionID else { return }
                self.handleRecognitionEvent(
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
            state = .recording
            errorMessage = nil
        } catch {
            isPermissionError = false
            errorMessage = "Could not start recording: \(error.localizedDescription)"
            teardownAll(nextState: .error)
        }
    }

    private func handleRecognitionEvent(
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
                finalizeAndReset()
                return
            }

            let nsError = error as NSError
            let desc = error.localizedDescription.lowercased()

            // Benign cancellation codes
            if nsError.code == 216 || nsError.code == 301 {
                teardownAll(nextState: .idle)
                return
            }

            let normalizedLocale = recognizer.locale.identifier.replacingOccurrences(of: "_", with: "-")
            if !hasRetriedWithUSLocale,
               normalizedLocale != "en-US",
               (desc.contains("initialize recognizer") || nsError.code == 300 || nsError.code == 1101) {
                hasRetriedWithUSLocale = true
                startRecognitionPipeline(sessionID: UUID(), forceUSLocale: true, forceOnDevice: false)
                return
            }

            if !hasRetriedOnDevice,
               recognizer.supportsOnDeviceRecognition,
               (nsError.code == 300 || nsError.code == 1101 || nsError.code == 203 || desc.contains("internet") || desc.contains("network")) {
                hasRetriedOnDevice = true
                startRecognitionPipeline(sessionID: UUID(), forceUSLocale: hasRetriedWithUSLocale, forceOnDevice: true)
                return
            }

            if nsError.code == 1110 || desc.contains("no speech") {
                if transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    isPermissionError = false
                    errorMessage = "No speech detected. Tap the mic and speak clearly."
                    teardownAll(nextState: .error)
                } else {
                    teardownAll(nextState: .idle)
                }
                return
            }

            isPermissionError = false
            if Self.isSimulator && (desc.contains("initialize recognizer") || nsError.code == 300 || nsError.code == 1101) {
                errorMessage = "Simulator speech service couldn't start. Enable Dictation in Mac System Settings → Keyboard → Dictation, or test on a physical iPhone."
            } else {
                errorMessage = "Could not transcribe voice: \(error.localizedDescription)"
            }
            teardownAll(nextState: .error)
        } else if result?.isFinal == true {
            finalizeAndReset()
        }
    }

    // MARK: - Audio Session Interruptions & Cleanup

    private func installAudioSessionObservers(for sessionID: UUID) {
        removeAudioSessionObservers()
        let center = NotificationCenter.default

        interruptionObserver = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self, self.activeSessionID == sessionID else { return }
                guard let rawType, let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
                if type == .began && (self.state == .recording || self.isListening) {
                    self.stopListening()
                }
            }
        }

        routeChangeObserver = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let rawReason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self, self.activeSessionID == sessionID else { return }
                guard let rawReason,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason),
                      reason == .oldDeviceUnavailable,
                      (self.state == .recording || self.isListening) else { return }
                self.stopListening()
            }
        }
    }

    private func removeAudioSessionObservers() {
        let center = NotificationCenter.default
        if let interruptionObserver {
            center.removeObserver(interruptionObserver)
            self.interruptionObserver = nil
        }
        if let routeChangeObserver {
            center.removeObserver(routeChangeObserver)
            self.routeChangeObserver = nil
        }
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

    private func finalizeAndReset() {
        stopGraceTask?.cancel()
        stopGraceTask = nil
        stopAudioEngineOnly()
        removeAudioSessionObservers()
        task?.finish()
        task = nil
        request = nil
        isListening = false
        state = .idle
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func teardownAll(nextState: RecordingState) {
        stopGraceTask?.cancel()
        stopGraceTask = nil
        stopAudioEngineOnly()
        removeAudioSessionObservers()
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isListening = false
        state = nextState
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Nonisolated Audio & Recognition Callbacks

    nonisolated private static func attachAudioTap(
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

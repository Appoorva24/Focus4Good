import AVFoundation
import Foundation
import Observation
import Speech

private final class SpeechRequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var currentRequest: SFSpeechAudioBufferRecognitionRequest?

    func set(_ request: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        currentRequest = request
        lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0 else { return }
        lock.lock()
        let req = currentRequest
        lock.unlock()
        req?.append(buffer)
    }

    func endAudio() {
        lock.lock()
        let req = currentRequest
        lock.unlock()
        req?.endAudio()
    }
}

private final class AudioLevelThrottler: @unchecked Sendable {
    private let lock = NSLock()
    private var lastEmitTime: TimeInterval = 0
    private let minInterval: TimeInterval = 1.0 / 15.0

    func shouldEmit(now: TimeInterval) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if now - lastEmitTime >= minInterval {
            lastEmitTime = now
            return true
        }
        return false
    }

    func reset() {
        lock.lock()
        lastEmitTime = 0
        lock.unlock()
    }
}

private final class SpeechCleanupBox: @unchecked Sendable {
    private let lock = NSLock()
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var configChangeObserver: NSObjectProtocol?
    private var engine: AVAudioEngine?
    private var task: SFSpeechRecognitionTask?
    private var hasTap = false

    func setObservers(
        interruption: NSObjectProtocol?,
        routeChange: NSObjectProtocol?,
        configChange: NSObjectProtocol?
    ) {
        lock.lock()
        interruptionObserver = interruption
        routeChangeObserver = routeChange
        configChangeObserver = configChange
        lock.unlock()
    }

    func setPipeline(engine: AVAudioEngine?, task: SFSpeechRecognitionTask?, hasTap: Bool = false) {
        lock.lock()
        self.engine = engine
        self.task = task
        self.hasTap = hasTap
        lock.unlock()
    }

    func removeObservers() {
        lock.lock()
        let obs = [interruptionObserver, routeChangeObserver, configChangeObserver].compactMap { $0 }
        interruptionObserver = nil
        routeChangeObserver = nil
        configChangeObserver = nil
        lock.unlock()

        let center = NotificationCenter.default
        for observer in obs {
            center.removeObserver(observer)
        }
    }

    func cleanupOnDeinit() {
        removeObservers()
        lock.lock()
        let currentEngine = engine
        let currentTask = task
        let hadTap = hasTap
        engine = nil
        task = nil
        hasTap = false
        lock.unlock()

        if let currentEngine {
            if currentEngine.isRunning {
                currentEngine.stop()
            }
            if hadTap {
                currentEngine.inputNode.removeTap(onBus: 0)
            }
        }
        currentTask?.cancel()
    }
}

@Observable
@MainActor
final class SpeechRecognizer: NSObject, SFSpeechRecognizerDelegate {

    enum RecordingState: Equatable {
        case idle
        case requestingPermission
        case recording
        case processing
        case permissionDenied
        case unavailable
        case error
    }

    enum SpeechLanguage: String, CaseIterable, Identifiable {
        case automatic = "auto"
        case english = "en"
        case hindi = "hi"

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .automatic: return "Auto"
            case .english: return "English"
            case .hindi: return "हिन्दी (Hindi)"
            }
        }

        var shortLabel: String {
            switch self {
            case .automatic: return "Auto"
            case .english: return "EN"
            case .hindi: return "हिं"
            }
        }
    }

    var transcript: String = ""
    var isListening: Bool = false
    var state: RecordingState = .idle
    var errorMessage: String?
    var isPermissionError: Bool = false
    var audioLevel: Float = 0.0
    var activeLocaleIdentifier: String = "en-US"
    var selectedLanguage: SpeechLanguage {
        didSet {
            UserDefaults.standard.set(selectedLanguage.rawValue, forKey: Self.languageDefaultsKey)
            if state != .recording && state != .processing && state != .requestingPermission {
                refreshRecognizerForSelectedLanguage()
            }
        }
    }

    // MARK: - Speech & Audio Pipeline
    private var recognizer: SFSpeechRecognizer?
    private var audioEngine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let requestBox = SpeechRequestBox()
    private let levelThrottler = AudioLevelThrottler()
    private let cleanupBox = SpeechCleanupBox()

    // MARK: - Lifecycle State
    private static let languageDefaultsKey = "braindump.speech.selectedLanguage"
    private var activeSessionID = UUID()
    private var isStarting = false
    private var isStoppingManually = false
    private var isAudioSessionActive = false
    private var isTapInstalled = false
    private var hasRetriedWithUSLocale = false
    private var hasRetriedOnDevice = false
    private var committedTranscript = ""
    private var stopGraceTask: Task<Void, Never>?

    override init() {
        let savedRaw = UserDefaults.standard.string(forKey: Self.languageDefaultsKey) ?? SpeechLanguage.automatic.rawValue
        self.selectedLanguage = SpeechLanguage(rawValue: savedRaw) ?? .automatic
        super.init()
        refreshRecognizerForSelectedLanguage()
    }

    deinit {
        cleanupBox.cleanupOnDeinit()
    }

    // MARK: - Locale & Language Support

    var isHindiSupported: Bool {
        Self.isLocaleSupported("hi-IN") || Self.isLocaleSupported("hi")
    }

    var isEnglishSupported: Bool {
        Self.isLocaleSupported("en-US") || Self.isLocaleSupported("en-IN") || Self.isLocaleSupported("en-GB")
    }

    func isLanguageSupported(_ language: SpeechLanguage) -> Bool {
        switch language {
        case .automatic:
            return !SFSpeechRecognizer.supportedLocales().isEmpty || SFSpeechRecognizer(locale: Locale(identifier: "en-US")) != nil
        case .english:
            return isEnglishSupported
        case .hindi:
            return isHindiSupported
        }
    }

    private static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    private static func normalizedLocaleIdentifier(_ identifier: String) -> String {
        let base = identifier.components(separatedBy: "@").first ?? identifier
        return base.replacingOccurrences(of: "_", with: "-")
    }

    private static func isLocaleSupported(_ identifier: String) -> Bool {
        let supported = SFSpeechRecognizer.supportedLocales()
        guard !supported.isEmpty else { return false }
        let normalized = normalizedLocaleIdentifier(identifier)
        return supported.contains {
            normalizedLocaleIdentifier($0.identifier).caseInsensitiveCompare(normalized) == .orderedSame
        }
    }

    private static func makeAvailableRecognizer(
        for language: SpeechLanguage,
        preferUSFirst: Bool
    ) -> SFSpeechRecognizer? {
        let supported = SFSpeechRecognizer.supportedLocales()
        let currentBaseId = normalizedLocaleIdentifier(Locale.current.identifier)

        let candidateIDs: [String]
        switch language {
        case .hindi:
            candidateIDs = ["hi-IN", "hi"]
        case .english:
            let deviceIsEnglish = currentBaseId.lowercased().hasPrefix("en")
            if preferUSFirst {
                candidateIDs = deviceIsEnglish
                    ? ["en-US", currentBaseId, "en-IN", "en-GB"]
                    : ["en-US", "en-IN", "en-GB"]
            } else {
                candidateIDs = deviceIsEnglish
                    ? [currentBaseId, "en-IN", "en-US", "en-GB"]
                    : ["en-IN", "en-US", "en-GB"]
            }
        case .automatic:
            if preferUSFirst {
                candidateIDs = ["en-US", currentBaseId, "en-IN", "en-GB", "hi-IN"]
            } else {
                candidateIDs = [currentBaseId, "en-IN", "en-US", "en-GB", "hi-IN"]
            }
        }

        var seen = Set<String>()
        var candidates: [SFSpeechRecognizer] = []
        for id in candidateIDs {
            let normalized = normalizedLocaleIdentifier(id)
            guard !normalized.isEmpty, !seen.contains(normalized.lowercased()) else { continue }
            seen.insert(normalized.lowercased())

            let locale = Locale(identifier: normalized)
            if !supported.isEmpty {
                let isSupported = supported.contains(locale)
                    || supported.contains { normalizedLocaleIdentifier($0.identifier).caseInsensitiveCompare(normalized) == .orderedSame }
                guard isSupported else { continue }
            }

            if let rec = SFSpeechRecognizer(locale: locale) {
                candidates.append(rec)
            }
        }

        if candidates.isEmpty, language != .hindi, let us = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) {
            candidates.append(us)
        }

        if let available = candidates.first(where: { $0.isAvailable }) {
            return available
        }
        return candidates.first
    }

    private func refreshRecognizerForSelectedLanguage() {
        let rec = Self.makeAvailableRecognizer(for: selectedLanguage, preferUSFirst: Self.isSimulator)
        recognizer = rec
        recognizer?.delegate = self
        if let rec {
            activeLocaleIdentifier = Self.normalizedLocaleIdentifier(rec.locale.identifier)
        } else {
            activeLocaleIdentifier = selectedLanguage == .hindi ? "hi-IN" : "en-US"
        }
    }

    // MARK: - Controls

    func startListening() {
        guard !isStarting, state != .recording, state != .processing else { return }
        isStarting = true
        errorMessage = nil
        isPermissionError = false
        transcript = ""
        committedTranscript = ""
        audioLevel = 0
        hasRetriedWithUSLocale = false
        hasRetriedOnDevice = false
        let startToken = UUID()
        activeSessionID = startToken
        state = .requestingPermission

        Task { @MainActor in
            defer { self.isStarting = false }

            guard await requestSpeechPermission(),
                  self.activeSessionID == startToken,
                  self.state == .requestingPermission,
                  await requestMicrophonePermission(),
                  self.activeSessionID == startToken,
                  self.state == .requestingPermission else { return }

            beginRecordingSession()
        }
    }

    func stopListening() {
        guard state == .recording || isListening || audioEngine != nil || task != nil else { return }
        isStoppingManually = true
        isListening = false
        audioLevel = 0
        state = .processing

        stopAudioEngineOnly()
        requestBox.endAudio()

        let stoppingSessionID = activeSessionID
        stopGraceTask?.cancel()
        stopGraceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard let self, self.activeSessionID == stoppingSessionID else { return }
            self.finalizeAndReset()
        }
    }

    func cancelListening() {
        isStoppingManually = true
        isListening = false
        audioLevel = 0
        activeSessionID = UUID()
        stopGraceTask?.cancel()
        stopGraceTask = nil
        teardownAll(nextState: .idle)
    }

    func clearError() {
        errorMessage = nil
        isPermissionError = false
        if state == .error || state == .unavailable || state == .permissionDenied {
            state = .idle
        }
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
            errorMessage = "Speech recognition access is denied. Enable it in Settings → Privacy & Security → Speech Recognition."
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
            errorMessage = "Microphone access is denied. Enable it in Settings → Privacy & Security → Microphone."
        }
        return granted
    }

    // MARK: - Recording Pipeline

    private func beginRecordingSession() {
        let sessionID = UUID()
        activeSessionID = sessionID
        isStoppingManually = false

        // Stop any active in-app audio playback before claiming microphone input.
        if ASMRAudioService.shared.isPlaying || ASMRAudioService.shared.currentSoundName != nil {
            ASMRAudioService.shared.stop()
        }
        if DeepFocusAudioService.shared.isPlaying {
            DeepFocusAudioService.shared.stop()
        }

        startRecognitionPipeline(sessionID: sessionID, forceUSLocale: false, forceOnDevice: false)
    }

    private func startRecognitionPipeline(sessionID: UUID, forceUSLocale: Bool, forceOnDevice: Bool) {
        teardownAll(nextState: .requestingPermission)
        activeSessionID = sessionID
        isStoppingManually = false
        levelThrottler.reset()

        if forceUSLocale && selectedLanguage != .hindi {
            recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        } else {
            refreshRecognizerForSelectedLanguage()
        }
        recognizer?.delegate = self

        guard let recognizer else {
            isPermissionError = false
            state = .unavailable
            if selectedLanguage == .hindi {
                errorMessage = "Hindi speech recognition is not supported on this device. Switch to English or enable Hindi Dictation in Settings."
            } else if Self.isSimulator {
                errorMessage = "Speech recognition isn't supported in this Simulator runtime. Try another iOS runtime or test on a physical iPhone."
            } else {
                errorMessage = "Selected speech language is not supported on this device."
            }
            return
        }

        activeLocaleIdentifier = Self.normalizedLocaleIdentifier(recognizer.locale.identifier)

        guard recognizer.isAvailable else {
            isPermissionError = false
            state = .unavailable
            if selectedLanguage == .hindi {
                errorMessage = "Hindi speech recognition is currently unavailable. Check your internet connection or Dictation settings, or switch to English."
            } else if Self.isSimulator {
                errorMessage = "Speech recognition isn't available in this Simulator runtime. Try another iOS runtime or test on a physical iPhone."
            } else {
                errorMessage = "Speech recognizer is currently unavailable. Please enable Dictation in Settings or check your connection."
            }
            return
        }

        let session = AVAudioSession.sharedInstance()
        do {
            do {
                try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
            } catch {
                try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .duckOthers])
            }
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            isAudioSessionActive = true
        } catch {
            isPermissionError = false
            state = .error
            errorMessage = "Could not configure audio session: \(error.localizedDescription)"
            return
        }

        guard session.isInputAvailable else {
            isPermissionError = false
            errorMessage = "No microphone input is available. Check your audio device or Simulator I/O settings."
            teardownAll(nextState: .unavailable)
            return
        }

        let engine = AVAudioEngine()
        audioEngine = engine
        isTapInstalled = false

        let inputNode = engine.inputNode
        let outputFormat = inputNode.outputFormat(forBus: 0)
        guard outputFormat.sampleRate > 0, outputFormat.channelCount > 0 else {
            isPermissionError = false
            errorMessage = "No microphone input detected. Check your microphone or Simulator → I/O → Audio Input."
            teardownAll(nextState: .unavailable)
            return
        }

        let req = makeRecognitionRequest(for: recognizer, forceOnDevice: forceOnDevice)
        request = req
        requestBox.set(req)

        let throttler = levelThrottler
        Self.attachAudioTap(
            on: inputNode,
            format: outputFormat,
            requestBox: requestBox,
            throttler: throttler
        ) { [weak self] level in
            Task { @MainActor [weak self] in
                guard let self, self.activeSessionID == sessionID, self.state == .recording else { return }
                self.audioLevel = level
            }
        }
        isTapInstalled = true
        cleanupBox.setPipeline(engine: engine, task: task, hasTap: true)

        installAudioSessionObservers(for: sessionID, engine: engine)

        do {
            engine.prepare()
            try engine.start()
        } catch {
            isPermissionError = false
            errorMessage = "Could not start microphone capture: \(error.localizedDescription)"
            teardownAll(nextState: .error)
            return
        }

        startTask(with: req, recognizer: recognizer, sessionID: sessionID)
        cleanupBox.setPipeline(engine: engine, task: task, hasTap: true)
        isListening = true
        state = .recording
        errorMessage = nil
    }

    private func makeRecognitionRequest(
        for recognizer: SFSpeechRecognizer,
        forceOnDevice: Bool
    ) -> SFSpeechAudioBufferRecognitionRequest {
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        if #available(iOS 16.0, *) {
            req.addsPunctuation = true
        }
        if forceOnDevice && recognizer.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        }
        return req
    }

    private func startTask(
        with req: SFSpeechAudioBufferRecognitionRequest,
        recognizer: SFSpeechRecognizer,
        sessionID: UUID
    ) {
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
            let combined = Self.appendSegment(committedTranscript, spoken)
            if !combined.isEmpty {
                transcript = combined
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

            let normalizedLocale = Self.normalizedLocaleIdentifier(recognizer.locale.identifier)
            if selectedLanguage != .hindi,
               !hasRetriedWithUSLocale,
               normalizedLocale != "en-US",
               (desc.contains("initialize recognizer") || nsError.code == 300 || nsError.code == 1101) {
                hasRetriedWithUSLocale = true
                startRecognitionPipeline(sessionID: UUID(), forceUSLocale: true, forceOnDevice: false)
                return
            }

            let isNetworkError = nsError.domain == NSURLErrorDomain
                || nsError.code == 203
                || nsError.code == 209
                || nsError.code == 1700
                || desc.contains("internet")
                || desc.contains("network")
                || desc.contains("offline")

            if !Self.isSimulator,
               !hasRetriedOnDevice,
               recognizer.supportsOnDeviceRecognition,
               isNetworkError {
                hasRetriedOnDevice = true
                startRecognitionPipeline(sessionID: UUID(), forceUSLocale: hasRetriedWithUSLocale, forceOnDevice: true)
                return
            }

            if nsError.code == 1110 || desc.contains("no speech") {
                if transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    isPermissionError = false
                    errorMessage = "No speech detected. Tap Retry and speak clearly."
                    teardownAll(nextState: .error)
                } else {
                    finalizeAndReset()
                }
                return
            }

            isPermissionError = false
            if isNetworkError {
                errorMessage = "Speech service is unavailable offline. Check your connection and tap Retry."
            } else if nsError.code == 102 || desc.contains("asset") {
                errorMessage = "Speech assets for this language aren't ready yet. Check Settings or try English."
            } else if Self.isSimulator && (desc.contains("initialize recognizer") || nsError.code == 300 || nsError.code == 1101) {
                errorMessage = "Simulator speech recognition service is unavailable on this runtime. Please test on a physical iPhone."
            } else {
                errorMessage = "Could not transcribe voice: \(error.localizedDescription)"
            }
            teardownAll(nextState: .error)
        } else if result?.isFinal == true {
            if isStoppingManually {
                finalizeAndReset()
            } else if state == .recording, let engine = audioEngine, engine.isRunning {
                // Apple limits each SFSpeechRecognitionTask (~60s). Seamlessly roll over without dropping audio.
                committedTranscript = transcript
                request?.endAudio()
                task?.finish()
                let nextReq = makeRecognitionRequest(for: recognizer, forceOnDevice: hasRetriedOnDevice)
                request = nextReq
                requestBox.set(nextReq)
                startTask(with: nextReq, recognizer: recognizer, sessionID: sessionID)
                cleanupBox.setPipeline(engine: engine, task: task, hasTap: isTapInstalled)
            } else {
                finalizeAndReset()
            }
        }
    }

    // MARK: - SFSpeechRecognizerDelegate

    nonisolated func speechRecognizer(_ speechRecognizer: SFSpeechRecognizer, availabilityDidChange available: Bool) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if !available && self.state == .recording {
                self.errorMessage = "Speech recognition became unavailable. Any spoken text was preserved."
                self.teardownAll(nextState: .unavailable)
            }
        }
    }

    // MARK: - Audio Session Interruptions & Cleanup

    private func installAudioSessionObservers(for sessionID: UUID, engine: AVAudioEngine) {
        removeAudioSessionObservers()
        let center = NotificationCenter.default

        let interruption = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self, self.activeSessionID == sessionID else { return }
                guard let rawType, let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
                if type == .began && (self.state == .recording || self.isListening) {
                    self.handleAudioInterruption(message: "Recording was interrupted by another audio event. Tap Retry to continue.")
                }
            }
        }

        let routeChange = center.addObserver(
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
                self.handleAudioInterruption(message: "Audio input device disconnected. Tap Retry to continue.")
            }
        }

        let configChange = center.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.activeSessionID == sessionID else { return }
                if self.state == .recording || self.isListening {
                    self.handleAudioInterruption(message: "Microphone configuration changed. Tap Retry to continue.")
                }
            }
        }

        cleanupBox.setObservers(
            interruption: interruption,
            routeChange: routeChange,
            configChange: configChange
        )
    }

    private func handleAudioInterruption(message: String) {
        isPermissionError = false
        errorMessage = message
        teardownAll(nextState: .error)
    }

    private func removeAudioSessionObservers() {
        cleanupBox.removeObservers()
    }

    private func stopAudioEngineOnly() {
        if let engine = audioEngine {
            if engine.isRunning {
                engine.stop()
            }
            if isTapInstalled {
                engine.inputNode.removeTap(onBus: 0)
                isTapInstalled = false
            }
        }
        audioEngine = nil
        cleanupBox.setPipeline(engine: nil, task: task, hasTap: false)
    }

    private func deactivateAudioSessionIfNeeded() {
        guard isAudioSessionActive else { return }
        isAudioSessionActive = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func finalizeAndReset() {
        stopGraceTask?.cancel()
        stopGraceTask = nil
        stopAudioEngineOnly()
        removeAudioSessionObservers()
        requestBox.set(nil)
        task?.finish()
        task = nil
        request = nil
        cleanupBox.setPipeline(engine: nil, task: nil)
        isListening = false
        audioLevel = 0
        state = .idle
        deactivateAudioSessionIfNeeded()
    }

    private func teardownAll(nextState: RecordingState) {
        stopGraceTask?.cancel()
        stopGraceTask = nil
        stopAudioEngineOnly()
        removeAudioSessionObservers()
        requestBox.endAudio()
        requestBox.set(nil)
        task?.cancel()
        request = nil
        task = nil
        cleanupBox.setPipeline(engine: nil, task: nil)
        isListening = false
        audioLevel = 0
        state = nextState
        deactivateAudioSessionIfNeeded()
    }

    private static func appendSegment(_ base: String, _ segment: String) -> String {
        let trimmedBase = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSeg = segment.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedBase.isEmpty { return trimmedSeg }
        if trimmedSeg.isEmpty { return trimmedBase }
        return "\(trimmedBase) \(trimmedSeg)"
    }

    // MARK: - Nonisolated Audio & Recognition Callbacks

    nonisolated private static func attachAudioTap(
        on inputNode: AVAudioInputNode,
        format: AVAudioFormat,
        requestBox: SpeechRequestBox,
        throttler: AudioLevelThrottler,
        onLevel: @escaping @Sendable (Float) -> Void
    ) {
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            requestBox.append(buffer)
            let now = ProcessInfo.processInfo.systemUptime
            if throttler.shouldEmit(now: now) {
                let level = normalizedRMSLevel(from: buffer)
                onLevel(level)
            }
        }
    }

    nonisolated private static func normalizedRMSLevel(from buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData?[0] else { return 0 }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return 0 }

        var sumSquares: Float = 0
        for i in 0..<frameCount {
            let sample = channelData[i]
            sumSquares += sample * sample
        }
        let rms = sqrtf(sumSquares / Float(frameCount))
        // Convert to decibels (~ -55 dB floor to -10 dB loud speech) and normalize to 0...1
        let db = 20 * log10f(max(rms, 1e-6))
        let normalized = (db + 55.0) / 45.0
        return min(max(normalized, 0), 1)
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

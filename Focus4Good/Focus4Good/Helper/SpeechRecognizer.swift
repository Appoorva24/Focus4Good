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

    private var recognizer: SFSpeechRecognizer?
    private var audioEngine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var isStoppingManually: Bool = false
    private var hasRetriedWithUSLocale: Bool = false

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
        let candidates: [SFSpeechRecognizer?] = preferUSFirst
            ? [
                SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
                SFSpeechRecognizer(locale: Locale.current),
                SFSpeechRecognizer(locale: Locale(identifier: "en-IN"))
            ]
            : [
                SFSpeechRecognizer(locale: Locale.current),
                SFSpeechRecognizer(locale: Locale(identifier: "en-IN")),
                SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
            ]

        if let available = candidates.compactMap({ $0 }).first(where: { $0.isAvailable }) {
            return available
        }
        return candidates.compactMap { $0 }.first
    }

    // MARK: - Controls

    func startListening() {
        errorMessage = nil
        isPermissionError = false
        transcript = ""
        hasRetriedWithUSLocale = false

        Task {
            guard await requestSpeechPermission(),
                  await requestMicrophonePermission() else { return }

            beginRecording()
        }
    }

    func stopListening() {
        isStoppingManually = true
        cleanupAudioPipeline()
    }

    private func cleanupAudioPipeline() {
        if let engine = audioEngine {
            if engine.isRunning {
                engine.stop()
            }
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.finish()
        audioEngine = nil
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
            errorMessage = "Speech recognition is denied. Please enable it in Settings → Privacy → Speech Recognition."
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
            errorMessage = "Microphone access is denied. Please enable it in Settings → Privacy → Microphone."
        }
        return granted
    }

    // MARK: - Recording Pipeline

    private func beginRecording(forceUSLocale: Bool = false) {
        cleanupAudioPipeline()
        isStoppingManually = false

        if forceUSLocale {
            recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        } else if recognizer == nil || recognizer?.isAvailable == false {
            recognizer = Self.makeAvailableRecognizer(preferUSFirst: Self.isSimulator)
        }

        guard let recognizer, recognizer.isAvailable else {
            isPermissionError = false
            errorMessage = Self.isSimulator
                ? "Speech recognition is unavailable on this iOS Simulator. Please test voice on a real iPhone, or type your thoughts to test AI sorting."
                : "Speech recognizer is unavailable. Please enable Dictation in Settings and check your connection."
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            isPermissionError = false
            errorMessage = "Could not configure microphone session: \(error.localizedDescription)"
            return
        }

        let engine = AVAudioEngine()
        audioEngine = engine

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.requiresOnDeviceRecognition = false
        req.taskHint = .dictation
        request = req

        let inputNode = engine.inputNode
        inputNode.removeTap(onBus: 0)

        let outputFormat = inputNode.outputFormat(forBus: 0)
        let inputFormat = inputNode.inputFormat(forBus: 0)
        let recordingFormat = (outputFormat.sampleRate > 0 && outputFormat.channelCount > 0)
            ? outputFormat
            : inputFormat

        guard recordingFormat.sampleRate > 0, recordingFormat.channelCount > 0 else {
            isPermissionError = false
            errorMessage = "No microphone input detected. If using Simulator, check Audio Input in the Simulator menu."
            cleanupAudioPipeline()
            return
        }

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
            req.append(buffer)
        }

        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self else { return }
            Task { @MainActor in
                if let result {
                    let spoken = result.bestTranscription.formattedString
                    if !spoken.isEmpty {
                        self.transcript = spoken
                    }
                }

                if let error, !self.isStoppingManually {
                    let nsError = error as NSError
                    let desc = error.localizedDescription.lowercased()

                    // Retry once with en-US if the current locale failed to initialize
                    if !self.hasRetriedWithUSLocale,
                       recognizer.locale.identifier != "en-US",
                       (desc.contains("initialize recognizer") || nsError.code == 300) {
                        self.hasRetriedWithUSLocale = true
                        self.beginRecording(forceUSLocale: true)
                        return
                    }

                    // Ignore benign cancellation (code 216 / 301)
                    if nsError.code != 216 && nsError.code != 301 {
                        self.isPermissionError = false
                        if Self.isSimulator && (desc.contains("initialize recognizer") || nsError.code == 300) {
                            self.errorMessage = "iOS Simulator does not support Apple Speech Recognition on this runtime. Please test voice on a physical iPhone, or type thoughts here to test AI sorting."
                        } else {
                            self.errorMessage = "Could not transcribe voice: \(error.localizedDescription)"
                        }
                    }
                    self.cleanupAudioPipeline()
                } else if result?.isFinal == true {
                    self.cleanupAudioPipeline()
                }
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
            cleanupAudioPipeline()
        }
    }
}

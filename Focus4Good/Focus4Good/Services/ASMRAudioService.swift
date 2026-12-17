import AVFoundation
import Foundation
import Observation

// Sound-to-File Mapping
private func getFileName(for soundName: String) -> String {
    let lowerName = soundName.lowercased()
    if lowerName.contains("rain") || lowerName.contains("water") || lowerName.contains("ocean") || lowerName.contains("stream") {
        return "soft_rain_asmr"
    } else if lowerName.contains("typing") || lowerName.contains("keyboard") || lowerName.contains("mechanical") {
        return "keyboard_typing_asmr"
    } else if lowerName.contains("noise") || lowerName.contains("hum") || lowerName.contains("fan") {
        return "white_noise"
    } else {
        return "nature_and_calm"
    }
}

// MARK: - ASMRAudioService

@Observable
@MainActor
final class ASMRAudioService: NSObject, AVAudioPlayerDelegate {

    // Singleton prevents two different sounds from playing at the same time.
    static let shared = ASMRAudioService()

    private var audioPlayer: AVAudioPlayer?
    private var progressTimer: Timer?
    private var currentVolume: Float = 0.5

    private(set) var isPlaying = false
    private(set) var currentSoundName: String?
    private(set) var currentSound: AsmrSound?
    private(set) var playlist: [AsmrSound] = []
    private(set) var currentIndex: Int?
    private(set) var duration: TimeInterval = 0
    private(set) var currentTime: TimeInterval = 0

    var playbackProgress: Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, currentTime / duration))
    }

    var hasNextSound: Bool {
        guard let currentIndex else { return false }
        return currentIndex + 1 < playlist.count
    }

    private override init() {
        super.init()
    }

    // Whether the given sound is already loaded (playing or paused).
    func isLoaded(soundName: String) -> Bool {
        currentSoundName == soundName && audioPlayer != nil
    }

    func isLoaded(sound: AsmrSound) -> Bool {
        if let currentSound {
            return currentSound.id == sound.id && audioPlayer != nil
        }
        return currentSoundName == sound.name && audioPlayer != nil
    }

    func play(sound: AsmrSound, in queue: [AsmrSound]) {
        let resolvedQueue = queue.isEmpty ? [sound] : queue
        playlist = resolvedQueue
        currentIndex = resolvedQueue.firstIndex(where: { $0.id == sound.id })
            ?? resolvedQueue.firstIndex(where: { $0.name == sound.name })
        startPlayback(for: sound)
    }

    func play(soundName: String) {
        let matchedPlaylist = ASMRData.playlists.first { playlist in
            playlist.sounds.contains { $0.name == soundName }
        }
        if let matchedPlaylist,
           let matchedSound = matchedPlaylist.sounds.first(where: { $0.name == soundName }) {
            play(sound: matchedSound, in: matchedPlaylist.sounds)
            return
        }

        let fallback = AsmrSound(
            name: soundName,
            description: "",
            category: "Ambient",
            audioUrl: "",
            imageUrl: "",
            durationSeconds: 600
        )
        play(sound: fallback, in: [fallback])
    }

    private func startPlayback(for sound: AsmrSound) {
        stopProgressTimer()
        if let existingPlayer = audioPlayer {
            existingPlayer.delegate = nil
            existingPlayer.stop()
            audioPlayer = nil
        }

        // Configure audio session
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)

        // Look up the file name using the dynamic matcher
        let fileName = getFileName(for: sound.name)

        // Try to find the audio file in the bundle
        guard let url = Bundle.main.url(forResource: fileName, withExtension: "mp3") else {
            print("ASMRAudioService: could not find \(fileName).mp3 in bundle")
            isPlaying = false
            duration = 0
            currentTime = 0
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            return
        }

        // Start the single shared AVAudioPlayer instance
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.numberOfLoops = 0
            player.volume = currentVolume
            player.prepareToPlay()
            player.play()

            audioPlayer = player
            currentSound = sound
            currentSoundName = sound.name
            duration = player.duration
            currentTime = 0
            isPlaying = true
            startProgressTimer()
        } catch {
            print("ASMRAudioService: failed to play — \(error)")
            isPlaying = false
            duration = 0
            currentTime = 0
        }
    }

    @discardableResult
    func playNext() -> Bool {
        guard let idx = currentIndex, idx + 1 < playlist.count else {
            return false
        }
        let nextIndex = idx + 1
        let nextSound = playlist[nextIndex]
        currentIndex = nextIndex
        CalmCentreStore.shared.syncActiveAsmrSound(nextSound)
        startPlayback(for: nextSound)
        return true
    }

    func pause() {
        audioPlayer?.pause()
        isPlaying = false
        currentTime = audioPlayer?.currentTime ?? currentTime
        stopProgressTimer()
    }

    func resume() {
        guard let player = audioPlayer else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        player.play()
        isPlaying = true
        startProgressTimer()
    }

    func stop() {
        stopProgressTimer()
        audioPlayer?.delegate = nil
        audioPlayer?.stop()
        audioPlayer = nil
        currentSound = nil
        currentSoundName = nil
        playlist = []
        currentIndex = nil
        duration = 0
        currentTime = 0
        isPlaying = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // Seek to a specific time in seconds.
    func seek(to time: TimeInterval) {
        guard let player = audioPlayer else { return }
        let clampedTime = max(0, min(time, player.duration))
        player.currentTime = clampedTime
        currentTime = clampedTime
    }

    func setVolume(_ volume: Float) {
        currentVolume = volume
        audioPlayer?.volume = volume
    }

    // MARK: - Progress Timer

    private func startProgressTimer() {
        stopProgressTimer()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let player = self.audioPlayer else { return }
                self.currentTime = player.currentTime
                self.duration = player.duration
            }
        }
    }

    private func stopProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    // MARK: - AVAudioPlayerDelegate

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard self.audioPlayer === player else { return }

            guard flag else {
                self.stopProgressTimer()
                self.isPlaying = false
                return
            }

            if !self.playNext() {
                self.stopProgressTimer()
                player.currentTime = 0
                self.currentTime = 0
                self.isPlaying = false
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }
}

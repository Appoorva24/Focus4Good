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

    // Remote (Supabase Storage) streaming playback. A single AVPlayer is reused and
    // recently used AVPlayerItems are cached so replaying a sound avoids re-fetching it.
    private let streamingPlayer = AVPlayer()
    private var streamingItemCache: [(url: String, item: AVPlayerItem)] = []
    private var streamingStatusObservation: NSKeyValueObservation?
    private var streamingTimeObserver: Any?
    private var streamingEndObserver: NSObjectProtocol?
    private var streamingLoadToken: UUID?

    private(set) var isLoading = false
    private(set) var loadError: String?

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
        setupAudioSessionObservers()
    }

    private func setupAudioSessionObservers() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let info = notification.userInfo,
                  let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
            Task { @MainActor in
                switch type {
                case .began:
                    if self.isPlaying { self.pause() }
                case .ended:
                    if let optionsValue = info[AVAudioSessionInterruptionOptionKey] as? UInt,
                       AVAudioSession.InterruptionOptions(rawValue: optionsValue).contains(.shouldResume) {
                        self.resume()
                    }
                @unknown default:
                    break
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let info = notification.userInfo,
                  let reasonValue = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue),
                  reason == .oldDeviceUnavailable else { return }
            Task { @MainActor in
                if self.isPlaying { self.pause() }
            }
        }
    }

    private var hasLoadedPlayer: Bool {
        audioPlayer != nil || (streamingPlayer.currentItem != nil && loadError == nil)
    }

    // Whether the given sound is already loaded (playing or paused).
    func isLoaded(soundName: String) -> Bool {
        currentSoundName == soundName && hasLoadedPlayer
    }

    func isLoaded(sound: AsmrSound) -> Bool {
        if let currentSound {
            return currentSound.id == sound.id && hasLoadedPlayer
        }
        return currentSoundName == sound.name && hasLoadedPlayer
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
        tearDownPlayers()

        // Configure audio session
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)

        isLoading = false
        loadError = nil

        if let remoteURL = remoteURL(for: sound) {
            startStreamingPlayback(for: sound, url: remoteURL)
        } else {
            startLocalPlayback(for: sound, session: session)
        }
    }

    private func remoteURL(for sound: AsmrSound) -> URL? {
        guard !sound.audioUrl.isEmpty,
              let url = URL(string: sound.audioUrl),
              url.scheme == "https" else { return nil }
        return url
    }

    private func startLocalPlayback(for sound: AsmrSound, session: AVAudioSession) {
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

    private func tearDownPlayers() {
        streamingLoadToken = nil
        streamingStatusObservation = nil
        if let streamingTimeObserver {
            streamingPlayer.removeTimeObserver(streamingTimeObserver)
            self.streamingTimeObserver = nil
        }
        if let streamingEndObserver {
            NotificationCenter.default.removeObserver(streamingEndObserver)
            self.streamingEndObserver = nil
        }
        streamingPlayer.pause()
        streamingPlayer.replaceCurrentItem(with: nil)

        audioPlayer?.delegate = nil
        audioPlayer?.stop()
        audioPlayer = nil
    }

    private func startStreamingPlayback(for sound: AsmrSound, url: URL) {
        let token = UUID()
        streamingLoadToken = token
        currentSound = sound
        currentSoundName = sound.name
        isPlaying = false
        isLoading = true
        loadError = nil
        duration = 0
        currentTime = 0

        let item: AVPlayerItem
        let isReusingItem: Bool
        if let cachedIndex = streamingItemCache.firstIndex(where: { $0.url == url.absoluteString }) {
            let cached = streamingItemCache.remove(at: cachedIndex)
            streamingItemCache.append(cached)
            item = cached.item
            isReusingItem = true
        } else {
            item = AVPlayerItem(url: url)
            streamingItemCache.append((url.absoluteString, item))
            if streamingItemCache.count > 3 {
                streamingItemCache.removeFirst()
            }
            isReusingItem = false
        }

        streamingPlayer.replaceCurrentItem(with: item)
        streamingPlayer.volume = currentVolume
        if isReusingItem {
            streamingPlayer.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        }

        streamingStatusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                guard let self, self.streamingLoadToken == token else { return }
                switch item.status {
                case .readyToPlay:
                    let seconds = CMTimeGetSeconds(item.duration)
                    if seconds.isFinite && seconds > 0 {
                        self.duration = seconds
                    }
                    self.isLoading = false
                    self.loadError = nil
                    self.streamingPlayer.play()
                    self.isPlaying = true
                    self.installStreamingTimeObserver()
                case .failed:
                    self.isLoading = false
                    self.isPlaying = false
                    self.loadError = item.error?.localizedDescription ?? "Unable to load audio"
                    self.streamingItemCache.removeAll { $0.item === item }
                    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }

        streamingEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.streamingLoadToken == token else { return }
                self.currentTime = 0
                if !self.playNext() {
                    self.isPlaying = false
                    self.streamingPlayer.pause()
                    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                }
            }
        }

        streamingPlayer.play()
    }

    private func installStreamingTimeObserver() {
        guard streamingTimeObserver == nil else { return }
        streamingTimeObserver = streamingPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 4),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, let item = self.streamingPlayer.currentItem else { return }
                self.currentTime = CMTimeGetSeconds(time)
                let seconds = CMTimeGetSeconds(item.duration)
                if seconds.isFinite && seconds > 0 {
                    self.duration = seconds
                }
            }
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
        if streamingPlayer.currentItem != nil {
            streamingPlayer.pause()
            currentTime = CMTimeGetSeconds(streamingPlayer.currentTime())
        } else {
            audioPlayer?.pause()
            currentTime = audioPlayer?.currentTime ?? currentTime
        }
        isPlaying = false
        stopProgressTimer()
    }

    func resume() {
        guard loadError == nil else { return }
        let isStreaming = streamingPlayer.currentItem != nil
        guard isStreaming || audioPlayer != nil else { return }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)

        if isStreaming {
            streamingPlayer.play()
            installStreamingTimeObserver()
        } else {
            audioPlayer?.play()
            startProgressTimer()
        }
        isPlaying = true
    }

    func stop() {
        stopProgressTimer()
        tearDownPlayers()
        currentSound = nil
        currentSoundName = nil
        playlist = []
        currentIndex = nil
        duration = 0
        currentTime = 0
        isPlaying = false
        isLoading = false
        loadError = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // Seek to a specific time in seconds.
    func seek(to time: TimeInterval) {
        if streamingPlayer.currentItem != nil {
            let clampedTime = max(0, min(time, duration > 0 ? duration : time))
            streamingPlayer.seek(
                to: CMTime(seconds: clampedTime, preferredTimescale: 600),
                toleranceBefore: .zero,
                toleranceAfter: .zero
            )
            currentTime = clampedTime
        } else {
            guard let player = audioPlayer else { return }
            let clampedTime = max(0, min(time, player.duration))
            player.currentTime = clampedTime
            currentTime = clampedTime
        }
    }

    func setVolume(_ volume: Float) {
        currentVolume = volume
        audioPlayer?.volume = volume
        streamingPlayer.volume = volume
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

import Foundation
import Supabase

@MainActor
@Observable
class CalmCentreStore {

    
    var breathingSessions: [BreathingSession] = []
    var jpmrSessions: [JpmrSession] = []
    var guidedMeditationSessions: [GuidedMeditationSession] = []
    var asmrSounds: [AsmrSound] = []
    var favouriteAsmrSoundIds: Set<UUID> = []
    var recentAsmrSounds: [AsmrSound] = []
    var brainDumpFolders: [BrainDumpFolder] = []
    var brainDumpEntries: [BrainDumpEntry] = []
    var activeAsmrSound: AsmrSound?
    var isASMRPlayerPresented = false
    var showGlobalASMRPlayer = false
    var isTabBarHidden = false
    var isLoading = false
    var errorMessage: String?

    
    var favouriteAsmrSounds: [AsmrSound] {
        let allSounds = ASMRData.playlists.flatMap { $0.sounds }
        var uniqueSounds: [AsmrSound] = []
        var seenIds: Set<UUID> = []
        for sound in allSounds {
            if favouriteAsmrSoundIds.contains(sound.id) && !seenIds.contains(sound.id) {
                uniqueSounds.append(sound)
                seenIds.insert(sound.id)
            }
        }
        return uniqueSounds
    }
    var asmrSoundsByCategory: [String: [AsmrSound]] { Dictionary(grouping: asmrSounds, by: { $0.category }) }
    var recentBrainDumpEntries: [BrainDumpEntry] { brainDumpEntries.sorted { $0.createdAt > $1.createdAt } }

    var totalCalmMinutesToday: Int {
        let cal = Calendar.current
        let b = breathingSessions.filter { cal.isDateInToday($0.completedAt) }.reduce(0) { $0 + ($1.durationSeconds > 0 ? max(1, Int((Double($1.durationSeconds) / 60.0).rounded())) : 0) }
        let j = jpmrSessions.filter { cal.isDateInToday($0.completedAt) }.reduce(0) { $0 + ($1.durationSeconds > 0 ? max(1, Int((Double($1.durationSeconds) / 60.0).rounded())) : 0) }
        let m = guidedMeditationSessions.filter { cal.isDateInToday($0.completedAt) }.reduce(0) { $0 + ($1.durationSeconds > 0 ? max(1, Int((Double($1.durationSeconds) / 60.0).rounded())) : 0) }
        return b + j + m
    }

    func brainDumpEntries(in folder: BrainDumpFolder) -> [BrainDumpEntry] {
        brainDumpEntries.filter { $0.folderId == folder.id }
    }

    static let shared = CalmCentreStore()
    private var currentUserId: UUID?

    private var favAsmrKey: String? {
        currentUserId.map { "favourite_asmr_sound_ids_\($0.uuidString)" }
    }

    private var recentAsmrKey: String? {
        currentUserId.map { "recent_asmr_sounds_\($0.uuidString)" }
    }

    private func configureForUser(_ userId: UUID) {
        if currentUserId != userId {
            currentUserId = userId
            favouriteAsmrSoundIds = []
            recentAsmrSounds = []
            if let key = favAsmrKey, let favStrings = UserDefaults.standard.stringArray(forKey: key) {
                favouriteAsmrSoundIds = Set(favStrings.compactMap { UUID(uuidString: $0) })
            }
            if let key = recentAsmrKey,
               let data = UserDefaults.standard.data(forKey: key),
               let saved = try? JSONDecoder().decode([AsmrSound].self, from: data) {
                recentAsmrSounds = saved
            }
        }
    }

    private init() {
        // Clean up any previously saved local braindump files so no data is stored locally
        let urls = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
        if let docDir = urls.first {
            let entriesFile = docDir.appendingPathComponent("braindump_entries.json")
            let foldersFile = docDir.appendingPathComponent("braindump_folders.json")
            try? FileManager.default.removeItem(at: entriesFile)
            try? FileManager.default.removeItem(at: foldersFile)
        }
    }

    func fetchBreathingSessions(userId: UUID) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched: [BreathingSession] = try await SupabaseManager.shared.client
                .from("breathing_sessions")
                .select()
                .eq("user_id", value: userId.uuidString)
                .execute()
                .value
            breathingSessions = fetched
        } catch { print("Fetch error: \(error)") }
    }

    func fetchJpmrSessions(userId: UUID) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched: [JpmrSession] = try await SupabaseManager.shared.client
                .from("jpmr_sessions")
                .select()
                .eq("user_id", value: userId.uuidString)
                .execute()
                .value
            jpmrSessions = fetched
        } catch { print("Fetch error: \(error)") }
    }

    func fetchGuidedMeditationSessions(userId: UUID) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched: [GuidedMeditationSession] = try await SupabaseManager.shared.client
                .from("guided_meditation_sessions")
                .select()
                .eq("user_id", value: userId.uuidString)
                .execute()
                .value
            guidedMeditationSessions = fetched
        } catch { print("Fetch error: \(error)") }
    }

    func fetchAsmrSounds() async {
        // Sounds are hardcoded in ASMRData.swift, no need to fetch unless moved to DB.
    }

    func fetchFavouriteAsmrSounds(userId: UUID) async {
        configureForUser(userId)
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched: [UserFavouriteAsmrSound] = try await SupabaseManager.shared.client
                .from("user_favourite_asmr_sounds")
                .select()
                .eq("user_id", value: userId.uuidString)
                .execute()
                .value
            favouriteAsmrSoundIds = Set(fetched.map { $0.soundId })
            if let key = favAsmrKey {
                UserDefaults.standard.set(favouriteAsmrSoundIds.map { $0.uuidString }, forKey: key)
            }
        } catch {
            errorMessage = error.localizedDescription
            print("Fetch error: \(error)")
        }
    }

    func fetchBrainDumpFolders(userId: UUID) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched: [BrainDumpFolder] = try await SupabaseManager.shared.client
                .from("brain_dump_folders")
                .select()
                .eq("user_id", value: userId.uuidString)
                .execute()
                .value
            brainDumpFolders = fetched
        } catch { print("Fetch error: \(error)") }
    }

    func fetchBrainDumpEntries(userId: UUID) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched: [BrainDumpEntry] = try await SupabaseManager.shared.client
                .from("brain_dump_entries")
                .select()
                .eq("user_id", value: userId.uuidString)
                .order("created_at", ascending: false)
                .execute()
                .value
            brainDumpEntries = fetched
        } catch { print("Fetch error: \(error)") }
    }

    // MARK: - Log Sessions
    func logBreathingSession(userId: UUID, cyclesCompleted: Int, durationSeconds: Int) async {
        let points = cyclesCompleted * 10
        let session = BreathingSession(userId: userId, cyclesCompleted: cyclesCompleted, durationSeconds: durationSeconds, pointsEarned: points, completedAt: Date())
        breathingSessions.append(session)
        do {
            try await SupabaseManager.shared.client.from("breathing_sessions").insert(session).execute()
        } catch { print("Insert error: \(error)") }
        await UserStore.shared.updateFocusPoints(by: points)
        let mins = durationSeconds > 0 ? max(1, Int((Double(durationSeconds) / 60.0).rounded())) : 0
        await ProgressStore.shared.addCalmCentreTime(minutes: mins, userId: userId)
        await ProgressStore.shared.addPointsEarned(points: points, userId: userId)
    }

    func logJpmrSession(userId: UUID, durationSeconds: Int) async {
        let points = 30
        let session = JpmrSession(userId: userId, durationSeconds: durationSeconds, pointsEarned: points, completedAt: Date())
        jpmrSessions.append(session)
        do {
            try await SupabaseManager.shared.client.from("jpmr_sessions").insert(session).execute()
        } catch {
            errorMessage = error.localizedDescription
            print("Insert error: \(error)")
        }
        await UserStore.shared.updateFocusPoints(by: points)
        let mins = durationSeconds > 0 ? max(1, Int((Double(durationSeconds) / 60.0).rounded())) : 0
        await ProgressStore.shared.addCalmCentreTime(minutes: mins, userId: userId)
        await ProgressStore.shared.addPointsEarned(points: points, userId: userId)
    }

    func logGuidedMeditationSession(userId: UUID, meditationName: String, durationSeconds: Int) async {
        let points = 50
        let session = GuidedMeditationSession(userId: userId, meditationName: meditationName, durationSeconds: durationSeconds, pointsEarned: points, completedAt: Date())
        guidedMeditationSessions.append(session)
        do {
            try await SupabaseManager.shared.client.from("guided_meditation_sessions").insert(session).execute()
        } catch {
            errorMessage = error.localizedDescription
            print("Insert error: \(error)")
        }
        await UserStore.shared.updateFocusPoints(by: points)
        let mins = durationSeconds > 0 ? max(1, Int((Double(durationSeconds) / 60.0).rounded())) : 0
        await ProgressStore.shared.addCalmCentreTime(minutes: mins, userId: userId)
        await ProgressStore.shared.addPointsEarned(points: points, userId: userId)
    }

    // MARK: - ASMR
    @MainActor
    func playAsmrSound(_ sound: AsmrSound, in queue: [AsmrSound]? = nil) {
        let resolvedQueue = (queue?.isEmpty == false) ? queue! : Self.defaultAsmrPlaylist(for: sound)
        activeAsmrSound = sound
        saveRecentAsmrSound(sound)
        ASMRAudioService.shared.play(sound: sound, in: resolvedQueue)
    }

    @MainActor
    func syncActiveAsmrSound(_ sound: AsmrSound) {
        activeAsmrSound = sound
        saveRecentAsmrSound(sound)
    }

    private static func defaultAsmrPlaylist(for sound: AsmrSound) -> [AsmrSound] {
        if let playlist = ASMRData.playlists.first(where: { playlist in
            playlist.sounds.contains { $0.id == sound.id || $0.name == sound.name }
        }) {
            return playlist.sounds
        }
        return [sound]
    }

    func saveRecentAsmrSound(_ sound: AsmrSound) {
        recentAsmrSounds.removeAll { $0.name == sound.name }
        recentAsmrSounds.insert(sound, at: 0)
        if recentAsmrSounds.count > 10 {
            recentAsmrSounds = Array(recentAsmrSounds.prefix(10))
        }
        if let key = recentAsmrKey, let encoded = try? JSONEncoder().encode(recentAsmrSounds) {
            UserDefaults.standard.set(encoded, forKey: key)
        }
    }

    func stopAsmrSound() { activeAsmrSound = nil }

    func toggleAsmrFavourite(soundId: UUID, userId: UUID) {
        configureForUser(userId)
        if favouriteAsmrSoundIds.contains(soundId) {
            favouriteAsmrSoundIds.remove(soundId)
            if let key = favAsmrKey {
                UserDefaults.standard.set(favouriteAsmrSoundIds.map { $0.uuidString }, forKey: key)
            }
            Task {
                do {
                    try await SupabaseManager.shared.client.from("user_favourite_asmr_sounds")
                        .delete()
                        .eq("user_id", value: userId.uuidString)
                        .eq("sound_id", value: soundId.uuidString)
                        .execute()
                } catch {
                    errorMessage = error.localizedDescription
                    print("Delete error: \(error)")
                }
            }
        } else {
            favouriteAsmrSoundIds.insert(soundId)
            if let key = favAsmrKey {
                UserDefaults.standard.set(favouriteAsmrSoundIds.map { $0.uuidString }, forKey: key)
            }
            let fav = UserFavouriteAsmrSound(userId: userId, soundId: soundId, savedAt: Date())
            Task {
                do {
                    try await SupabaseManager.shared.client.from("user_favourite_asmr_sounds").insert(fav).execute()
                } catch {
                    errorMessage = error.localizedDescription
                    print("Insert error: \(error)")
                }
            }
        }
    }

    // MARK: - Brain Dump Folders
    func addBrainDumpFolder(name: String, userId: UUID) {
        let folder = BrainDumpFolder(userId: userId, name: name, entryCount: 0)
        brainDumpFolders.append(folder)
        Task {
            do {
                try await SupabaseManager.shared.client.from("brain_dump_folders").insert(folder).execute()
            } catch { print("Insert error: \(error)") }
        }
    }

    func updateBrainDumpFolder(_ folder: BrainDumpFolder) {
        if let index = brainDumpFolders.firstIndex(where: { $0.id == folder.id }) {
            brainDumpFolders[index] = folder
            Task {
                do {
                    try await SupabaseManager.shared.client.from("brain_dump_folders")
                        .update(folder)
                        .eq("id", value: folder.id.uuidString)
                        .execute()
                } catch { print("Update error: \(error)") }
            }
        }
    }

    private struct ClearFolderPayload: Encodable {
        let folderId: UUID? = nil
        enum CodingKeys: String, CodingKey {
            case folderId = "folder_id"
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeNil(forKey: .folderId)
        }
    }

    func deleteBrainDumpFolder(_ folder: BrainDumpFolder) {
        brainDumpFolders.removeAll { $0.id == folder.id }
        let clearedEntryIds = brainDumpEntries.filter { $0.folderId == folder.id }.map { $0.id }
        for i in brainDumpEntries.indices where brainDumpEntries[i].folderId == folder.id {
            brainDumpEntries[i].folderId = nil
        }
        Task {
            for entryId in clearedEntryIds {
                do {
                    try await SupabaseManager.shared.client.from("brain_dump_entries")
                        .update(ClearFolderPayload())
                        .eq("id", value: entryId.uuidString)
                        .execute()
                } catch {
                    errorMessage = error.localizedDescription
                    print("Update error: \(error)")
                }
            }
            do {
                try await SupabaseManager.shared.client.from("brain_dump_folders")
                    .delete()
                    .eq("id", value: folder.id.uuidString)
                    .execute()
            } catch {
                errorMessage = error.localizedDescription
                print("Delete error: \(error)")
            }
        }
    }

    // MARK: - Brain Dump Entries
    func addBrainDumpEntry(content: String, drawingData: Data? = nil, title: String? = nil, userId: UUID, folderId: UUID? = nil) async {
        let points = 10
        let entry = BrainDumpEntry(userId: userId, folderId: folderId, title: title, content: content, drawingData: drawingData, pointsEarned: points, createdAt: Date())
        brainDumpEntries.insert(entry, at: 0)
        if let folderId, let index = brainDumpFolders.firstIndex(where: { $0.id == folderId }) {
            brainDumpFolders[index].entryCount += 1
            let folder = brainDumpFolders[index]
            do {
                try await SupabaseManager.shared.client.from("brain_dump_folders").update(folder).eq("id", value: folder.id.uuidString).execute()
            } catch { print("Update error: \(error)") }
        }
        do {
            try await SupabaseManager.shared.client.from("brain_dump_entries").insert(entry).execute()
        } catch { print("Insert error: \(error)") }
        await UserStore.shared.updateFocusPoints(by: points)
        await ProgressStore.shared.addPointsEarned(points: points, userId: userId)
    }

    func updateBrainDumpEntry(_ entry: BrainDumpEntry) {
        if let index = brainDumpEntries.firstIndex(where: { $0.id == entry.id }) {
            brainDumpEntries[index] = entry
            Task {
                do {
                    try await SupabaseManager.shared.client.from("brain_dump_entries")
                        .update(entry)
                        .eq("id", value: entry.id.uuidString)
                        .execute()
                } catch { print("Update error: \(error)") }
            }
        }
    }

    func deleteBrainDumpEntry(_ entry: BrainDumpEntry) {
        brainDumpEntries.removeAll { $0.id == entry.id }
        if let folderId = entry.folderId, let index = brainDumpFolders.firstIndex(where: { $0.id == folderId }) {
            brainDumpFolders[index].entryCount = max(0, brainDumpFolders[index].entryCount - 1)
            let folder = brainDumpFolders[index]
            Task {
                do {
                    try await SupabaseManager.shared.client.from("brain_dump_folders").update(folder).eq("id", value: folder.id.uuidString).execute()
                } catch { print("Update error: \(error)") }
            }
        }
        Task {
            do {
                try await SupabaseManager.shared.client.from("brain_dump_entries")
                    .delete()
                    .eq("id", value: entry.id.uuidString)
                    .execute()
            } catch { print("Delete error: \(error)") }
        }
    }

    func clearData() {
        if let key = favAsmrKey {
            UserDefaults.standard.removeObject(forKey: key)
        }
        if let key = recentAsmrKey {
            UserDefaults.standard.removeObject(forKey: key)
        }
        currentUserId = nil
        breathingSessions.removeAll()
        jpmrSessions.removeAll()
        guidedMeditationSessions.removeAll()
        asmrSounds.removeAll()
        favouriteAsmrSoundIds.removeAll()
        recentAsmrSounds.removeAll()
        brainDumpFolders.removeAll()
        brainDumpEntries.removeAll()
        activeAsmrSound = nil
        errorMessage = nil
        UserDefaults.standard.removeObject(forKey: "favourite_asmr_sound_ids")
        UserDefaults.standard.removeObject(forKey: "recent_asmr_sounds")
    }
}

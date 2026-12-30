import Foundation
import Supabase
import AuthenticationServices
import CryptoKit
import Auth

@MainActor
@Observable
class UserStore {
    
    // MARK: - State
    var currentUser: User?
    var userSettings: UserSettings?
    var isAuthenticated = false
    var isAwaitingEmailVerification = false
    var pendingVerificationEmail = ""
    var isLoading = false
    var errorMessage: String?
    var showNewUserBonusPopup = false
    /// Raw nonce for Apple Sign-In verification
    private var currentNonce: String?
    var isSessionReady = false
    var hasMfaEnabled = false
    var isMfaRequired = false
    var currentMfaFactorId: String?

    
    static let shared = UserStore()
    
    private var client: SupabaseClient { SupabaseManager.shared.client }
    
    init() {
        Task {
            await restoreSession()
        }
    }

    private func isSessionEmailConfirmed(_ session: Session) -> Bool {
        if session.user.emailConfirmedAt != nil {
            return true
        }
        // External OAuth providers (e.g. Apple/Google) do not require email OTP confirmation
        if let provider = session.user.appMetadata["provider"]?.stringValue,
           provider != "email" {
            return true
        }
        return false
    }

    func restoreSession() async {
        do {
            let session = try await client.auth.session
            if !isSessionEmailConfirmed(session) {
                self.currentUser = nil
                self.isAuthenticated = false
                self.pendingVerificationEmail = session.user.email ?? ""
                self.isAwaitingEmailVerification = true
                self.isSessionReady = true
                return
            }
            let userId = session.user.id
            await fetchCurrentUser(userId: userId)
            self.isAwaitingEmailVerification = false
            self.pendingVerificationEmail = ""
            self.isAuthenticated = true
            await loadUserData(userId: userId)
        } catch {
            self.currentUser = nil
            self.isAuthenticated = false
        }
        self.isSessionReady = true
    }

    func loginAsDemoUser() {
        var user = DummyData.currentUser
        let savedPoints = UserDefaults.standard.object(forKey: "user_focus_points_\(user.id.uuidString)") as? Int ?? user.focusPoints
        let savedStreak = UserDefaults.standard.object(forKey: "user_current_streak_\(user.id.uuidString)") as? Int ?? user.currentStreak
        let savedBest = UserDefaults.standard.object(forKey: "user_best_streak_\(user.id.uuidString)") as? Int ?? user.bestStreak
        user.focusPoints = savedPoints
        user.currentStreak = savedStreak
        user.bestStreak = savedBest
        self.currentUser = user
        self.isAuthenticated = true
        self.isSessionReady = true
    }
    
    // MARK: - Auth

    /// Creates a new Supabase Auth account and initiates in-app email OTP verification.
    /// Returns `true` when the app should navigate to the 6-digit OTP verification screen.
    @discardableResult
    func signUp(fullName: String, email: String, password: String) async -> Bool {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let trimmedName = fullName.trimmingCharacters(in: .whitespacesAndNewlines)

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let response = try await client.auth.signUp(
                email: trimmedEmail,
                password: password,
                data: ["full_name": .string(trimmedName)]
            )

            // When email confirmation is enabled in Supabase, signing up an already-registered
            // email returns a user object with an empty `identities` array instead of throwing.
            if let identities = response.user.identities, identities.isEmpty {
                errorMessage = "An account with this email already exists. Please sign in instead."
                return false
            }

            // Never navigate straight to Home after signup; require in-app OTP verification.
            isAuthenticated = false
            isMfaRequired = false
            pendingVerificationEmail = trimmedEmail
            isAwaitingEmailVerification = true
            return true
        } catch {
            errorMessage = mapFriendlyError(error)
            return false
        }
    }

    /// Verifies the 6-digit signup OTP code inside the app.
    /// Keeps `isAuthenticated = false` until the user taps "Continue to Focus4Good" on the success screen.
    func verifySignUpOTP(email: String, code: String) async -> Bool {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let response = try await client.auth.verifyOTP(
                email: trimmedEmail,
                token: trimmedCode,
                type: .signup
            )

            let userId = response.user.id
            await fetchCurrentUser(userId: userId)
            await loadUserData(userId: userId)
            isMfaRequired = false
            // Keep `isAwaitingEmailVerification = true` so the success screen stays visible
            // until the user taps "Continue to Focus4Good".
            return true
        } catch {
            errorMessage = mapFriendlyError(error, isOTPContext: true)
            return false
        }
    }

    /// Resends the signup email OTP verification code.
    func resendSignUpOTP(email: String) async -> Bool {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        errorMessage = nil
        do {
            try await client.auth.resend(email: trimmedEmail, type: .signup)
            return true
        } catch {
            errorMessage = mapFriendlyError(error)
            return false
        }
    }

    /// Called when the user taps "Continue to Focus4Good" on the Verification Success screen.
    func completeEmailVerification() {
        isAwaitingEmailVerification = false
        pendingVerificationEmail = ""
        errorMessage = nil
        isAuthenticated = true
    }

    /// Clears pending signup verification when user taps "Change Email".
    func cancelPendingVerification() {
        isAwaitingEmailVerification = false
        pendingVerificationEmail = ""
        errorMessage = nil
    }

    /// Authenticates an existing user. Returns `false` if email confirmation is still pending
    /// (and sets `isAwaitingEmailVerification = true` so the UI can guide them to OTP verification).
    @discardableResult
    func signIn(email: String, password: String) async -> Bool {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let session = try await client.auth.signIn(
                email: trimmedEmail,
                password: password
            )

            if !isSessionEmailConfirmed(session) {
                isAuthenticated = false
                pendingVerificationEmail = trimmedEmail
                isAwaitingEmailVerification = true
                errorMessage = "Please verify your email address before signing in."
                return false
            }

            let userId = session.user.id
            await fetchCurrentUser(userId: userId)
            isAwaitingEmailVerification = false
            pendingVerificationEmail = ""
            isMfaRequired = false
            isAuthenticated = true
            await loadUserData(userId: userId)
            return true
        } catch {
            let raw = error.localizedDescription.lowercased()
            if raw.contains("email not confirmed") || raw.contains("not confirmed") {
                pendingVerificationEmail = trimmedEmail
                isAwaitingEmailVerification = true
                errorMessage = "Please verify your email address first."
            } else {
                errorMessage = mapFriendlyError(error)
            }
            return false
        }
    }

    /// Used by `AuthManager` after Apple Sign-In succeeds so profile sync & data load share one path.
    func completeExternalSignIn(userId: UUID, fullName: String? = nil, email: String? = nil) async {
        await fetchCurrentUser(userId: userId)
        let trimmedName = fullName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEmail = email?.trimmingCharacters(in: .whitespacesAndNewlines)

        if let trimmedName, !trimmedName.isEmpty,
           (currentUser?.fullName.isEmpty ?? true) || currentUser?.fullName == "User" {
            await updateProfile(fullName: trimmedName, profileImageUrl: currentUser?.profileImageUrl)
        }
        if let trimmedEmail, !trimmedEmail.isEmpty,
           (currentUser?.email.isEmpty ?? true) {
            currentUser?.email = trimmedEmail
        }
        isAwaitingEmailVerification = false
        pendingVerificationEmail = ""
        isMfaRequired = false
        isAuthenticated = true
        await loadUserData(userId: userId)
    }

    /// Maps raw Supabase / network errors into friendly, user-readable messages.
    func mapFriendlyError(_ error: Error, isOTPContext: Bool = false) -> String {
        let lower = error.localizedDescription.lowercased()

        if isOTPContext {
            if lower.contains("expired") {
                return "This verification code has expired. Please request a new one."
            }
            if lower.contains("invalid") || lower.contains("token") || lower.contains("otp") {
                return "Incorrect verification code. Please check the 6 digits and try again."
            }
        }

        if lower.contains("invalid login credentials") || lower.contains("invalid credentials") {
            return "Incorrect email or password. Please try again."
        }
        if lower.contains("already registered") || lower.contains("already exists") || lower.contains("user already") {
            return "An account with this email already exists. Please sign in instead."
        }
        if lower.contains("email rate limit") || lower.contains("rate limit") || lower.contains("too many requests") {
            return "Too many attempts. Please wait a moment and try again."
        }
        if lower.contains("weak") || lower.contains("password should be at least") {
            return "Password is too weak. Use at least 8 characters with letters and numbers."
        }
        if lower.contains("invalid email") || lower.contains("unable to validate email") {
            return "Please enter a valid email address."
        }
        if lower.contains("email not confirmed") {
            return "Please verify your email address before signing in."
        }
        if lower.contains("network") || lower.contains("internet") || lower.contains("offline") || lower.contains("timed out") {
            return "Network error. Please check your connection and try again."
        }
        if lower.contains("new password should be different") {
            return "Please choose a different password from your previous one."
        }
        return error.localizedDescription
    }
    
    // MARK: - Apple Sign-In
    
    /// Generates a cryptographic nonce for Apple Sign-In.
    /// Returns the SHA256 hash to pass to the ASAuthorizationAppleIDRequest.
    func prepareAppleSignIn() -> String {
        let nonce = randomNonceString()
        currentNonce = nonce
        return sha256(nonce)
    }
    
    /// Handles the Apple Sign-In credential after successful authorization.
    func handleAppleSignIn(credential: ASAuthorizationAppleIDCredential) async {
        guard let identityTokenData = credential.identityToken,
              let idToken = String(data: identityTokenData, encoding: .utf8),
              let nonce = currentNonce else {
            errorMessage = "Apple Sign-In failed: could not retrieve credentials."
            return
        }
        
        isLoading = true
        errorMessage = nil
        do {
            let session = try await client.auth.signInWithIdToken(
                credentials: .init(provider: .apple, idToken: idToken, nonce: nonce)
            )
            let formatter = PersonNameComponentsFormatter()
            let fullName = credential.fullName.map { formatter.string(from: $0) }
            let email = credential.email
            await completeExternalSignIn(
                userId: session.user.id,
                fullName: fullName,
                email: email
            )
        } catch {
            errorMessage = mapFriendlyError(error)
        }
        isLoading = false
        currentNonce = nil
    }
    
    // MARK: - Google Sign-In (Supabase OAuth)
    
    func signInWithGoogle() async {
        isLoading = true
        errorMessage = nil
        do {
            let session = try await client.auth.signInWithOAuth(
                provider: .google,
                redirectTo: URL(string: "focus4good://login-callback")
            )
            let userId = session.user.id
            await fetchCurrentUser(userId: userId)
            isAuthenticated = true
            await loadUserData(userId: userId)
        } catch {
            // Don't show error when user cancels the web auth session
            if let sessionError = error as? ASWebAuthenticationSessionError,
               sessionError.code == .canceledLogin {
                // User cancelled — no error to display
            } else {
                errorMessage = error.localizedDescription
            }
        }
        isLoading = false
    }
    
    func signOut() {
        // Sign out from Supabase (fire-and-forget — local state clears immediately)
        Task { try? await client.auth.signOut() }
        handleRemoteSignOut()
    }

    func handleRemoteSignOut() {
        let previousUserId = currentUser?.id
        // Stop all active audio services immediately
        ASMRAudioService.shared.stop()
        DeepFocusAudioService.shared.stop()
        BreatheAudioService.shared.stopAll()
        JPMRAudioService.shared.stopAll()
        // Clear auth state
        currentUser = nil
        userSettings = nil
        isAuthenticated = false
        isAwaitingEmailVerification = false
        pendingVerificationEmail = ""
        isLoading = false
        errorMessage = nil
        isMfaRequired = false
        hasMfaEnabled = false
        currentMfaFactorId = nil
        showNewUserBonusPopup = false
        currentNonce = nil
        // Clear ALL cached store data
        TaskStore.shared.clearData()
        ProgressStore.shared.clearData()
        CommunityStore.shared.clearData()
        CalmCentreStore.shared.clearData()
        VolunteerStore.shared.clearData()
        UserDefaults.standard.removeObject(forKey: "unlockedBadgeIds")
        UserDefaults.standard.removeObject(forKey: "deep_focus_favourite")
        if let previousUserId {
            let suffix = previousUserId.uuidString
            UserDefaults.standard.removeObject(forKey: "unlockedBadgeIds_\(suffix)")
            UserDefaults.standard.removeObject(forKey: "deep_focus_favourite_\(suffix)")
            UserDefaults.standard.removeObject(forKey: "user_focus_points_\(suffix)")
            UserDefaults.standard.removeObject(forKey: "user_current_streak_\(suffix)")
            UserDefaults.standard.removeObject(forKey: "user_best_streak_\(suffix)")
            UserDefaults.standard.removeObject(forKey: "profileImage_\(suffix)")
            UserDefaults.standard.removeObject(forKey: "totalPointsDonated_\(suffix)")
            UserDefaults.standard.removeObject(forKey: "donationHistory_\(suffix)")
        }
        // Cancel pending notifications
        NotificationManager.shared.cancelAllNotifications()
    }

    private struct DeleteAccountResponse: Decodable {
        let success: Bool
        let error: String?
    }

    /// Permanently deletes the signed-in user's account via the server-side `delete-account` Edge Function.
    func deleteAccount() async -> Bool {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let session = try await client.auth.session
            let response: DeleteAccountResponse = try await client.functions.invoke(
                "delete-account",
                options: .init(headers: ["Authorization": "Bearer \(session.accessToken)"])
            )
            guard response.success else {
                errorMessage = response.error ?? "Could not delete your account. Please try again."
                return false
            }
            // Clear local keychain session without calling remote logout on the deleted user.
            try? await client.auth.signOut(scope: .local)
            handleRemoteSignOut()
            return true
        } catch {
            errorMessage = mapFriendlyError(error)
            return false
        }
    }
    
    // MARK: - Password Reset
    func sendPasswordResetEmail(email: String) async throws {
        try await client.auth.resetPasswordForEmail(email)
    }
    
    func verifyPasswordResetOTP(email: String, code: String) async throws {
        _ = try await client.auth.verifyOTP(email: email, token: code, type: .recovery)
    }
    
    func updateUserPassword(newPassword: String) async throws {
        _ = try await client.auth.update(user: UserAttributes(password: newPassword))
    }
    // MARK: - Email 2FA Methods
    
    func verifyLoginMFA(email: String, code: String) async {
        isLoading = true
        errorMessage = nil
        do {
            // Call Edge Function to verify OTP
            _ = try await client.functions.invoke(
                "verify-otp",
                options: .init(body: ["email": email, "otp": code])
            )
            
            let session = try await client.auth.session
            let userId = session.user.id
            await fetchCurrentUser(userId: userId)
            
            isAuthenticated = true
            isMfaRequired = false
            await loadUserData(userId: userId)
        } catch {
            errorMessage = "Invalid or expired OTP."
        }
        isLoading = false
    }

    // MARK: - Bulk data load (called after every auth)
    private func loadUserData(userId: UUID) async {
        // Fetch tasks first since completions depend on task IDs
        await TaskStore.shared.fetchTasks(userId: userId)
        await TaskStore.shared.fetchTaskCompletions(userId: userId)
        
        async let progress: ()    = ProgressStore.shared.fetchProgress(userId: userId)
        async let communities: () = CommunityStore.shared.fetchCommunities()
        async let categories: ()  = CommunityStore.shared.fetchCommunityCategories()
        async let ngos: ()        = VolunteerStore.shared.fetchNGOs()
        async let events: ()      = VolunteerStore.shared.fetchVolunteerEvents()
        async let regs: ()        = VolunteerStore.shared.fetchRegistrations(userId: userId)
        async let breathing: ()   = CalmCentreStore.shared.fetchBreathingSessions(userId: userId)
        async let jpmr: ()        = CalmCentreStore.shared.fetchJpmrSessions(userId: userId)
        async let meditation: ()  = CalmCentreStore.shared.fetchGuidedMeditationSessions(userId: userId)
        async let asmr: ()        = CalmCentreStore.shared.fetchAsmrSounds()
        async let favAsmr: ()     = CalmCentreStore.shared.fetchFavouriteAsmrSounds(userId: userId)
        async let folders: ()     = CalmCentreStore.shared.fetchBrainDumpFolders(userId: userId)
        async let entries: ()     = CalmCentreStore.shared.fetchBrainDumpEntries(userId: userId)
        _ = await (progress, communities, categories, ngos, events, regs, breathing, jpmr, meditation, asmr, favAsmr, folders, entries)
        
        // Ensure default community and posts exist
        await CommunityStore.shared.seedSondharaCommunityIfNeeded(userId: userId)
    }
    
    // MARK: - Profile CRUD
    func fetchCurrentUser(userId: UUID) async {
        isLoading = true
        do {
            let user: User = try await client
                .from("profiles")
                .select()
                .eq("id", value: userId.uuidString)
                .single()
                .execute()
                .value
            // Supabase server values are authoritative — sync local cache to match server
            UserDefaults.standard.set(user.focusPoints, forKey: "user_focus_points_\(user.id.uuidString)")
            UserDefaults.standard.set(user.currentStreak, forKey: "user_current_streak_\(user.id.uuidString)")
            UserDefaults.standard.set(user.bestStreak, forKey: "user_best_streak_\(user.id.uuidString)")
            currentUser = user
        } catch {
            print("⚠️ fetchCurrentUser: \(error.localizedDescription), using session fallback")
            let session = try? await client.auth.session
            let email = session?.user.email ?? ""
            let fallbackUser = User(
                id: userId,
                fullName: email.components(separatedBy: "@").first?.capitalized ?? "User",
                email: email,
                profileImageUrl: nil,
                authProvider: "email",
                focusPoints: 0,
                currentLevel: 1,
                bestStreak: 0,
                currentStreak: 0
            )
            currentUser = fallbackUser
        }
        isLoading = false
    }
    
    private struct ProfileUpdatePayload: Encodable {
        let fullName: String
        let profileImageUrl: String?
        
        enum CodingKeys: String, CodingKey {
            case fullName = "full_name"
            case profileImageUrl = "profile_image_url"
        }
        
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(fullName, forKey: .fullName)
            try c.encode(profileImageUrl, forKey: .profileImageUrl)
        }
    }
    
    func updateProfile(fullName: String, profileImageUrl: String?) async {
        guard let userId = currentUser?.id else { return }
        errorMessage = nil
        do {
            let trimmedUrl = profileImageUrl?.trimmingCharacters(in: .whitespacesAndNewlines)
            let payload = ProfileUpdatePayload(
                fullName: fullName,
                profileImageUrl: (trimmedUrl?.isEmpty == false) ? trimmedUrl : nil
            )
            try await client
                .from("profiles")
                .update(payload)
                .eq("id", value: userId.uuidString)
                .execute()
            
            // Update local state
            currentUser?.fullName = fullName
            currentUser?.profileImageUrl = payload.profileImageUrl
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    
    func updateFocusPoints(by amount: Int) async {
        guard var user = currentUser else { return }
        let newPoints = max(0, user.focusPoints + amount)
        user.focusPoints = newPoints
        currentUser = user
        UserDefaults.standard.set(newPoints, forKey: "user_focus_points_\(user.id.uuidString)")
        print("⭐️ Focus points updated: \(newPoints) (delta: \(amount))")
        
        do {
            try await client
                .from("profiles")
                .update(["focus_points": newPoints])
                .eq("id", value: user.id.uuidString)
                .execute()
        } catch {
            print("⚠️ Supabase sync updateFocusPoints: \(error.localizedDescription)")
        }
    }
    
    // MARK: - Focus Points Donation
    
    /// Total points donated across all time (persisted locally)
    var totalPointsDonated: Int {
        get { UserDefaults.standard.integer(forKey: "totalPointsDonated_\(currentUser?.id.uuidString ?? "")") }
        set { UserDefaults.standard.set(newValue, forKey: "totalPointsDonated_\(currentUser?.id.uuidString ?? "")") }
    }
    
    /// Donation history (persisted locally as JSON)
    var donationHistory: [DonationRecord] {
        get {
            guard let data = UserDefaults.standard.data(forKey: "donationHistory_\(currentUser?.id.uuidString ?? "")") else { return [] }
            return (try? JSONDecoder().decode([DonationRecord].self, from: data)) ?? []
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: "donationHistory_\(currentUser?.id.uuidString ?? "")")
            }
        }
    }
    
    /// Donate focus points toward an impact goal. Returns true on success.
    @discardableResult
    func donatePoints(for goal: ImpactGoal) async -> Bool {
        guard let user = currentUser, user.focusPoints >= goal.pointsCost else {
            errorMessage = "Not enough Focus Points"
            return false
        }
        
        // Deduct points
        await updateFocusPoints(by: -goal.pointsCost)
        
        // Track donation
        totalPointsDonated += goal.pointsCost
        let record = DonationRecord(goalTitle: goal.title, pointsSpent: goal.pointsCost, date: Date())
        donationHistory = [record] + donationHistory
        
        return true
    }
    
    func calculateStreak(from completionDates: Set<String>) -> (current: Int, best: Int) {
        guard !completionDates.isEmpty else { return (0, 0) }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())

        var currentStreak = 0
        var checkDate = today
        let todayStr = formatter.string(from: today)
        let yesterday = cal.date(byAdding: .day, value: -1, to: today)!
        let yesterdayStr = formatter.string(from: yesterday)

        if completionDates.contains(todayStr) {
            checkDate = today
        } else if completionDates.contains(yesterdayStr) {
            checkDate = yesterday
        } else {
            return (0, calculateBestStreak(from: completionDates, formatter: formatter, cal: cal))
        }

        while completionDates.contains(formatter.string(from: checkDate)) {
            currentStreak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: checkDate) else { break }
            checkDate = prev
        }

        let bestStreak = max(currentStreak, calculateBestStreak(from: completionDates, formatter: formatter, cal: cal))
        return (currentStreak, bestStreak)
    }

    private func calculateBestStreak(from completionDates: Set<String>, formatter: DateFormatter, cal: Calendar) -> Int {
        let dates = completionDates.compactMap { formatter.date(from: $0) }.map { cal.startOfDay(for: $0) }.sorted()
        var bestStreak = 0
        var runningStreak = 0
        var prevDate: Date? = nil

        for d in dates {
            if let p = prevDate {
                let diff = cal.dateComponents([.day], from: p, to: d).day ?? 0
                if diff == 1 {
                    runningStreak += 1
                } else if diff > 1 {
                    runningStreak = 1
                }
            } else {
                runningStreak = 1
            }
            prevDate = d
            bestStreak = max(bestStreak, runningStreak)
        }
        return bestStreak
    }

    func updateStreakFromCompletions(_ completionDates: Set<String>) async {
        let (current, best) = calculateStreak(from: completionDates)
        guard var user = currentUser else { return }
        if user.currentStreak != current || user.bestStreak != best {
            user.currentStreak = current
            user.bestStreak = max(user.bestStreak, best)
            currentUser = user
            UserDefaults.standard.set(user.currentStreak, forKey: "user_current_streak_\(user.id.uuidString)")
            UserDefaults.standard.set(user.bestStreak, forKey: "user_best_streak_\(user.id.uuidString)")
            
            do {
                try await client
                    .from("profiles")
                    .update(["current_streak": current, "best_streak": user.bestStreak])
                    .eq("id", value: user.id.uuidString)
                    .execute()
            } catch {
                print("⚠️ Supabase sync streak error: \(error.localizedDescription)")
            }
        }
    }

    func updateStreak(newStreak: Int) async {
        guard var user = currentUser else { return }
        do {
            var updates: [String: Int] = ["current_streak": newStreak]
            if newStreak > user.bestStreak {
                updates["best_streak"] = newStreak
            }
            try await client
                .from("profiles")
                .update(updates)
                .eq("id", value: user.id.uuidString)
                .execute()
            user.currentStreak = newStreak
            if newStreak > user.bestStreak { user.bestStreak = newStreak }
            currentUser = user
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    
    func updateLevel(to level: Int) async {
        guard var user = currentUser else { return }
        do {
            try await client
                .from("profiles")
                .update(["current_level": level])
                .eq("id", value: user.id.uuidString)
                .execute()
            user.currentLevel = level
            currentUser = user
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    
    // MARK: - Settings
    func fetchSettings() async {
        guard let userId = currentUser?.id else { return }
        isLoading = true
        do {
            let settings: [UserSettings] = try await client
                .from("user_settings")
                .select()
                .eq("user_id", value: userId.uuidString)
                .execute()
                .value
            userSettings = settings.first
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
    
    func updateSettings(_ settings: UserSettings) async {
        do {
            try await client
                .from("user_settings")
                .upsert(settings)
                .execute()
            userSettings = settings
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    
    // MARK: - Nonce Helpers (Apple Sign-In)
    
    private func randomNonceString(length: Int = 32) -> String {
        precondition(length > 0)
        var randomBytes = [UInt8](repeating: 0, count: length)
        let errorCode = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
        if errorCode != errSecSuccess {
            fatalError("Unable to generate nonce. SecRandomCopyBytes failed with OSStatus \(errorCode)")
        }
        let charset: [Character] = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        return String(randomBytes.map { charset[Int($0) % charset.count] })
    }
    
    private func sha256(_ input: String) -> String {
        let inputData = Data(input.utf8)
        let hashedData = SHA256.hash(data: inputData)
        return hashedData.compactMap { String(format: "%02x", $0) }.joined()
    }
}

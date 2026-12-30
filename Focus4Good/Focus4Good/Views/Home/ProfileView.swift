import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import Supabase
import Auth

struct ProfileView: View {
    @Environment(UserStore.self) private var userStore
    @Environment(\.dismiss) private var dismiss
    @State private var showSignOutAlert = false
    @State private var showEditProfile = false
    @State private var showNotificationsAlert = false
    @State private var showTimezoneAlert = false
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var profileImage: UIImage? = nil
    @State private var showPhotoError = false
    @State private var showDeleteAccountAlert = false
    @State private var isDeletingAccount = false
    @State private var deleteAccountError: String?

    private var userName: String { userStore.currentUser?.fullName ?? "User" }
    private var userEmail: String { userStore.currentUser?.email ?? "" }

    // Persistence key for profile image
    private var profileImageKey: String {
        "profileImage_\(userStore.currentUser?.id.uuidString ?? "default")"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.pageGradient.ignoresSafeArea()
                
                List {
                    // Profile Header
                    Section {
                        VStack(spacing: 16) {
                            // Large Avatar
                            ZStack {
                                if let uiImage = profileImage {
                                    Image(uiImage: uiImage)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 90, height: 90)
                                        .clipShape(Circle())
                                        .shadow(color: AppTheme.orange.opacity(0.3), radius: 10, y: 5)
                                } else {
                                    Circle()
                                        .fill(LinearGradient(colors: [AppTheme.orange, AppTheme.orange.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                        .frame(width: 90, height: 90)
                                        .shadow(color: AppTheme.orange.opacity(0.3), radius: 10, y: 5)
                                    
                                    if let firstChar = userStore.currentUser?.fullName.first, firstChar.isLetter {
                                        Text(String(firstChar).uppercased())
                                            .font(.system(size: 40, weight: .bold, design: .rounded))
                                            .foregroundStyle(.white)
                                    } else {
                                        Image(systemName: "person.fill")
                                            .font(.system(size: 40))
                                            .foregroundStyle(.white)
                                    }
                                }
                            }
                            .overlay(alignment: .bottomTrailing) {
                                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                                    ZStack {
                                        Circle()
                                            .fill(Color(.systemBackground))
                                            .frame(width: 30, height: 30)
                                            .shadow(color: .black.opacity(0.12), radius: 3, x: 0, y: 2)
                                        Image(systemName: "camera.fill")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(AppTheme.orange)
                                    }
                                }
                                .offset(x: 4, y: 4)
                            }
                            .padding(.top, 16)
                            
                            VStack(spacing: 4) {
                                Text(userName)
                                    .font(.title2.bold())
                                    .foregroundStyle(AppTheme.warmTextPrimary)
                                Text(userEmail)
                                    .font(.subheadline)
                                    .foregroundStyle(AppTheme.warmTextSecondary)
                            }
                            .padding(.bottom, 8)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets())

                    // Impact Dashboard
                    Section {
                        HStack(spacing: 12) {
                            impactStat(
                                icon: "star.fill",
                                value: "\(userStore.currentUser?.focusPoints ?? 0)",
                                label: "Focus Pts",
                                color: Color(hex: "F59E0B")
                            )
                            impactStat(
                                icon: "flame.fill",
                                value: "\(userStore.currentUser?.bestStreak ?? 0)",
                                label: "Best Streak",
                                color: AppTheme.sage
                            )
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 2)
                    } header: { Text("Your Impact").foregroundStyle(AppTheme.warmTextPrimary).textCase(nil) }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))

                    // Profile Section
                    Section {
                        settingsRow(icon: "person.text.rectangle.fill", label: "Edit Profile", color: AppTheme.orange) {
                            showEditProfile = true
                        }
                    } header: { Text("Profile").foregroundStyle(AppTheme.warmTextPrimary).textCase(nil) }
                    .listRowBackground(AppTheme.cardBg)

                    // App Settings Section
                    Section {
                        settingsRow(icon: "bell.badge.fill", label: "Notifications", color: AppTheme.rose) {
                            showNotificationsAlert = true
                        }
                        settingsRow(icon: "globe.americas.fill", label: "Timezone", color: AppTheme.sky) {
                            showTimezoneAlert = true
                        }
                    } header: { Text("App Settings").foregroundStyle(AppTheme.warmTextPrimary).textCase(nil) }
                    .listRowBackground(AppTheme.cardBg)

                    // Privacy & Permissions Section (existing working in-app views)
                    Section {
                        NavigationLink {
                            DataPrivacyView()
                        } label: {
                            navigationRowLabel(icon: "lock.shield.fill", label: "Data & Privacy", color: AppTheme.sage)
                        }
                        NavigationLink {
                            PermissionsView()
                        } label: {
                            navigationRowLabel(icon: "checkmark.shield.fill", label: "Permissions", color: AppTheme.orange)
                        }
                    } header: { Text("Privacy").foregroundStyle(AppTheme.warmTextPrimary).textCase(nil) }
                    .listRowBackground(AppTheme.cardBg)

                    // Sign Out & Delete Account
                    Section {
                        Button(role: .destructive) {
                            showSignOutAlert = true
                        } label: {
                            HStack(spacing: 14) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(AppTheme.destructive.opacity(0.12))
                                        .frame(width: 32, height: 32)
                                    Image(systemName: "rectangle.portrait.and.arrow.right")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(AppTheme.destructive)
                                }

                                Text("Sign Out")
                                    .font(.body)
                                    .foregroundStyle(AppTheme.destructive)
                                Spacer()
                            }
                            .padding(.vertical, 2)
                        }
                        .disabled(isDeletingAccount)

                        Button(role: .destructive) {
                            showDeleteAccountAlert = true
                        } label: {
                            HStack(spacing: 14) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(AppTheme.destructive.opacity(0.12))
                                        .frame(width: 32, height: 32)
                                    Image(systemName: "trash.fill")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(AppTheme.destructive)
                                }

                                Text(isDeletingAccount ? "Deleting Account..." : "Delete Account")
                                    .font(.body)
                                    .foregroundStyle(AppTheme.destructive)
                                Spacer()
                                if isDeletingAccount {
                                    ProgressView()
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .disabled(isDeletingAccount)
                    }
                    .listRowBackground(AppTheme.cardBg)
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(AppTheme.orange)
                }
            }
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let item = newItem else { return }
            Task {
                do {
                    if let result = try await item.loadTransferable(type: PickedImage.self) {
                        await MainActor.run {
                            profileImage = result.uiImage
                            // Persist to UserDefaults
                            if let jpegData = result.uiImage.jpegData(compressionQuality: 0.8) {
                                UserDefaults.standard.set(jpegData, forKey: profileImageKey)
                            }
                        }
                    }
                } catch {
                    print("Photo load error: \(error)")
                    await MainActor.run {
                        showPhotoError = true
                    }
                }
                await MainActor.run {
                    selectedPhotoItem = nil
                }
            }
        }
        .onAppear {
            // Load persisted profile image
            if profileImage == nil,
               let data = UserDefaults.standard.data(forKey: profileImageKey),
               let image = UIImage(data: data) {
                profileImage = image
            }
            // Re-fetch profile if missing
            if userStore.currentUser == nil {
                Task {
                    let session = try? await SupabaseManager.shared.client.auth.session
                    if let userId = session?.user.id {
                        await userStore.fetchCurrentUser(userId: userId)
                    }
                }
            }
        }
        .alert("Invalid Photo", isPresented: $showPhotoError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Dimension is not correct or format is not supported. Please select a different image.")
        }
        .alert("Sign Out", isPresented: $showSignOutAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Sign Out", role: .destructive) {
                userStore.signOut()
                dismiss()
            }
        } message: {
            Text("Are you sure you want to sign out?")
        }
        .alert("Delete Account", isPresented: $showDeleteAccountAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Delete Permanently", role: .destructive) {
                Task {
                    isDeletingAccount = true
                    let ok = await userStore.deleteAccount()
                    isDeletingAccount = false
                    if ok {
                        dismiss()
                    } else {
                        deleteAccountError = userStore.errorMessage ?? "Could not delete your account. Please try again."
                    }
                }
            }
        } message: {
            Text("This will permanently delete your account and all associated data. This action cannot be undone.")
        }
        .alert("Delete Account Failed", isPresented: .init(
            get: { deleteAccountError != nil },
            set: { if !$0 { deleteAccountError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deleteAccountError ?? "")
        }
        .alert("Notifications", isPresented: $showNotificationsAlert) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Manage Focus4Good notification preferences in iOS Settings.") }
        .alert("Timezone", isPresented: $showTimezoneAlert) {
            Button("OK", role: .cancel) {}
        } message: { Text("Current timezone: \(TimeZone.current.identifier)") }
        .sheet(isPresented: $showEditProfile) {
            EditProfileView()
        }
        .onChange(of: userStore.isAuthenticated) { _, isAuth in
            if !isAuth {
                dismiss()
            }
        }
    }

    private func navigationRowLabel(icon: String, label: String, color: Color) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color)
                    .frame(width: 32, height: 32)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }
            Text(label)
                .font(.body)
                .foregroundStyle(AppTheme.warmTextPrimary)
        }
        .padding(.vertical, 2)
    }

    private func settingsRow(icon: String, label: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(color)
                        .frame(width: 32, height: 32)
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }

                Text(label).font(.body).foregroundStyle(AppTheme.warmTextPrimary)
                Spacer()
                
                if label == "Email 2FA" {
                    Text(userStore.hasMfaEnabled ? "Enabled" : "Disabled")
                        .font(.subheadline)
                        .foregroundStyle(userStore.hasMfaEnabled ? AppTheme.sage : AppTheme.warmTextSecondary)
                }
                
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.warmTextSecondary.opacity(0.6))
            }
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
    }

    private func impactStat(icon: String, value: String, label: String, color: Color) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(color.opacity(0.14))
                    .frame(width: 44, height: 44)
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.warmTextPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.warmTextSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
        .background(AppTheme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(AppTheme.orange.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: AppTheme.orange.opacity(0.08), radius: 8, x: 0, y: 4)
    }
}

struct EditProfileView: View {
    @Environment(UserStore.self) private var userStore
    @Environment(\.dismiss) private var dismiss
    @State private var fullName = ""
    @State private var email = ""
    @State private var isSaving = false
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "person").foregroundStyle(AppTheme.orange).frame(width: 20)
                        TextField("Full Name", text: $fullName).font(.subheadline)
                    }
                    HStack(spacing: 12) {
                        Image(systemName: "envelope").foregroundStyle(AppTheme.orange).frame(width: 20)
                        Text(email.isEmpty ? "No email" : email)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } header: { Text("Personal Info").textCase(nil) }
                if let saveError {
                    Section {
                        Text(saveError)
                            .font(.caption)
                            .foregroundStyle(AppTheme.destructive)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }.foregroundStyle(AppTheme.warmTextSecondary)
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        let trimmed = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else {
                            saveError = "Please enter your name."
                            return
                        }
                        isSaving = true
                        saveError = nil
                        Task {
                            await userStore.updateProfile(
                                fullName: trimmed,
                                profileImageUrl: userStore.currentUser?.profileImageUrl
                            )
                            isSaving = false
                            if let err = userStore.errorMessage {
                                saveError = err
                            } else {
                                dismiss()
                            }
                        }
                    }
                    .font(.headline).foregroundStyle(AppTheme.orange)
                    .disabled(isSaving)
                }
            }
            .onAppear {
                fullName = userStore.currentUser?.fullName ?? ""
                email = userStore.currentUser?.email ?? ""
            }
        }
    }
}

// MARK: - Transferable Image Helper

private struct PickedImage: Transferable {
    let uiImage: UIImage

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { data in
            guard let image = UIImage(data: data) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return PickedImage(uiImage: image)
        }
    }
}

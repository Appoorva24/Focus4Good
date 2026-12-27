import Combine
import SwiftUI

enum ForgotPasswordStep {
    case email
    case otp
    case newPassword
    case success
}

struct ForgotPasswordView: View {
    @Environment(UserStore.self) private var userStore
    @Environment(\.dismiss) private var dismiss

    @State private var step: ForgotPasswordStep = .email
    @State private var email = ""
    @State private var code = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var showNewPassword = false
    @State private var showConfirmPassword = false

    @State private var isLoading = false
    @State private var isResending = false
    @State private var resendCooldown = 0
    @State private var errorMessage: String?
    @State private var infoMessage: String?
    @State private var animateSuccess = false

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.pageGradient
                    .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 24) {
                        if step != .success {
                            if let errorMessage {
                                AuthErrorBanner(message: errorMessage)
                            } else if let infoMessage {
                                HStack(spacing: 6) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.caption)
                                    Text(infoMessage)
                                        .font(.caption.weight(.medium))
                                }
                                .foregroundStyle(AppTheme.sage)
                                .multilineTextAlignment(.center)
                            }
                        }

                        switch step {
                        case .email:
                            emailSection
                        case .otp:
                            otpSection
                        case .newPassword:
                            newPasswordSection
                        case .success:
                            successSection
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 28)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle(step == .success ? "" : "Reset Password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if step != .success {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cancel") {
                            dismiss()
                        }
                        .foregroundStyle(AppTheme.warmTextSecondary)
                    }
                }
            }
            .onReceive(timer) { _ in
                if resendCooldown > 0 {
                    resendCooldown -= 1
                }
            }
        }
        .tint(AppTheme.orange)
    }

    // MARK: - Step 1: Email

    private var emailSection: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle()
                    .fill(AppTheme.orange.opacity(0.14))
                    .frame(width: 78, height: 78)
                Image(systemName: "key.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(AppTheme.orange)
            }

            VStack(spacing: 8) {
                Text("Forgot your password?")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.warmTextPrimary)

                Text("Enter your registered email and we'll send you a 6-digit reset code.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.warmTextSecondary)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 0) {
                AuthTextField(
                    icon: "envelope",
                    placeholder: "Email",
                    text: $email,
                    keyboardType: .emailAddress,
                    autocapitalization: .never,
                    textContentType: .emailAddress
                )
            }
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white)
            )
            .shadow(color: AppTheme.orange.opacity(0.08), radius: 10, y: 4)

            AuthPrimaryButton(
                title: "Send Reset Code",
                isLoading: isLoading,
                isEnabled: !trimmedEmail.isEmpty && !isLoading
            ) {
                Task { await sendResetCode() }
            }
        }
    }

    // MARK: - Step 2: 6-Digit OTP Verification

    private var otpSection: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle()
                    .fill(AppTheme.orange.opacity(0.14))
                    .frame(width: 78, height: 78)
                Image(systemName: "envelope.badge.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(AppTheme.orange)
            }

            VStack(spacing: 8) {
                Text("Enter verification code")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.warmTextPrimary)

                Text("We sent a 6-digit reset code to")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.warmTextSecondary)

                Text(trimmedEmail)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.warmTextPrimary)
            }

            OTPCodeInputView(code: $code)

            AuthPrimaryButton(
                title: "Verify Code",
                isLoading: isLoading,
                isEnabled: code.count == 6 && !isLoading
            ) {
                Task { await verifyCode() }
            }

            VStack(spacing: 12) {
                Button {
                    Task { await resendCode() }
                } label: {
                    if isResending {
                        ProgressView().tint(AppTheme.orange)
                    } else if resendCooldown > 0 {
                        Text("Resend Code in \(resendCooldown)s")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.warmTextSecondary)
                    } else {
                        Text("Resend Code")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.orange)
                    }
                }
                .disabled(resendCooldown > 0 || isResending || isLoading)

                Button("Change Email") {
                    errorMessage = nil
                    infoMessage = nil
                    code = ""
                    step = .email
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppTheme.warmTextSecondary)
                .underline()
            }
        }
    }

    // MARK: - Step 3: Set New Password

    private var newPasswordSection: some View {
        VStack(spacing: 22) {
            VStack(spacing: 8) {
                Text("Create new password")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.warmTextPrimary)

                Text("Choose a strong password with at least 8 characters.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.warmTextSecondary)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 0) {
                AuthPasswordField(
                    placeholder: "New Password",
                    text: $newPassword,
                    showPassword: $showNewPassword,
                    textContentType: .newPassword
                )
                Divider().padding(.leading, 50)

                AuthPasswordField(
                    placeholder: "Confirm New Password",
                    text: $confirmPassword,
                    showPassword: $showConfirmPassword,
                    textContentType: .newPassword
                )
            }
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white)
            )
            .shadow(color: AppTheme.orange.opacity(0.08), radius: 10, y: 4)

            AuthPrimaryButton(
                title: "Update Password",
                isLoading: isLoading,
                isEnabled: !isLoading
            ) {
                Task { await updatePassword() }
            }
        }
    }

    // MARK: - Step 4: Success

    private var successSection: some View {
        VStack(spacing: 28) {
            Spacer(minLength: 48)

            ZStack {
                Circle()
                    .fill(AppTheme.orange.opacity(0.14))
                    .frame(width: 116, height: 116)
                    .scaleEffect(animateSuccess ? 1 : 0.7)

                Circle()
                    .fill(AppTheme.buttonGradient)
                    .frame(width: 84, height: 84)
                    .shadow(color: AppTheme.orange.opacity(0.3), radius: 12, y: 6)
                    .scaleEffect(animateSuccess ? 1 : 0.5)

                Image(systemName: "checkmark")
                    .font(.system(size: 38, weight: .bold))
                    .foregroundStyle(.white)
                    .opacity(animateSuccess ? 1 : 0)
            }

            VStack(spacing: 8) {
                Text("Password updated!")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.warmTextPrimary)

                Text("You can now sign in with your new password.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.warmTextSecondary)
                    .multilineTextAlignment(.center)
            }

            AuthPrimaryButton(
                title: "Back to Sign In",
                isLoading: false,
                isEnabled: true
            ) {
                dismiss()
            }
            .padding(.top, 12)
        }
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.72)) {
                animateSuccess = true
            }
        }
    }

    // MARK: - Actions

    private func sendResetCode() async {
        errorMessage = nil
        infoMessage = nil

        guard AuthValidation.isValidEmail(trimmedEmail) else {
            errorMessage = "Please enter a valid email address."
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            try await userStore.sendPasswordResetEmail(email: trimmedEmail.lowercased())
            code = ""
            resendCooldown = 60
            infoMessage = "Reset code sent to your email."
            step = .otp
        } catch {
            errorMessage = userStore.mapFriendlyError(error)
        }
    }

    private func resendCode() async {
        errorMessage = nil
        infoMessage = nil
        isResending = true
        defer { isResending = false }

        do {
            try await userStore.sendPasswordResetEmail(email: trimmedEmail.lowercased())
            code = ""
            resendCooldown = 60
            infoMessage = "A new 6-digit code has been sent."
        } catch {
            errorMessage = userStore.mapFriendlyError(error)
        }
    }

    private func verifyCode() async {
        errorMessage = nil
        infoMessage = nil

        guard code.count == 6 else {
            errorMessage = "Please enter the complete 6-digit code."
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            try await userStore.verifyPasswordResetOTP(email: trimmedEmail.lowercased(), code: code)
            infoMessage = nil
            step = .newPassword
        } catch {
            errorMessage = userStore.mapFriendlyError(error, isOTPContext: true)
        }
    }

    private func updatePassword() async {
        errorMessage = nil
        infoMessage = nil

        guard newPassword.count >= 8 else {
            errorMessage = "Password must be at least 8 characters long."
            return
        }
        guard newPassword == confirmPassword else {
            errorMessage = "Passwords do not match."
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            try await userStore.updateUserPassword(newPassword: newPassword)
            // Sign out the temporary recovery session so the user returns cleanly to Sign In.
            userStore.signOut()
            step = .success
        } catch {
            errorMessage = userStore.mapFriendlyError(error)
        }
    }
}

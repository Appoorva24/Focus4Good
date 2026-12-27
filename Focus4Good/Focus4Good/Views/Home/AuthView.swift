import AuthenticationServices
import Combine
import SwiftUI
import UIKit

// MARK: - Auth Design Tokens

private enum AuthTokens {
    static let horizontalMargin: CGFloat = 24
    static let buttonHeight: CGFloat = 56
    static let fieldRowHeight: CGFloat = 56

    static let titleColor = Color(hex: "2F2925")
    static let subtitleColor = Color(hex: "5C524C")
    static let accent = AppTheme.orange
    static let disabledBg = Color(hex: "F3C7A6")
    static let disabledText = Color(hex: "8A5A3C")

    static let cardShadowColor = AppTheme.orange.opacity(0.08)
}

// MARK: - Auth Navigation Routes

private enum AuthRoute: Hashable {
    case signUp
    case signIn
    case verifyEmail(email: String)
    case verificationSuccess
}

// MARK: - AuthView (Root Auth Container)

struct AuthView: View {
    @Environment(UserStore.self) private var userStore
    @StateObject private var auth = AuthManager()
    @State private var path: [AuthRoute] = []
    @State private var showForgotPassword = false

    /// Called by Focus4GoodApp when authentication succeeds
    let onSuccess: () -> Void

    var body: some View {
        NavigationStack(path: $path) {
            WelcomeScreenView(
                auth: auth,
                onGetStarted: {
                    clearErrors()
                    path.append(.signUp)
                },
                onSignIn: {
                    clearErrors()
                    path.append(.signIn)
                }
            )
            .navigationDestination(for: AuthRoute.self) { route in
                switch route {
                case .signUp:
                    SignUpScreenView(
                        auth: auth,
                        onSignUpSuccess: { email in
                            path.append(.verifyEmail(email: email))
                        },
                        onSwitchToSignIn: {
                            clearErrors()
                            path = [.signIn]
                        }
                    )

                case .signIn:
                    SignInScreenView(
                        auth: auth,
                        onForgotPassword: {
                            clearErrors()
                            showForgotPassword = true
                        },
                        onNeedsVerification: { email in
                            path.append(.verifyEmail(email: email))
                        },
                        onSwitchToSignUp: {
                            clearErrors()
                            path = [.signUp]
                        }
                    )

                case .verifyEmail(let email):
                    EmailVerificationScreenView(
                        email: email,
                        onVerified: {
                            path.append(.verificationSuccess)
                        },
                        onChangeEmail: {
                            userStore.cancelPendingVerification()
                            if path.contains(.signUp) {
                                path.removeLast()
                            } else {
                                path = [.signUp]
                            }
                        }
                    )

                case .verificationSuccess:
                    VerificationSuccessScreenView {
                        userStore.completeEmailVerification()
                        onSuccess()
                    }
                }
            }
        }
        .tint(AuthTokens.accent)
        .sheet(isPresented: $showForgotPassword) {
            ForgotPasswordView()
        }
        .onAppear {
            if userStore.isAwaitingEmailVerification, !userStore.pendingVerificationEmail.isEmpty {
                path = [.verifyEmail(email: userStore.pendingVerificationEmail)]
            }
        }
        .onChange(of: userStore.isAuthenticated) { _, isAuth in
            if isAuth && !userStore.isAwaitingEmailVerification {
                onSuccess()
            }
        }
    }

    private func clearErrors() {
        userStore.errorMessage = nil
        auth.errorMessage = nil
    }
}

// MARK: - Screen 1: Welcome

private struct WelcomeScreenView: View {
    @ObservedObject var auth: AuthManager
    @Environment(UserStore.self) private var userStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onGetStarted: () -> Void
    let onSignIn: () -> Void

    @State private var appeared = false

    var body: some View {
        ZStack {
            AppTheme.pageGradient
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        Spacer(minLength: 32)

                        VStack(spacing: 0) {
                            Image("AppLogo")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 180, height: 180)
                                .padding(.bottom, 16)

                            Text("Focus4Good")
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .foregroundStyle(AuthTokens.accent)
                                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                                .padding(.bottom, 8)

                            Text("A calmer mind. A more focused you.")
                                .font(.system(size: 16))
                                .foregroundStyle(AuthTokens.subtitleColor)
                                .multilineTextAlignment(.center)
                                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                                .padding(.bottom, 32)

                            // Plain 3-column feature strip (non-interactive)
                            HStack(spacing: 0) {
                                featureColumn(symbol: "scope", label: "Focus")
                                featureDivider
                                featureColumn(symbol: "checklist", label: "Plan")
                                featureDivider
                                featureColumn(symbol: "wind", label: "Calm")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .frame(maxWidth: .infinity)
                        .opacity(appeared || reduceMotion ? 1 : 0)

                        Spacer(minLength: 32)
                    }
                    .padding(.horizontal, AuthTokens.horizontalMargin)
                    .containerRelativeFrame(.vertical, alignment: .center)
                }

                VStack(spacing: 12) {
                    if let error = auth.errorMessage ?? userStore.errorMessage {
                        AuthErrorBanner(message: error)
                    }

                    AuthPrimaryButton(
                        title: "Get Started",
                        isLoading: false,
                        isEnabled: !auth.isLoading,
                        fontSize: 19,
                        action: onGetStarted
                    )

                    SignInWithAppleButton(.continue, onRequest: auth.prepare) { result in
                        Task { await auth.handleApple(result) }
                    }
                    .signInWithAppleButtonStyle(.black)
                    .frame(height: AuthTokens.buttonHeight)
                    .clipShape(Capsule())
                    .disabled(auth.isLoading)
                }
                .padding(.horizontal, AuthTokens.horizontalMargin)
                .padding(.bottom, 16)

                AuthFooterLink(
                    prompt: "Already have an account?",
                    actionTitle: "Sign In",
                    isEnabled: !auth.isLoading,
                    action: onSignIn
                )
                .padding(.bottom, 16)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.easeOut(duration: 0.35)) {
                    appeared = true
                }
            }
        }
    }

    private var featureDivider: some View {
        Rectangle()
            .fill(AuthTokens.subtitleColor.opacity(0.18))
            .frame(width: 1, height: 28)
    }

    private func featureColumn(symbol: String, label: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(AuthTokens.accent)
            Text(label)
                .font(.footnote.weight(.medium))
                .foregroundStyle(AuthTokens.subtitleColor)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Screen 2: Sign Up

private struct SignUpScreenView: View {
    @ObservedObject var auth: AuthManager
    @Environment(UserStore.self) private var userStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onSignUpSuccess: (String) -> Void
    let onSwitchToSignIn: () -> Void

    @State private var fullName = ""
    @State private var email = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var localError: String?
    @State private var appeared = false

    private var trimmedName: String {
        fullName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var passwordStrength: (label: String, color: Color, level: Int) {
        if password.isEmpty { return ("", .clear, 0) }
        let hasLetters = password.rangeOfCharacter(from: .letters) != nil
        let hasNumbers = password.rangeOfCharacter(from: .decimalDigits) != nil
        if password.count < 8 {
            return ("Weak — at least 8 characters", AppTheme.destructive, 1)
        } else if hasLetters && hasNumbers && password.count >= 10 {
            return ("Strong password", AppTheme.sage, 3)
        } else if hasLetters && hasNumbers {
            return ("Good password", AppTheme.amber, 2)
        } else {
            return ("Add numbers for a stronger password", AppTheme.amber, 2)
        }
    }

    private var isFormReady: Bool {
        !trimmedName.isEmpty &&
        AuthValidation.isValidEmail(trimmedEmail) &&
        password.count >= 8
    }

    var body: some View {
        ZStack {
            AppTheme.pageGradient
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 24) {
                        AuthHeader(
                            title: "Create Account",
                            subtitle: "Start building calmer, more focused habits."
                        )

                        VStack(spacing: 0) {
                            AuthFieldCard {
                                AuthTextField(
                                    icon: "person",
                                    placeholder: "Full Name",
                                    text: $fullName,
                                    textContentType: .name
                                )
                                Divider().padding(.horizontal, 16)

                                AuthTextField(
                                    icon: "envelope",
                                    placeholder: "Email",
                                    text: $email,
                                    keyboardType: .emailAddress,
                                    autocapitalization: .never,
                                    textContentType: .emailAddress
                                )
                                Divider().padding(.horizontal, 16)

                                AuthPasswordField(
                                    placeholder: "Password",
                                    text: $password,
                                    showPassword: $showPassword,
                                    textContentType: .newPassword
                                )
                            }

                            // Fixed-height strength slot (8pt below card) so layout never jumps
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    ForEach(1...3, id: \.self) { step in
                                        Capsule()
                                            .fill(step <= passwordStrength.level ? passwordStrength.color : Color(.systemGray5))
                                            .frame(height: 4)
                                    }
                                }
                                .opacity(password.isEmpty ? 0 : 1)

                                Text(password.isEmpty ? " " : passwordStrength.label)
                                    .font(.caption)
                                    .foregroundStyle(password.isEmpty ? .clear : passwordStrength.color)
                                    .lineLimit(1)
                            }
                            .frame(height: 28, alignment: .top)
                            .padding(.top, 8)
                            .padding(.horizontal, 4)

                            if let error = localError ?? auth.errorMessage ?? userStore.errorMessage {
                                AuthErrorBanner(message: error)
                                    .padding(.top, 8)
                            }
                        }

                        VStack(spacing: 16) {
                            AuthPrimaryButton(
                                title: "Create Account",
                                isLoading: userStore.isLoading,
                                isEnabled: isFormReady && !userStore.isLoading && !auth.isLoading,
                                action: submit
                            )

                            AuthOrDivider()

                            SignInWithAppleButton(.continue, onRequest: auth.prepare) { result in
                                Task { await auth.handleApple(result) }
                            }
                            .signInWithAppleButtonStyle(.black)
                            .frame(height: AuthTokens.buttonHeight)
                            .clipShape(Capsule())
                            .disabled(auth.isLoading || userStore.isLoading)
                        }
                    }
                    .padding(.horizontal, AuthTokens.horizontalMargin)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                    .opacity(appeared || reduceMotion ? 1 : 0)
                }
                .scrollDismissesKeyboard(.interactively)

                AuthFooterLink(
                    prompt: "Already have an account?",
                    actionTitle: "Sign In",
                    isEnabled: !userStore.isLoading && !auth.isLoading,
                    action: onSwitchToSignIn
                )
                .padding(.bottom, 16)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.easeOut(duration: 0.3)) {
                    appeared = true
                }
            }
        }
    }

    private func submit() {
        localError = nil
        auth.errorMessage = nil
        userStore.errorMessage = nil

        guard !trimmedName.isEmpty else {
            localError = "Please enter your full name."
            return
        }
        guard AuthValidation.isValidEmail(trimmedEmail) else {
            localError = "Please enter a valid email address."
            return
        }
        guard password.count >= 8 else {
            localError = "Password must be at least 8 characters long."
            return
        }

        Task {
            let success = await userStore.signUp(
                fullName: trimmedName,
                email: trimmedEmail,
                password: password
            )
            if success {
                onSignUpSuccess(trimmedEmail.lowercased())
            }
        }
    }
}

// MARK: - Screen 3: Sign In

private struct SignInScreenView: View {
    @ObservedObject var auth: AuthManager
    @Environment(UserStore.self) private var userStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onForgotPassword: () -> Void
    let onNeedsVerification: (String) -> Void
    let onSwitchToSignUp: () -> Void

    @State private var email = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var localError: String?
    @State private var appeared = false

    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isFormReady: Bool {
        !trimmedEmail.isEmpty && !password.isEmpty
    }

    var body: some View {
        ZStack {
            AppTheme.pageGradient
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 24) {
                        AuthHeader(
                            title: "Welcome back",
                            subtitle: "Sign in to continue your focus journey."
                        )

                        VStack(spacing: 0) {
                            AuthFieldCard {
                                AuthTextField(
                                    icon: "envelope",
                                    placeholder: "Email",
                                    text: $email,
                                    keyboardType: .emailAddress,
                                    autocapitalization: .never,
                                    textContentType: .emailAddress
                                )
                                Divider().padding(.horizontal, 16)

                                AuthPasswordField(
                                    placeholder: "Password",
                                    text: $password,
                                    showPassword: $showPassword,
                                    textContentType: .password
                                )
                            }

                            HStack {
                                Spacer()
                                Button("Forgot Password?") {
                                    onForgotPassword()
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AuthTokens.accent)
                            }
                            .padding(.top, 12)

                            if let error = localError ?? auth.errorMessage ?? userStore.errorMessage {
                                AuthErrorBanner(message: error)
                                    .padding(.top, 12)
                            }
                        }

                        VStack(spacing: 16) {
                            AuthPrimaryButton(
                                title: "Sign In",
                                isLoading: userStore.isLoading,
                                isEnabled: isFormReady && !userStore.isLoading && !auth.isLoading,
                                action: submit
                            )

                            AuthOrDivider()

                            SignInWithAppleButton(.continue, onRequest: auth.prepare) { result in
                                Task { await auth.handleApple(result) }
                            }
                            .signInWithAppleButtonStyle(.black)
                            .frame(height: AuthTokens.buttonHeight)
                            .clipShape(Capsule())
                            .disabled(auth.isLoading || userStore.isLoading)
                        }
                    }
                    .padding(.horizontal, AuthTokens.horizontalMargin)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                    .opacity(appeared || reduceMotion ? 1 : 0)
                }
                .scrollDismissesKeyboard(.interactively)

                AuthFooterLink(
                    prompt: "Don't have an account?",
                    actionTitle: "Sign Up",
                    isEnabled: !userStore.isLoading && !auth.isLoading,
                    action: onSwitchToSignUp
                )
                .padding(.bottom, 16)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.easeOut(duration: 0.3)) {
                    appeared = true
                }
            }
        }
    }

    private func submit() {
        localError = nil
        auth.errorMessage = nil
        userStore.errorMessage = nil

        guard !trimmedEmail.isEmpty else {
            localError = "Please enter your email address."
            return
        }
        guard AuthValidation.isValidEmail(trimmedEmail) else {
            localError = "Please enter a valid email address."
            return
        }
        guard !password.isEmpty else {
            localError = "Please enter your password."
            return
        }

        Task {
            let signedIn = await userStore.signIn(email: trimmedEmail, password: password)
            if !signedIn && userStore.isAwaitingEmailVerification {
                onNeedsVerification(trimmedEmail.lowercased())
            }
        }
    }
}

// MARK: - Screen 4: Email Verification

private struct EmailVerificationScreenView: View {
    @Environment(UserStore.self) private var userStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let email: String
    let onVerified: () -> Void
    let onChangeEmail: () -> Void

    @State private var otpCode = ""
    @State private var localError: String?
    @State private var infoMessage: String?
    @State private var isResending = false
    @State private var isSubmitting = false
    @State private var lastAutoSubmittedCode: String?
    @State private var resendCooldown = 60
    @State private var appeared = false

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            AppTheme.pageGradient
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 24) {
                        ZStack {
                            Circle()
                                .fill(AuthTokens.accent.opacity(0.14))
                                .frame(width: 96, height: 96)
                            Image(systemName: "envelope.fill")
                                .font(.system(size: 38))
                                .foregroundStyle(AuthTokens.accent)
                        }

                        VStack(spacing: 8) {
                            Text("Verify your email address")
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .foregroundStyle(AuthTokens.titleColor)
                                .multilineTextAlignment(.center)

                            Text("We sent a 6-digit verification code to")
                                .font(.system(size: 16))
                                .foregroundStyle(AuthTokens.subtitleColor)
                                .multilineTextAlignment(.center)

                            Text(email)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(AuthTokens.titleColor)
                                .multilineTextAlignment(.center)
                        }

                        OTPCodeInputView(code: $otpCode)

                        if let error = localError ?? userStore.errorMessage {
                            AuthErrorBanner(message: error)
                        } else if let info = infoMessage {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption)
                                Text(info)
                                    .font(.caption.weight(.medium))
                            }
                            .foregroundStyle(AppTheme.sage)
                            .multilineTextAlignment(.center)
                        }

                        VStack(spacing: 16) {
                            AuthPrimaryButton(
                                title: "Verify Email",
                                isLoading: userStore.isLoading || isSubmitting,
                                isEnabled: otpCode.count == 6 && !userStore.isLoading && !isSubmitting,
                                action: verifyCode
                            )

                            Button {
                                resendCode()
                            } label: {
                                if isResending {
                                    ProgressView()
                                        .tint(AuthTokens.accent)
                                } else if resendCooldown > 0 {
                                    Text("Resend Code in \(resendCooldown)s")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(AuthTokens.subtitleColor)
                                } else {
                                    Text("Resend Code")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AuthTokens.accent)
                                }
                            }
                            .disabled(resendCooldown > 0 || isResending || userStore.isLoading || isSubmitting)
                        }
                    }
                    .padding(.horizontal, AuthTokens.horizontalMargin)
                    .padding(.vertical, 24)
                    .containerRelativeFrame(.vertical, alignment: .center)
                    .opacity(appeared || reduceMotion ? 1 : 0)
                }
                .scrollDismissesKeyboard(.interactively)

                Button {
                    onChangeEmail()
                } label: {
                    Text("Change Email")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AuthTokens.accent)
                }
                .disabled(userStore.isLoading || isSubmitting)
                .padding(.bottom, 16)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .onChange(of: otpCode) { _, newValue in
            if newValue.count < 6 {
                lastAutoSubmittedCode = nil
            } else if newValue.count == 6 && lastAutoSubmittedCode != newValue && !isSubmitting && !userStore.isLoading {
                lastAutoSubmittedCode = newValue
                verifyCode()
            }
        }
        .onReceive(timer) { _ in
            if resendCooldown > 0 {
                resendCooldown -= 1
            }
        }
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.easeOut(duration: 0.3)) {
                    appeared = true
                }
            }
        }
    }

    private func verifyCode() {
        guard !isSubmitting, !userStore.isLoading else { return }

        localError = nil
        infoMessage = nil
        userStore.errorMessage = nil

        guard otpCode.count == 6 else {
            localError = "Please enter the complete 6-digit code."
            return
        }

        isSubmitting = true
        let codeToVerify = otpCode
        lastAutoSubmittedCode = codeToVerify

        Task {
            let verified = await userStore.verifySignUpOTP(email: email, code: codeToVerify)
            isSubmitting = false
            if verified {
                onVerified()
            }
        }
    }

    private func resendCode() {
        localError = nil
        infoMessage = nil
        userStore.errorMessage = nil
        isResending = true

        Task {
            let sent = await userStore.resendSignUpOTP(email: email)
            isResending = false
            if sent {
                otpCode = ""
                lastAutoSubmittedCode = nil
                resendCooldown = 60
                infoMessage = "A new 6-digit code has been sent to your email."
            } else {
                localError = userStore.errorMessage ?? "Could not resend the code. Please try again."
            }
        }
    }
}

// MARK: - Screen 5: Verification Success

private struct VerificationSuccessScreenView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onContinue: () -> Void

    @State private var animateCheck = false

    var body: some View {
        ZStack {
            AppTheme.pageGradient
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        ZStack {
                            Circle()
                                .fill(AuthTokens.accent.opacity(0.14))
                                .frame(width: 120, height: 120)
                                .scaleEffect(animateCheck || reduceMotion ? 1.0 : 0.88)

                            Circle()
                                .fill(AuthTokens.accent)
                                .frame(width: 88, height: 88)
                                .shadow(color: AuthTokens.accent.opacity(0.26), radius: 12, y: 6)

                            Image(systemName: "checkmark")
                                .font(.system(size: 40, weight: .bold))
                                .foregroundStyle(.white)
                                .scaleEffect(animateCheck || reduceMotion ? 1.0 : 0.6)
                                .opacity(animateCheck || reduceMotion ? 1 : 0)
                        }
                        .padding(.bottom, 24)

                        Text("Email verified!")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .foregroundStyle(AuthTokens.titleColor)
                            .multilineTextAlignment(.center)
                            .padding(.bottom, 8)

                        Text("Your Focus4Good account is ready to go.")
                            .font(.system(size: 16))
                            .foregroundStyle(AuthTokens.subtitleColor)
                            .multilineTextAlignment(.center)
                            .padding(.bottom, 32)

                        VStack(alignment: .leading, spacing: 0) {
                            Text("Next steps")
                                .font(.headline)
                                .foregroundStyle(AuthTokens.titleColor)
                                .padding(.bottom, 8)

                            nextStepRow(icon: "checklist", text: "Add a task")
                            Divider().padding(.horizontal, 0)
                            nextStepRow(icon: "timer", text: "Start a focus session")
                            Divider().padding(.horizontal, 0)
                            nextStepRow(icon: "wind", text: "Visit Calm Centre")
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(Color.white)
                        )
                        .shadow(color: AuthTokens.cardShadowColor, radius: 12, y: 4)
                    }
                    .padding(.horizontal, AuthTokens.horizontalMargin)
                    .padding(.vertical, 24)
                    .containerRelativeFrame(.vertical, alignment: .center)
                }

                AuthPrimaryButton(
                    title: "Continue to Focus4Good",
                    isLoading: false,
                    isEnabled: true,
                    action: onContinue
                )
                .padding(.horizontal, AuthTokens.horizontalMargin)
                .padding(.bottom, 16)
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            if reduceMotion {
                animateCheck = true
            } else {
                withAnimation(.easeOut(duration: 0.4)) {
                    animateCheck = true
                }
            }
        }
    }

    private func nextStepRow(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AuthTokens.accent)
                .frame(width: 28)

            Text(text)
                .font(.body)
                .foregroundStyle(AuthTokens.titleColor)

            Spacer()
        }
        .frame(height: 52)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Shared Auth Components

enum AuthValidation {
    static func isValidEmail(_ email: String) -> Bool {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = "[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,64}"
        return NSPredicate(format: "SELF MATCHES %@", pattern).evaluate(with: trimmed)
    }
}

private struct AuthHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 16) {
            Image("AppLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 96, height: 96)

            VStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(AuthTokens.titleColor)
                    .multilineTextAlignment(.center)

                Text(subtitle)
                    .font(.system(size: 16))
                    .foregroundStyle(AuthTokens.subtitleColor)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct AuthFieldCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white)
        )
        .shadow(color: AuthTokens.cardShadowColor, radius: 12, y: 4)
    }
}

private struct AuthFooterLink: View {
    let prompt: String
    let actionTitle: String
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(prompt)
                    .foregroundStyle(AuthTokens.subtitleColor)
                Text(actionTitle)
                    .fontWeight(.semibold)
                    .foregroundStyle(AuthTokens.accent)
            }
            .font(.subheadline)
        }
        .disabled(!isEnabled)
    }
}

private struct AuthOrDivider: View {
    var body: some View {
        HStack(spacing: 12) {
            Rectangle()
                .fill(AuthTokens.subtitleColor.opacity(0.22))
                .frame(height: 1)
            Text("or")
                .font(.subheadline)
                .foregroundStyle(AuthTokens.subtitleColor)
            Rectangle()
                .fill(AuthTokens.subtitleColor.opacity(0.22))
                .frame(height: 1)
        }
    }
}

struct AuthPrimaryButton: View {
    let title: String
    let isLoading: Bool
    let isEnabled: Bool
    var fontSize: CGFloat = 17
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if isLoading {
                    ProgressView()
                        .tint(.white)
                } else {
                    Text(title)
                        .font(.system(size: fontSize, weight: .semibold))
                }
            }
            .foregroundStyle(isEnabled || isLoading ? Color.white : AuthTokens.disabledText)
            .frame(maxWidth: .infinity)
            .frame(height: AuthTokens.buttonHeight)
            .background(
                Capsule().fill(
                    isEnabled || isLoading
                        ? AuthTokens.accent
                        : AuthTokens.disabledBg
                )
            )
            .shadow(color: isEnabled ? AuthTokens.accent.opacity(0.24) : .clear, radius: 10, y: 4)
        }
        .disabled(!isEnabled || isLoading)
    }
}

struct AuthErrorBanner: View {
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.caption)
                .padding(.top, 2)
            Text(message)
                .font(.caption.weight(.medium))
                .multilineTextAlignment(.leading)
        }
        .foregroundStyle(AppTheme.destructive)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppTheme.destructive.opacity(0.08))
        )
    }
}

struct AuthTextField: View {
    let icon: String
    let placeholder: String
    @Binding var text: String
    var keyboardType: UIKeyboardType = .default
    var autocapitalization: TextInputAutocapitalization = .words
    var textContentType: UITextContentType? = nil

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(isFocused ? AuthTokens.accent : AuthTokens.subtitleColor)
                .font(.system(size: 16))
                .frame(width: 24)

            TextField(placeholder, text: $text)
                .font(.body)
                .foregroundStyle(AuthTokens.titleColor)
                .tint(AuthTokens.accent)
                .keyboardType(keyboardType)
                .textInputAutocapitalization(autocapitalization)
                .textContentType(textContentType)
                .autocorrectionDisabled()
                .focused($isFocused)
        }
        .frame(height: AuthTokens.fieldRowHeight)
        .padding(.horizontal, 16)
    }
}

struct AuthPasswordField: View {
    let placeholder: String
    @Binding var text: String
    @Binding var showPassword: Bool
    var textContentType: UITextContentType? = nil

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock")
                .foregroundStyle(isFocused ? AuthTokens.accent : AuthTokens.subtitleColor)
                .font(.system(size: 16))
                .frame(width: 24)

            Group {
                if showPassword {
                    TextField(placeholder, text: $text)
                } else {
                    SecureField(placeholder, text: $text)
                }
            }
            .font(.body)
            .foregroundStyle(AuthTokens.titleColor)
            .tint(AuthTokens.accent)
            .textInputAutocapitalization(.never)
            .textContentType(textContentType)
            .autocorrectionDisabled()
            .focused($isFocused)

            Button {
                showPassword.toggle()
            } label: {
                Image(systemName: showPassword ? "eye.slash" : "eye")
                    .foregroundStyle(showPassword ? AuthTokens.accent : AuthTokens.subtitleColor)
                    .font(.body)
            }
            .accessibilityLabel(showPassword ? "Hide password" : "Show password")
        }
        .frame(height: AuthTokens.fieldRowHeight)
        .padding(.horizontal, 16)
    }
}

/// 6-digit OTP input with individual boxes, auto-advance, backspace, and full-code paste/AutoFill support.
struct OTPCodeInputView: View {
    @Binding var code: String
    private let length = 6

    @FocusState private var isFocused: Bool

    var body: some View {
        ZStack {
            TextField("", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($isFocused)
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .onChange(of: code) { _, newValue in
                    let digitsOnly = newValue.filter { $0.isNumber }
                    if digitsOnly.count > length {
                        code = String(digitsOnly.prefix(length))
                    } else if digitsOnly != newValue {
                        code = digitsOnly
                    }
                }

            HStack(spacing: 10) {
                ForEach(0..<length, id: \.self) { index in
                    let char = digit(at: index)
                    let isCurrent = isFocused && (index == code.count || (index == length - 1 && code.count == length))

                    Text(char)
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(AuthTokens.titleColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 58)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.white)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(
                                    isCurrent
                                        ? AuthTokens.accent
                                        : (char.isEmpty ? AuthTokens.accent.opacity(0.18) : AuthTokens.accent.opacity(0.5)),
                                    lineWidth: isCurrent ? 2 : 1.25
                                )
                        )
                        .shadow(color: isCurrent ? AuthTokens.accent.opacity(0.14) : .clear, radius: 6, y: 2)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                isFocused = true
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                isFocused = true
            }
        }
    }

    private func digit(at index: Int) -> String {
        guard index < code.count else { return "" }
        let idx = code.index(code.startIndex, offsetBy: index)
        return String(code[idx])
    }
}

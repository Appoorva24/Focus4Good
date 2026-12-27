//
//  AuthManager.swift
//  Focus4Good
//
//  Created by Appoorva on 04/12/26.
//

import AuthenticationServices
import Combine
import CryptoKit
import Supabase

@MainActor
final class AuthManager: ObservableObject {
    @Published var errorMessage: String?
    @Published var isLoading = false
    private var currentNonce: String?

    func prepare(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = Self.randomNonce()
        currentNonce = nonce
        request.requestedScopes = [.fullName, .email]
        request.nonce = Self.sha256(nonce)
    }

    func handleApple(_ result: Result<ASAuthorization, Error>) async {
        errorMessage = nil
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code == .canceled { return }
            errorMessage = UserStore.shared.mapFriendlyError(error)
        case .success(let auth):
            guard let credential = auth.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8),
                  let nonce = currentNonce else {
                errorMessage = "Could not retrieve Apple Sign-In credentials. Please try again."
                return
            }
            isLoading = true
            defer {
                isLoading = false
                currentNonce = nil
            }
            do {
                let session = try await SupabaseManager.shared.client.auth.signInWithIdToken(
                    credentials: .init(provider: .apple, idToken: idToken, nonce: nonce)
                )
                let formatter = PersonNameComponentsFormatter()
                let fullName = credential.fullName.map { formatter.string(from: $0) }
                await UserStore.shared.completeExternalSignIn(
                    userId: session.user.id,
                    fullName: fullName
                )
            } catch {
                errorMessage = UserStore.shared.mapFriendlyError(error)
            }
        }
    }

    private static func randomNonce(length: Int = 32) -> String {
        let chars = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")
        return String((0..<length).map { _ in chars.randomElement()! })
    }

    private static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}

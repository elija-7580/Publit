// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Combine
import Foundation

/// The Sherlane account as the business API describes it (`UserResponse`).
struct SherlaneAccountProfile: Decodable, Equatable, Sendable {
    let id: String
    let email: String
    let fullName: String?
    let hasPassword: Bool
    let hasGoogle: Bool
    let hasApple: Bool
}

/// The rider's Sherlane account on this phone: sign-in (email and password, Google, Apple), sign-out, account deletion and
/// the password. The tokens are kept by `SherlaneTokens` in the keychain; this type publishes whether a session exists.
/// Every call goes through `SherlaneClient`, which refreshes the session once when the server refuses it.
@MainActor
final class SherlaneAuth: ObservableObject {
    static let shared = SherlaneAuth()

    @Published private(set) var isSignedIn: Bool
    @Published private(set) var email: String?
    @Published private(set) var profile: SherlaneAccountProfile?

    private let tokens: SherlaneTokens
    private let client: SherlaneClient
    private var sessionEndedObserver: NSObjectProtocol?

    init(tokens: SherlaneTokens = .shared, client: SherlaneClient = .shared) {
        self.tokens = tokens
        self.client = client
        isSignedIn = tokens.hasSession
        email = tokens.storedEmail
        // The session ends elsewhere too: a refresh the server refused clears the tokens, and this screen must follow.
        sessionEndedObserver = NotificationCenter.default.addObserver(
            forName: SherlaneTokens.sessionEndedNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reset() }
        }
    }

    /// The access token, or nil when signed out. Used by callers that must send it themselves.
    func accessTokenIfAny() async -> String? {
        await tokens.accessToken()
    }

    func login(email: String, password: String) async throws {
        let reply: LoginReply = try await client.post("auth/login", body: CredentialsBody(email: email, password: password), authorized: false)
        try await adopt(reply)
    }

    /// Creates the account, then signs in with the same address (the server answers a registration with no session).
    func register(email: String, password: String, fullName: String) async throws {
        // The server answers USER_REGISTERED with no session: the rider then signs in, as in the MAUI app.
        try await client.postVoid("auth/register", body: RegisterBody(email: email, password: password, fullName: fullName), authorized: false)
    }

    /// `idToken` is the Google ID token from `GoogleSignInFlow` (authorization code with PKCE, no Google SDK).
    func signInWithGoogle(idToken: String) async throws {
        let reply: LoginReply = try await client.post("auth/external/google", body: IdTokenBody(idToken: idToken), authorized: false)
        try await adopt(reply)
    }

    /// Sign in with Apple. `rawNonce` is the value whose SHA-256 went to Apple as the request nonce; the server checks the pair.
    func signInWithApple(identityToken: String, authorizationCode: String, rawNonce: String, fullName: PersonNameComponents?) async throws {
        let body = AppleBody(idToken: identityToken, authorizationCode: authorizationCode, rawNonce: rawNonce,
                             givenName: fullName?.givenName, familyName: fullName?.familyName)
        let reply: LoginReply = try await client.post("auth/external/apple", body: body, authorized: false)
        try await adopt(reply)
    }

    /// Revokes the refresh token on the server when it can be reached, then forgets the session on this phone either way.
    func logout() async {
        if let refresh = await tokens.refreshToken() {
            try? await client.postVoid("auth/logout", body: RefreshBody(refreshToken: refresh), authorized: false)
        }
        await tokens.clear()
        reset()
    }

    /// Deletes the account and what it owns on the server. Password accounts prove it with `password`; accounts that signed
    /// in with Google or Apple prove it with a fresh token from that sign-in.
    func deleteAccount(password: String?, googleIdToken: String? = nil, appleIdToken: String? = nil, appleRawNonce: String? = nil) async throws {
        let body = DeleteBody(password: password, googleIdToken: googleIdToken, appleIdToken: appleIdToken, appleRawNonce: appleRawNonce)
        try await client.postVoid("auth/delete-account", body: body)
        await tokens.clear()
        reset()
    }

    func changePassword(current: String, new: String) async throws {
        try await client.postVoid("auth/change-password", body: ChangePasswordBody(currentPassword: current, newPassword: new))
    }

    /// For an account with no password yet (it signed in with Google or Apple).
    func setPassword(new: String) async throws {
        try await client.postVoid("auth/set-password", body: SetPasswordBody(newPassword: new))
    }

    /// Reads the account (`GET profile`): the email, and which sign-in methods it has.
    func refreshProfile() async throws {
        let loaded: SherlaneAccountProfile = try await client.get("profile")
        profile = loaded
        email = loaded.email
        await tokens.saveEmail(loaded.email)
    }

    /// `PUT profile`: the full name (may be empty) and the email address, then the account is read again.
    func updateProfile(fullName: String, email: String) async throws {
        let name = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        try await client.putVoid("profile", body: ProfileUpdateBody(fullName: name.isEmpty ? nil : name,
                                                                    email: email.trimmingCharacters(in: .whitespacesAndNewlines)))
        try await refreshProfile()
    }

    // MARK: - Helpers

    private func adopt(_ reply: LoginReply) async throws {
        guard await tokens.save(access: reply.accessToken, refresh: reply.refreshToken) else {
            throw ApiProblem(status: 0, code: "SESSION_NOT_STORED", title: nil, detail: "The session could not be kept on this phone.")
        }
        await tokens.saveEmail(reply.user.email)
        profile = reply.user
        email = reply.user.email
        isSignedIn = true
        // Signed in: what the account lacks goes up, what this iPhone lacks comes down.
        Task { await SherlaneSync.shared.run() }
    }

    private func reset() {
        isSignedIn = false
        email = nil
        profile = nil
        // Everything stays on this iPhone; only the links to the account go.
        SherlaneSync.shared.signedOut()
    }
}

// MARK: - Wire bodies (camelCase, as the server's records read them)

private struct LoginReply: Decodable {
    let user: SherlaneAccountProfile
    let accessToken: String
    let refreshToken: String
}

private struct CredentialsBody: Encodable {
    let email: String
    let password: String
}

private struct RegisterBody: Encodable {
    let email: String
    let password: String
    let fullName: String
}

private struct IdTokenBody: Encodable {
    let idToken: String
}

private struct AppleBody: Encodable {
    let idToken: String
    let authorizationCode: String
    let rawNonce: String
    let givenName: String?
    let familyName: String?
}

private struct RefreshBody: Encodable {
    let refreshToken: String
}

private struct DeleteBody: Encodable {
    let password: String?
    let googleIdToken: String?
    let appleIdToken: String?
    let appleRawNonce: String?
}

private struct ChangePasswordBody: Encodable {
    let currentPassword: String
    let newPassword: String
}

private struct SetPasswordBody: Encodable {
    let newPassword: String
}

private struct ProfileUpdateBody: Encodable {
    let fullName: String?
    let email: String
}

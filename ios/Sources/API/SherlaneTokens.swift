// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The Sherlane account's tokens (access and refresh) and the one refresh at a time. They live in the secret store
/// (the keychain on the phone), never in a file or in the map's session. `SherlaneAuth` signs in and out through it;
/// `SherlaneClient` reads the access token and asks for a refresh when the server refuses it.
actor SherlaneTokens {
    static let shared = SherlaneTokens()

    /// Posted when a refresh the server refused has ended the session (the tokens are already gone).
    static let sessionEndedNotification = Notification.Name("SherlaneSessionEnded")

    enum RefreshOutcome: Equatable, Sendable {
        /// A new access token; the refresh token was rotated and stored.
        case refreshed(String)
        /// The server refused the refresh token: the session is over.
        case rejected
        /// The server could not be reached or did not answer: the tokens stay, the call fails for now.
        case unavailable
    }

    enum Key {
        static let access = "sherlane.accessToken"
        static let refresh = "sherlane.refreshToken"
        static let email = "sherlane.email"
    }

    private struct RefreshReply: Decodable {
        let accessToken: String
        let refreshToken: String
    }

    nonisolated let secrets: SecretStore
    private let session: URLSession
    private let baseURL: @Sendable () -> URL
    private var inFlight: Task<RefreshOutcome, Never>?

    init(secrets: SecretStore = SecretStores.standard, session: URLSession = .shared, baseURL: @escaping @Sendable () -> URL = { AppConfig.apiBaseURL }) {
        self.secrets = secrets
        self.session = session
        self.baseURL = baseURL
    }

    /// Whether a session is stored. Readable without waiting for the actor (the sign-in screen starts from it).
    nonisolated var hasSession: Bool {
        secrets.read(Key.refresh) != nil
    }

    nonisolated var storedEmail: String? {
        secrets.read(Key.email)
    }

    func accessToken() -> String? {
        secrets.read(Key.access)
    }

    func refreshToken() -> String? {
        secrets.read(Key.refresh)
    }

    /// Stores a new pair. False when the keychain refused it, in which case nothing is signed in.
    @discardableResult
    func save(access: String, refresh: String) -> Bool {
        let a = secrets.write(Key.access, access)
        let r = secrets.write(Key.refresh, refresh)
        if !(a && r) { clear() }
        return a && r
    }

    func saveEmail(_ email: String?) {
        if let email, !email.isEmpty {
            secrets.write(Key.email, email)
        } else {
            secrets.delete(Key.email)
        }
    }

    /// Forgets the session on this phone. The server's own refresh token is revoked by the caller first, where it can.
    func clear() {
        secrets.delete(Key.access)
        secrets.delete(Key.refresh)
        secrets.delete(Key.email)
    }

    /// The access token to use after the server refused `rejected` (the one that was sent). When another call has already
    /// refreshed, its token is returned without a second refresh. Otherwise one refresh runs; concurrent callers wait for it.
    func refresh(after rejected: String?) async -> RefreshOutcome {
        if let current = accessToken(), current != rejected {
            return .refreshed(current)
        }
        if let inFlight {
            return await inFlight.value
        }
        let task = Task { await self.performRefresh() }
        inFlight = task
        let outcome = await task.value
        inFlight = nil
        return outcome
    }

    private func performRefresh() async -> RefreshOutcome {
        guard let refresh = refreshToken() else {
            return .rejected
        }

        let url: URL
        do {
            url = try APITransport.url(base: baseURL(), path: "auth/refresh", query: [])
        } catch {
            return .unavailable
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let body = try? JSONEncoder().encode(["refreshToken": refresh]) else { return .unavailable }
        request.httpBody = body

        let answer: (status: Int, data: Data)
        do {
            answer = try await APITransport.send(request, on: session)
        } catch {
            // Offline says nothing about the token: the stored tokens stay.
            return .unavailable
        }
        let (status, data) = answer

        if (200..<300).contains(status) {
            // The server rotated the refresh token. A reply that cannot be read leaves the stored one replaced on the
            // server, so the session ends here, as the MAUI app did.
            guard let reply = try? JSONDecoder().decode(RefreshReply.self, from: data),
                  !reply.accessToken.isEmpty, !reply.refreshToken.isEmpty else {
                return endSession()
            }
            guard save(access: reply.accessToken, refresh: reply.refreshToken) else { return endSession() }
            return .refreshed(reply.accessToken)
        }

        if [400, 401, 403].contains(status) {
            return endSession()
        }
        return .unavailable
    }

    private func endSession() -> RefreshOutcome {
        clear()
        NotificationCenter.default.post(name: Self.sessionEndedNotification, object: nil)
        return .rejected
    }
}

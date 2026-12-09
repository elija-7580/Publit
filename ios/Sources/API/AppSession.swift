// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if os(iOS)
import CryptoKit
import DeviceCheck
#endif

/// What the phone proves about itself, bound to one nonce from the server. Empty (`.none`) when the platform cannot
/// attest; the server then decides (a Development server or the log-only rollout lets the call through, enforcement refuses it).
struct AppAttestResult: Equatable, Sendable {
    /// The App Attest attestation object, base64, sent once with a new key.
    var integrityToken: String? = nil
    /// The App Attest key id, base64.
    var keyId: String? = nil
    /// The App Attest assertion, base64, for every session after the key's first.
    var assertion: String? = nil

    static let none = AppAttestResult()
}

/// The platform's attestation. `result(nonce:)` never throws: a failure is `.none`, and the server still answers.
protocol AppAttesting: Sendable {
    func result(nonce: String) async -> AppAttestResult
    /// Forgets the key. Called when the server does not hold it (`APP_ATTEST_KEY_UNKNOWN`); the next attestation makes a new one.
    func discardKey() async
}

/// Apple App Attest (`DCAppAttestService`) on iPhone and iPad. Off the device (the watch, the simulator, the Linux test build)
/// it answers `.none`. The key id and the "attested" marker are kept in the secret store.
struct DeviceAppAttest: AppAttesting {
    static let keyIdName = "appattest.keyId"
    static let attestedName = "appattest.attestedKeyId"

    let secrets: SecretStore

    init(secrets: SecretStore = SecretStores.standard) {
        self.secrets = secrets
    }

    func result(nonce: String) async -> AppAttestResult {
        #if os(iOS)
        let service = DCAppAttestService.shared
        guard service.isSupported else { return .none }
        do {
            // The client data is the SHA-256 of the nonce's UTF-8, as the server checks it.
            let clientDataHash = Data(SHA256.hash(data: Data(nonce.utf8)))
            let keyId: String
            if let existing = secrets.read(Self.keyIdName), !existing.isEmpty {
                keyId = existing
            } else {
                keyId = try await service.generateKey()
                guard secrets.write(Self.keyIdName, keyId) else { return .none }
            }

            if secrets.read(Self.attestedName) != keyId {
                let attestation = try await service.attestKey(keyId, clientDataHash: clientDataHash)
                secrets.write(Self.attestedName, keyId)
                return AppAttestResult(integrityToken: attestation.base64EncodedString(), keyId: keyId, assertion: nil)
            }

            let assertion = try await service.generateAssertion(keyId, clientDataHash: clientDataHash)
            return AppAttestResult(integrityToken: nil, keyId: keyId, assertion: assertion.base64EncodedString())
        } catch {
            return .none
        }
        #else
        return .none
        #endif
    }

    func discardKey() async {
        secrets.delete(Self.keyIdName)
        secrets.delete(Self.attestedName)
    }
}

/// The app's session with the map (TransitGraphAPI): one short-lived token that every map call carries as `X-App-Session`,
/// and the single-use ticket that opens the map's web view with its cookie. The first session attests the install (a nonce
/// first, then App Attest or nothing); later sessions only renew it. One attestation runs at a time. The token and the
/// install's key live in the secret store, so a cold start does not attest again while the session is still good.
/// A failed attestation is an error for the caller, never a substitute.
actor AppSession {
    static let shared = AppSession()

    static let headerName = "X-App-Session"
    /// The platform string the server knows the iPhone by (its `AppAttestation` platforms are android, ios, maccatalyst, windows).
    static let platform = "ios"
    /// A token this close to its end is renewed before use.
    static let renewBefore: TimeInterval = 5 * 60
    static let attestationKeyUnknownCode = "APP_ATTEST_KEY_UNKNOWN"

    enum Key {
        static let token = "appsession.token"
        static let expiresAt = "appsession.expiresAt"
        static let installId = "appsession.installId"
    }

    private struct NonceReply: Decodable {
        let nonce: String
    }

    private struct IssuedReply: Decodable {
        let accessToken: String
        let expiresInSeconds: Int
    }

    private struct TicketReply: Decodable {
        let ticket: String
    }

    /// The body of `POST app/session`. Absent platform values are sent as null, as the MAUI app sends them.
    private struct SessionRequest: Encodable {
        let platform: String
        let installId: String
        let nonce: String
        let integrityToken: String?
        let keyId: String?
        let assertion: String?

        enum CodingKeys: String, CodingKey {
            case platform, installId, nonce, integrityToken, keyId, assertion
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(platform, forKey: .platform)
            try container.encode(installId, forKey: .installId)
            try container.encode(nonce, forKey: .nonce)
            try Self.encodeOptional(integrityToken, forKey: .integrityToken, in: &container)
            try Self.encodeOptional(keyId, forKey: .keyId, in: &container)
            try Self.encodeOptional(assertion, forKey: .assertion, in: &container)
        }

        private static func encodeOptional(_ value: String?, forKey key: CodingKeys,
                                           in container: inout KeyedEncodingContainer<CodingKeys>) throws {
            if let value {
                try container.encode(value, forKey: key)
            } else {
                try container.encodeNil(forKey: key)
            }
        }
    }

    private let session: URLSession
    private let secrets: SecretStore
    private let attester: AppAttesting
    private let baseURL: @Sendable () -> URL
    private let clock: @Sendable () -> Date
    private var inFlight: Task<String, Error>?

    init(session: URLSession = .shared,
         secrets: SecretStore = SecretStores.standard,
         attestation: AppAttesting? = nil,
         baseURL: @escaping @Sendable () -> URL = { AppConfig.mapBaseURL },
         clock: @escaping @Sendable () -> Date = { Date() }) {
        self.session = session
        self.secrets = secrets
        self.attester = attestation ?? DeviceAppAttest(secrets: secrets)
        self.baseURL = baseURL
        self.clock = clock
    }

    /// The session token, establishing a session first when there is none or it is about to end.
    func token() async throws -> String {
        if let stored = storedSession(), clock() < stored.expiresAt.addingTimeInterval(-Self.renewBefore) {
            return stored.token
        }
        if let inFlight {
            return try await inFlight.value
        }
        let task = Task { try await self.establish() }
        inFlight = task
        defer { inFlight = nil }
        return try await task.value
    }

    /// Forgets the session: the next call attests again. Called when the server refuses the token.
    func invalidate() async {
        secrets.delete(Key.token)
        secrets.delete(Key.expiresAt)
    }

    /// A single-use ticket for the map's web view (`app/session/web?ticket=…`), made from this install's session.
    /// A refused session is renewed once.
    func webTicket() async throws -> String {
        do {
            return try await requestWebTicket()
        } catch let problem as ApiProblem where problem.status == 401 {
            await invalidate()
            return try await requestWebTicket()
        }
    }

    private func requestWebTicket() async throws -> String {
        let sessionToken = try await token()
        var request = URLRequest(url: try APITransport.url(base: baseURL(), path: "app/session/web-ticket", query: []))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(sessionToken, forHTTPHeaderField: Self.headerName)
        let (status, data) = try await APITransport.send(request, on: session)
        guard (200..<300).contains(status) else { throw ApiProblem.decode(status: status, data: data) }
        let reply = try APITransport.decode(TicketReply.self, from: data)
        guard !reply.ticket.isEmpty else {
            throw ApiProblem(status: 200, code: "SERVER_UNAVAILABLE", title: nil, detail: "The server sent no web ticket.")
        }
        return reply.ticket
    }

    // MARK: - Establishing a session

    private func establish() async throws -> String {
        let nonce = try await fetchNonce()
        let first = await attester.result(nonce: nonce)
        do {
            return try await createSession(nonce: nonce, attestation: first)
        } catch let problem as ApiProblem where problem.code == Self.attestationKeyUnknownCode {
            // The server does not hold this install's App Attest key: the key is dropped and attested once more, with a new nonce.
            await attester.discardKey()
            let freshNonce = try await fetchNonce()
            let second = await attester.result(nonce: freshNonce)
            return try await createSession(nonce: freshNonce, attestation: second)
        }
    }

    private func fetchNonce() async throws -> String {
        let request = URLRequest(url: try APITransport.url(base: baseURL(), path: "app/session/nonce", query: []))
        let (status, data) = try await APITransport.send(request, on: session)
        guard (200..<300).contains(status) else { throw ApiProblem.decode(status: status, data: data) }
        let reply = try APITransport.decode(NonceReply.self, from: data)
        guard !reply.nonce.isEmpty else {
            throw ApiProblem(status: 200, code: "SERVER_UNAVAILABLE", title: nil, detail: "The server sent no nonce.")
        }
        return reply.nonce
    }

    private func createSession(nonce: String, attestation: AppAttestResult) async throws -> String {
        let body = SessionRequest(platform: Self.platform, installId: installId(), nonce: nonce,
                                  integrityToken: attestation.integrityToken,
                                  keyId: attestation.keyId, assertion: attestation.assertion)
        var request = URLRequest(url: try APITransport.url(base: baseURL(), path: "app/session", query: []))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(body)

        let (status, data) = try await APITransport.send(request, on: session)
        guard (200..<300).contains(status) else { throw ApiProblem.decode(status: status, data: data) }
        let issued = try APITransport.decode(IssuedReply.self, from: data)
        guard !issued.accessToken.isEmpty, issued.expiresInSeconds > 0 else {
            throw ApiProblem(status: 200, code: "SERVER_UNAVAILABLE", title: nil, detail: "The server sent no usable session.")
        }

        let expiresAt = clock().addingTimeInterval(TimeInterval(issued.expiresInSeconds))
        guard secrets.write(Key.token, issued.accessToken),
              secrets.write(Key.expiresAt, String(expiresAt.timeIntervalSince1970)) else {
            throw ApiProblem(status: 0, code: "SESSION_NOT_STORED", title: nil, detail: "The session could not be kept on this phone.")
        }
        return issued.accessToken
    }

    private func storedSession() -> (token: String, expiresAt: Date)? {
        guard let token = secrets.read(Key.token), !token.isEmpty,
              let text = secrets.read(Key.expiresAt), let seconds = TimeInterval(text) else { return nil }
        return (token, Date(timeIntervalSince1970: seconds))
    }

    /// A random id this install keeps; only a hash of it is ever logged on the server.
    private func installId() -> String {
        if let existing = secrets.read(Key.installId), !existing.isEmpty { return existing }
        let created = UUID().uuidString
        secrets.write(Key.installId, created)
        return created
    }
}

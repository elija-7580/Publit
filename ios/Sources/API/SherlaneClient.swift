// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A failed call to one of the Sherlane servers: the HTTP status (0 when no answer came) and the ProblemDetails `code`,
/// `title`, `detail` and `traceId` (each absent when the body carried none). Used by both clients, the map's and the
/// business API's. What a screen shows is `ApiMessages.text(for:)`: never the code itself, the detail or the trace id.
struct ApiProblem: Error, Equatable, Sendable {
    let status: Int
    let code: String?
    let title: String?
    /// The server's detail, or the app's own note on a failure it raised itself. For logs only; never shown.
    var detail: String? = nil
    /// The server's trace id. For logs and reports only; never shown.
    var traceId: String? = nil

    /// No answer from the server (offline, DNS, TLS, timeout).
    static let networkCode = "NETWORK_UNREACHABLE"
    /// A 2xx answer whose body is not the contract.
    static let unreadableCode = "RESPONSE_UNREADABLE"

    /// Reads the answer's body as Ballast's `ProblemReader` does: `code`, `title` (else `message`, else `error`), `detail`
    /// and `traceId`. A bare JSON string is the title. A body that is not JSON gives nothing, and a code is only ever taken
    /// from `code`, never from a title.
    static func decode(status: Int, data: Data) -> ApiProblem {
        guard let json = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return ApiProblem(status: status, code: nil, title: nil)
        }
        if let text = json as? String {
            return ApiProblem(status: status, code: nil, title: ApiProblem.nonEmpty(text))
        }
        guard let object = json as? [String: Any] else { return ApiProblem(status: status, code: nil, title: nil) }
        func field(_ name: String) -> String? {
            if let value = object[name] as? String { return ApiProblem.nonEmpty(value) }
            // ASP.NET answers in camelCase; any other casing of the same name is read too.
            guard let key = object.keys.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { return nil }
            return (object[key] as? String).flatMap { ApiProblem.nonEmpty($0) }
        }
        return ApiProblem(status: status,
                          code: field("code"),
                          title: field("title") ?? field("message") ?? field("error"),
                          detail: field("detail"),
                          traceId: field("traceId"))
    }

    private static func nonEmpty(_ text: String) -> String? {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }
}

/// Shared request plumbing for `SherlaneClient` and `TransitGraphClient`: URL building, one HTTP call, and the mapping of
/// transport failures to `ApiProblem`.
enum APITransport {
    static func url(base: URL, path: String, query: [URLQueryItem]) throws -> URL {
        let relative = path.hasPrefix("/") ? String(path.dropFirst()) : path
        guard let resolved = URL(string: relative, relativeTo: base)?.absoluteURL else {
            throw ApiProblem(status: 0, code: "REQUEST_URL_INVALID", title: nil)
        }
        guard !query.isEmpty else { return resolved }
        guard var components = URLComponents(url: resolved, resolvingAgainstBaseURL: true) else {
            throw ApiProblem(status: 0, code: "REQUEST_URL_INVALID", title: nil)
        }
        components.queryItems = query
        guard let url = components.url else { throw ApiProblem(status: 0, code: "REQUEST_URL_INVALID", title: nil) }
        return url
    }

    /// One call. Returns the status and body of any answer; throws `ApiProblem` (status 0) when no answer came.
    static func send(_ request: URLRequest, on session: URLSession) async throws -> (status: Int, data: Data) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw ApiProblem(status: 0, code: ApiProblem.networkCode, title: nil)
            }
            return (http.statusCode, data)
        } catch let problem as ApiProblem {
            throw problem
        } catch let error as URLError where error.code == .cancelled {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ApiProblem(status: 0, code: ApiProblem.networkCode, title: nil, detail: error.localizedDescription)
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw ApiProblem(status: 200, code: ApiProblem.unreadableCode, title: nil, detail: error.localizedDescription)
        }
    }
}

/// The client of Sherlane's business API (SherlaneAPI): riders' accounts, tickets, fares and the shop. Every call goes to
/// `AppConfig.apiBaseURL` with JSON in camelCase. An authorized call carries the account's bearer token from
/// `SherlaneTokens`; when the server refuses it (401) the tokens are refreshed once (one refresh at a time, shared with
/// every other call) and the call is tried once more. A refresh the server refuses ends the session.
final class SherlaneClient: @unchecked Sendable {
    static let shared = SherlaneClient()

    private let session: URLSession
    private let tokens: SherlaneTokens
    private let baseURL: @Sendable () -> URL

    init(session: URLSession = .shared, tokens: SherlaneTokens = .shared, baseURL: @escaping @Sendable () -> URL = { AppConfig.apiBaseURL }) {
        self.session = session
        self.tokens = tokens
        self.baseURL = baseURL
    }

    func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        try APITransport.decode(T.self, from: try await send("GET", path, query: query, body: nil, authorized: true))
    }

    func getData(_ path: String, query: [URLQueryItem] = []) async throws -> Data {
        try await send("GET", path, query: query, body: nil, authorized: true)
    }

    /// `authorized: false` for the calls that create a session (sign-in, register, refresh): no bearer token is sent.
    func post<B: Encodable, T: Decodable>(_ path: String, body: B, authorized: Bool = true) async throws -> T {
        try APITransport.decode(T.self, from: try await send("POST", path, query: [], body: try encode(body), authorized: authorized))
    }

    /// A command whose answer is only its result (a message, or nothing).
    func postVoid<B: Encodable>(_ path: String, body: B, authorized: Bool = true) async throws {
        _ = try await send("POST", path, query: [], body: try encode(body), authorized: authorized)
    }

    func put<B: Encodable, T: Decodable>(_ path: String, body: B) async throws -> T {
        try APITransport.decode(T.self, from: try await send("PUT", path, query: [], body: try encode(body), authorized: true))
    }

    /// A PUT whose answer is only its status (204).
    func putVoid<B: Encodable>(_ path: String, body: B) async throws {
        _ = try await send("PUT", path, query: [], body: try encode(body), authorized: true)
    }

    func patch<B: Encodable, T: Decodable>(_ path: String, body: B) async throws -> T {
        try APITransport.decode(T.self, from: try await send("PATCH", path, query: [], body: try encode(body), authorized: true))
    }

    func delete(_ path: String) async throws {
        _ = try await send("DELETE", path, query: [], body: nil, authorized: true)
    }

    private func encode<B: Encodable>(_ body: B) throws -> Data {
        try JSONEncoder().encode(body)
    }

    private func send(_ method: String, _ path: String, query: [URLQueryItem], body: Data?, authorized: Bool) async throws -> Data {
        var token: String?
        if authorized {
            token = await tokens.accessToken()
        } else {
            token = nil
        }
        var refreshed = false
        while true {
            var request = URLRequest(url: try APITransport.url(base: baseURL(), path: path, query: query))
            request.httpMethod = method
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            if let body {
                request.httpBody = body
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
            if let token {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }

            let (status, data) = try await APITransport.send(request, on: session)
            if (200..<300).contains(status) { return data }

            let problem = ApiProblem.decode(status: status, data: data)
            // Only a refused bearer token is refreshed, and only once per call.
            guard authorized, status == 401, token != nil, !refreshed else { throw problem }
            refreshed = true
            switch await tokens.refresh(after: token) {
            case .refreshed(let fresh):
                token = fresh
            case .rejected:
                throw problem
            case .unavailable:
                throw ApiProblem(status: 0, code: ApiProblem.networkCode, title: nil)
            }
        }
    }
}

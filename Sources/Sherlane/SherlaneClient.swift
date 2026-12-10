// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension APITransport {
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

    /// A DELETE that names what to remove in its body (`DELETE journeys/{id}/tickets`).
    func delete<B: Encodable>(_ path: String, body: B) async throws {
        _ = try await send("DELETE", path, query: [], body: try encode(body), authorized: true)
    }

    /// One file as `multipart/form-data` (field `file`), with plain form fields beside it (`reading=async`).
    func upload<T: Decodable>(_ path: String, fileName: String, mimeType: String, data: Data, fields: [String: String] = [:]) async throws -> T {
        let boundary = "publit-" + UUID().uuidString
        let body = Self.multipart(boundary: boundary, fileName: fileName, mimeType: mimeType, data: data, fields: fields)
        return try APITransport.decode(T.self, from: try await send("POST", path, query: [], body: body,
                                                                    contentType: "multipart/form-data; boundary=\(boundary)",
                                                                    authorized: true))
    }

    /// The multipart body of one file and its fields. Pure: the boundary is given. Quotes and line breaks in the file name
    /// become `_`, so the name can never end the header.
    static func multipart(boundary: String, fileName: String, mimeType: String, data: Data, fields: [String: String]) -> Data {
        var out = Data()
        func line(_ s: String) { out.append(Data((s + "\r\n").utf8)) }
        for (name, value) in fields.sorted(by: { $0.key < $1.key }) {
            line("--\(boundary)")
            line("Content-Disposition: form-data; name=\"\(name)\"")
            line("")
            line(value)
        }
        let safe = fileName.replacingOccurrences(of: "[\"\\r\\n]", with: "_", options: .regularExpression)
        line("--\(boundary)")
        line("Content-Disposition: form-data; name=\"file\"; filename=\"\(safe.isEmpty ? "ticket" : safe)\"")
        line("Content-Type: \(mimeType)")
        line("")
        out.append(data)
        out.append(Data("\r\n".utf8))
        line("--\(boundary)--")
        return out
    }

    private func encode<B: Encodable>(_ body: B) throws -> Data {
        try JSONEncoder().encode(body)
    }

    private func send(_ method: String, _ path: String, query: [URLQueryItem], body: Data?,
                      contentType: String = "application/json", authorized: Bool) async throws -> Data {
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
                request.setValue(contentType, forHTTPHeaderField: "Content-Type")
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

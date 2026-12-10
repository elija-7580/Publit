// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The client of the map (TransitGraphAPI): stations, departures, plans, live vehicles, bikes and scooters. Every
/// call goes to `AppConfig.mapBaseURL` with no session and no account token: the map's data routes are open, and each call
/// is made once.
final class TransitGraphClient: @unchecked Sendable {
    static let shared = TransitGraphClient()

    private let session: URLSession
    private let baseURL: @Sendable () -> URL

    init(session: URLSession = .shared, baseURL: @escaping @Sendable () -> URL = { AppConfig.mapBaseURL }) {
        self.session = session
        self.baseURL = baseURL
    }

    func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        try APITransport.decode(T.self, from: try await send("GET", path, query: query, body: nil).data)
    }

    func getData(_ path: String, query: [URLQueryItem] = []) async throws -> Data {
        try await send("GET", path, query: query, body: nil).data
    }

    /// The answer's body and its response headers (lower-cased names). The map's plan and board answers carry facts in
    /// headers (`X-Plan-Partial`, `X-Board-TimeZone`), so a caller that needs them asks here.
    func getAnswer(_ path: String, query: [URLQueryItem] = []) async throws -> (data: Data, headers: [String: String]) {
        let answer = try await send("GET", path, query: query, body: nil)
        return (answer.data, answer.headers)
    }

    func post<B: Encodable, T: Decodable>(_ path: String, body: B) async throws -> T {
        let data = try JSONEncoder().encode(body)
        return try APITransport.decode(T.self, from: try await send("POST", path, query: [], body: data).data)
    }

    /// A POST with a JSON body already built, answering the body and its headers (see `getAnswer`). `query` is sent in the
    /// address (`aiacts=1` on `plan` and `journeys/status`).
    func postAnswer(_ path: String, json: Data, query: [URLQueryItem] = []) async throws -> (data: Data, headers: [String: String]) {
        let answer = try await send("POST", path, query: query, body: json)
        return (answer.data, answer.headers)
    }

    private func send(_ method: String, _ path: String, query: [URLQueryItem], body: Data?) async throws -> (data: Data, headers: [String: String]) {
        var request = URLRequest(url: try APITransport.url(base: baseURL(), path: path, query: query))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let answer = try await Self.answer(request, on: session)
        if (200..<300).contains(answer.status) { return (answer.data, answer.headers) }
        throw ApiProblem.decode(status: answer.status, data: answer.data)
    }

    /// One call: the status, body and response headers of any answer. Throws `ApiProblem` (status 0) when no answer came.
    private static func answer(_ request: URLRequest, on session: URLSession) async throws
        -> (status: Int, data: Data, headers: [String: String]) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw ApiProblem(status: 0, code: ApiProblem.networkCode, title: nil)
            }
            var headers: [String: String] = [:]
            for (name, value) in http.allHeaderFields {
                if let name = name as? String, let value = value as? String { headers[name.lowercased()] = value }
            }
            return (http.statusCode, data, headers)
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

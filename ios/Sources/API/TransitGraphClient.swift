// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The client of the map (TransitGraphAPI): stations, departures, plans, live vehicles, notices, general events. Every call
/// goes to `AppConfig.mapBaseURL` and carries only the app session (`X-App-Session`, from `AppSession`). It never sends a
/// Sherlane account token: the map does not take one. When the server answers 401 `APP_SESSION_REQUIRED` the session is
/// dropped and the call is tried once more with a new one.
final class TransitGraphClient: @unchecked Sendable {
    static let shared = TransitGraphClient()

    static let sessionRequiredCode = "APP_SESSION_REQUIRED"

    private let session: URLSession
    private let appSession: AppSession
    private let baseURL: @Sendable () -> URL

    init(session: URLSession = .shared, appSession: AppSession = .shared, baseURL: @escaping @Sendable () -> URL = { AppConfig.mapBaseURL }) {
        self.session = session
        self.appSession = appSession
        self.baseURL = baseURL
    }

    func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        try APITransport.decode(T.self, from: try await send("GET", path, query: query, body: nil))
    }

    func getData(_ path: String, query: [URLQueryItem] = []) async throws -> Data {
        try await send("GET", path, query: query, body: nil)
    }

    func post<B: Encodable, T: Decodable>(_ path: String, body: B) async throws -> T {
        let data = try JSONEncoder().encode(body)
        return try APITransport.decode(T.self, from: try await send("POST", path, query: [], body: data))
    }

    private func send(_ method: String, _ path: String, query: [URLQueryItem], body: Data?, retried: Bool = false) async throws -> Data {
        var request = URLRequest(url: try APITransport.url(base: baseURL(), path: path, query: query))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        request.setValue(try await appSession.token(), forHTTPHeaderField: AppSession.headerName)

        let (status, data) = try await APITransport.send(request, on: session)
        if (200..<300).contains(status) { return data }

        let problem = ApiProblem.decode(status: status, data: data)
        if status == 401, problem.code == Self.sessionRequiredCode, !retried {
            await appSession.invalidate()
            return try await send(method, path, query: query, body: body, retried: true)
        }
        throw problem
    }
}

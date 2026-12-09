// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A failed call to the map server: the HTTP status (0 when no answer came) and the ProblemDetails `code`, `title`,
/// `detail` and `traceId` (each absent when the body carried none). What a screen shows is `ApiMessages.text(for:)`:
/// never the code itself, the detail or the trace id.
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

/// Request plumbing for `TransitGraphClient`: URL building and reading a JSON body.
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

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw ApiProblem(status: 200, code: ApiProblem.unreadableCode, title: nil, detail: error.localizedDescription)
        }
    }
}

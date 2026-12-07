// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The addresses of the two Sherlane servers this app talks to: the map (TransitGraphAPI, `MapBaseURL`) and the
/// business API (SherlaneAPI). Each build sets them in Info.plist from the `MAP_BASE_URL` and `API_BASE_URL` build
/// settings (keys `SherlaneMapURL` and `SherlaneApiURL`). An unset build setting, or one that is not a complete
/// https address, falls back to the production address. Both are kept with a trailing slash so relative paths
/// resolve under the whole base.
enum AppConfig {
    static let defaultMapBaseURL = URL(string: "https://api.transitgraph.unseenhorizonshq.com/")!
    static let defaultApiBaseURL = URL(string: "https://api.sherlane.unseenhorizonshq.com/")!

    static var mapBaseURL: URL {
        url(fromInfo: "SherlaneMapURL") ?? defaultMapBaseURL
    }

    static var apiBaseURL: URL {
        url(fromInfo: "SherlaneApiURL") ?? defaultApiBaseURL
    }

    private static func url(fromInfo key: String) -> URL? {
        parse(Bundle.main.object(forInfoDictionaryKey: key) as? String)
    }

    /// A complete https address with a host, with a trailing slash. Nil for an empty value, an unexpanded build
    /// setting (`$(MAP_BASE_URL)`) or anything else.
    static func parse(_ raw: String?) -> URL? {
        guard let text = raw?.trimmingCharacters(in: .whitespaces), !text.isEmpty, !text.hasPrefix("$("),
              let url = URL(string: text), url.scheme?.lowercased() == "https", url.host?.isEmpty == false else { return nil }
        return text.hasSuffix("/") ? url : URL(string: text + "/")
    }
}

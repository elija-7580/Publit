// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The addresses of Sherlane's two servers: the map (TransitGraphAPI) and the business API (SherlaneAPI).
///
/// The address of the map server this app reads its timetables, routes and live data from (TransitGraphAPI). Each build
/// sets it in Info.plist from the `MAP_BASE_URL` build setting (key `SherlaneMapURL`). An unset build setting, or one that
/// is not a complete https address, falls back to the production address. It is kept with a trailing slash so relative
/// paths resolve under the whole base.
enum AppConfig {
    static let defaultMapBaseURL = URL(string: "https://api.transitgraph.unseenhorizonshq.com/")!

    static var mapBaseURL: URL {
        parse(Bundle.main.object(forInfoDictionaryKey: "SherlaneMapURL") as? String) ?? defaultMapBaseURL
    }

    static let defaultApiBaseURL = URL(string: "https://api.sherlane.unseenhorizonshq.com/")!

    /// The business API (SherlaneAPI): the rider's account, saved trips and stops, wallet, tickets, prices and the shop.
    /// From the `API_BASE_URL` build setting (Info key `SherlaneApiURL`); https only, else the production address.
    static var apiBaseURL: URL {
        parse(Bundle.main.object(forInfoDictionaryKey: "SherlaneApiURL") as? String) ?? defaultApiBaseURL
    }

    /// The map's page that lists its data sources and their licences (Settings → Data sources).
    static var dataSourcesURL: URL {
        mapBaseURL.appendingPathComponent("map/data-sources.html")
    }

    /// A complete https address with a host, with a trailing slash. Nil for an empty value, an unexpanded build
    /// setting (`$(MAP_BASE_URL)`) or anything else.
    static func parse(_ raw: String?) -> URL? {
        guard let text = raw?.trimmingCharacters(in: .whitespaces), !text.isEmpty, !text.hasPrefix("$("),
              let url = URL(string: text), url.scheme?.lowercased() == "https", url.host?.isEmpty == false else { return nil }
        return text.hasSuffix("/") ? url : URL(string: text + "/")
    }
}

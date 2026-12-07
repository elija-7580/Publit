// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// A saved trip for the map page, as the URL fragment `#gttrip=<base64url JSON>` (port of the MAUI `SavedTripFragment`). A
/// browser never sends a fragment to a server, so the trip's lines and stops go only to the web view, which draws the trip as
/// saved and plans nothing. The JSON is `{"legs": [...]}` with each leg's mode, transit flag, ends (name, position, zone), the
/// route and train numbers, the operator, the stop names, the UTC start and end, and `path` when it was saved with one.
enum SherlaneTripFragment {
    static let prefix = "#gttrip="

    /// The fragment for `legs`, starting with `#gttrip=`.
    static func build(_ legs: [SherlaneLeg]) -> String {
        let object: [String: Any] = ["legs": legs.map(legObject)]
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
        let base64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return prefix + base64
    }

    private static func legObject(_ leg: SherlaneLeg) -> [String: Any] {
        var object: [String: Any] = [
            "mode": leg.mode,
            "isTransit": leg.isTransit,
            "from": place(name: leg.fromName, lat: leg.fromLat, lon: leg.fromLon, zone: leg.fromTimeZone),
            "to": place(name: leg.toName, lat: leg.toLat, lon: leg.toLon, zone: leg.toTimeZone),
            "start": leg.startTime,
            "end": leg.endTime,
        ]
        put(&object, "routeShortName", leg.routeShortName)
        put(&object, "tripShortName", leg.tripShortName)
        put(&object, "routeLongName", leg.routeLongName)
        put(&object, "operatorGlobalId", leg.operatorGlobalId)
        put(&object, "fromStopName", leg.fromStopName)
        put(&object, "toStopName", leg.toStopName)
        // The stored path is kept only when it is valid JSON; otherwise the page draws the two ends.
        if let path = leg.path, let data = path.data(using: .utf8),
           let node = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            object["path"] = node
        }
        return object
    }

    private static func place(name: String?, lat: Double, lon: Double, zone: String?) -> [String: Any] {
        var object: [String: Any] = ["name": name ?? "", "lat": lat, "lon": lon]
        put(&object, "timeZone", zone)
        return object
    }

    private static func put(_ object: inout [String: Any], _ key: String, _ value: String?) {
        if let value, !value.isEmpty { object[key] = value }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// "Only routes with this line" (wish #48, #323): the rider picks the line they want to ride ("4", "U3",
/// "S45") and Plan lists only routes that ride it. MOTIS has no line filter, so the routes it finds are
/// filtered here, and when a page has too few of them, later pages are asked for too (`extraPages`).
enum RouteLineFilter {
    /// Routes with the line to aim for before showing the list.
    static let wanted = 3
    /// Later pages asked for at most, on top of the first, to find routes with the line.
    static let extraPages = 3
    /// Longest line name taken from the text field ("Lufthansa Express Bus" is 21).
    static let maxLength = 24

    /// Words in front of a line number that riders and feeds add or leave out: "Bus 4" is line 4,
    /// "Tram 2" and "STR 2" are line 2. Only taken off when a number follows ("STRAND" stays).
    static let genericPrefixes = ["NACHTBUS", "METROBUS", "BUS", "TRAM", "STR", "STB", "LINIE", "LINE", "LINEA", "LÍNEA", "LIGNE", "LINJE"]

    /// The text from the field: trimmed and shortened, nil when nothing is left.
    static func cleaned(_ input: String) -> String? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, normalized(s) != nil else { return nil }
        return String(s.prefix(maxLength))
    }

    /// A line name to compare: upper case, letters and digits only ("U 3", "u3" and "U-3" are "U3"),
    /// without a generic word before a number ("Bus 4" is "4"). Nil when nothing is left.
    static func normalized(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let id = raw.uppercased().filter { $0.isLetter || $0.isNumber }
        guard !id.isEmpty else { return nil }
        for prefix in genericPrefixes where id.hasPrefix(prefix) {
            let rest = id.dropFirst(prefix.count)
            if let first = rest.first, first.isNumber { return String(rest) }
        }
        return id
    }

    /// Every name a ride goes by: the short name, the display name, the train number, the line as on
    /// the platforms (Paris "3bis", the Austrian "REX 3" behind a train number).
    static func names(short: String?, display: String?, tripShort: String?, mode: String, routeId: String?) -> [String] {
        [short, display, tripShort, TransitLabels.lineName(short, mode: mode), TransitLabels.lineName(display, mode: mode),
         TransitLabels.line(fromRouteId: routeId)].compactMap { $0 }
    }

    /// Whether a ride with these names is the line the rider asked for.
    static func matches(names: [String], line: String) -> Bool {
        guard let wanted = normalized(line) else { return true }
        return names.contains { normalized($0) == wanted }
    }

    static func matches(_ leg: Leg, line: String) -> Bool {
        guard leg.isTransit else { return false }
        return matches(names: names(short: leg.routeShortName, display: leg.displayName, tripShort: leg.tripShortName,
                                    mode: leg.mode, routeId: leg.routeId), line: line)
    }

    /// A route rides the line somewhere on the way. Walking the whole way never does.
    static func rides(_ it: Itinerary, line: String) -> Bool {
        it.legs.contains { matches($0, line: line) }
    }

    /// The routes that ride the line, in their order; all of them without a line.
    static func filter(_ list: [Itinerary], line: String?) -> [Itinerary] {
        guard let line, normalized(line) != nil else { return list }
        return list.filter { rides($0, line: line) }
    }

    /// Ask for another later page: fewer routes with the line than wanted, a page left and requests to spare.
    static func needsMore(found: Int, pagesAsked: Int, hasCursor: Bool) -> Bool {
        hasCursor && found < wanted && pagesAsked < extraPages
    }

    /// Part of the query key: another line means other routes.
    static func key(_ line: String?) -> String {
        guard let n = normalized(line) else { return "" }
        return "|line" + n
    }
}

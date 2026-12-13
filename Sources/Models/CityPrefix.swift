// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The town in front of every stop name of a trip, left out where the whole trip stays there: Austrian
/// feeds name stops "Wien Kagran", "Wien Alte Donau", "Wien Schwedenplatz", and inside Vienna the "Wien"
/// on every line said nothing (feedback 2026-12-12). A trip between towns keeps the full names, and a
/// name that would be left as only "Hbf" or "Bahnhof" keeps its town.
enum CityPrefix {
    /// What may not stand alone once the town is gone.
    static let generic: Set<String> = ["hbf", "hauptbahnhof", "bahnhof", "bf", "bhf", "station", "centrale", "centraal",
                                       "central", "gare", "nord", "süd", "ost", "west", "mitte", "zentrum", "ort"]
    /// First words of two-word towns that are no town alone ("Bad Vöslau" and "Bad Ischl" share no town).
    static let leadWords: Set<String> = ["bad", "sankt", "san", "santa", "santo", "saint", "sainte", "neu", "groß", "klein", "markt", "maria"]

    /// The town all names start with, at most two words ("Wien", "Bad Vöslau"), nil where they do not share one.
    static func common(_ names: [String]) -> String? {
        let names = Array(Set(names.filter { !$0.isEmpty }))
        guard names.count >= 2, let first = names.first else { return nil }
        let words = first.split(separator: " ").map(String.init)
        var best: String?
        for count in 1...min(2, max(1, words.count - 1)) {
            var prefix = words.prefix(count).joined(separator: " ")
            if prefix.hasSuffix(",") { prefix.removeLast() }
            // "St." alone is not a town; very short words are not either.
            guard prefix.count >= 3, !prefix.hasSuffix("."), !leadWords.contains(prefix.lowercased()) else { continue }
            guard names.allSatisfy({ starts($0, with: prefix) }) else { break }
            best = prefix
        }
        return best
    }

    /// The town most stops around you share (wish 74, Wiesbaden: every stop on the board started
    /// "Wiesbaden …" and the part that tells them apart came last). At least two stops and more than half
    /// of them must start with it; stops in another town keep their full names.
    static func dominant(_ names: [String]) -> String? {
        let names = Array(Set(names.filter { !$0.isEmpty }))
        guard names.count >= 2 else { return nil }
        if let all = common(names) { return all }
        var best: (prefix: String, count: Int)?
        var tried = Set<String>()
        for name in names {
            let words = name.split(separator: " ").map(String.init)
            for count in 1...min(2, max(1, words.count - 1)) {
                var prefix = words.prefix(count).joined(separator: " ")
                if prefix.hasSuffix(",") { prefix.removeLast() }
                guard prefix.count >= 3, !prefix.hasSuffix("."), !leadWords.contains(prefix.lowercased()),
                      tried.insert(prefix).inserted else { continue }
                let n = names.filter { starts($0, with: prefix) }.count
                if n >= 2, n * 2 > names.count, n > (best?.count ?? 0) || (n == best?.count && prefix.count > best!.prefix.count) {
                    best = (prefix, n)
                }
            }
        }
        return best?.prefix
    }

    /// The stops of a trip's rides (walks start and end at addresses, which do not count).
    static func common(in itinerary: Itinerary) -> String? {
        common(itinerary.legs.filter(\.isTransit).flatMap { $0.allStops.map(\.name) })
    }

    /// "Wien Kagran" → "Kagran" with "Wien"; the name itself where it does not start with it or too little is left.
    static func short(_ name: String, prefix: String?) -> String {
        guard let prefix, starts(name, with: prefix) else { return name }
        let rest = name.dropFirst(prefix.count).drop { $0 == " " || $0 == "," }
        guard rest.count >= 3, !generic.contains(rest.lowercased()) else { return name }
        return String(rest)
    }

    private static func starts(_ name: String, with prefix: String) -> Bool {
        guard name.hasPrefix(prefix), name.count > prefix.count else { return false }
        let next = name[name.index(name.startIndex, offsetBy: prefix.count)]
        return next == " " || next == ","
    }
}

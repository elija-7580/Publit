import Foundation

/// A suggestion from Apple Maps' autocomplete: a name without coordinates yet.
/// It is looked up when picked (`PlaceSearchModel.resolve`).
struct PlaceSuggestion: Identifiable, Hashable, Sendable {
    enum Source: Hashable, Sendable { case apple }
    let id: String
    let title: String
    let subtitle: String
    let source: Source
    /// A street address (with or without number), not a shop or sight.
    var isAddress = false
    /// Apple's completer is asked for addresses and places only.
    var isStop = false
}

/// One line in the place search: a hit with coordinates (Transitous, a map link, a resolved place)
/// or an autocomplete suggestion.
enum PlaceHit: Identifiable, Hashable, Sendable {
    case match(GeocodeMatch)
    case suggestion(PlaceSuggestion)

    var id: String {
        switch self {
        case .match(let m): return "m|" + m.id
        case .suggestion(let s): return "s|" + s.id
        }
    }

    var title: String {
        switch self {
        case .match(let m): return m.name
        case .suggestion(let s): return s.title
        }
    }

    var isStop: Bool {
        switch self {
        case .match(let m): return m.isStop
        case .suggestion(let s): return s.isStop
        }
    }

    var match: GeocodeMatch? {
        if case .match(let m) = self { return m }
        return nil
    }
}

/// What the place search looks for (the scope bar).
enum PlaceSearchScope: String, CaseIterable, Identifiable, Sendable {
    case all, stops, addresses, places
    var id: String { rawValue }
    var apiType: String? {
        switch self {
        case .all: return nil
        case .stops: return "STOP"
        case .addresses: return "ADDRESS"
        case .places: return "PLACE"
        }
    }
    var title: String {
        switch self {
        case .all: return L10n.t("All")
        case .stops: return L10n.t("Stops")
        case .addresses: return L10n.t("Addresses")
        case .places: return L10n.t("Places")
        }
    }
}

/// The place search's list: the map's hits in the map's order (TransitGraph ranks them, near the point
/// sent first). The app re-ranks nothing (owner, 2026-12-09); "Stops" keeps the stops only.
enum PlaceSearchRanking {
    static let limit = 25

    static func list(_ found: [GeocodeMatch], scope: PlaceSearchScope) -> [PlaceHit] {
        var seen = Set<String>()
        let kept = found.filter { (scope != .stops || $0.isStop) && seen.insert($0.id).inserted }
        return Array(kept.prefix(limit)).map(PlaceHit.match)
    }
}

/// The stop search right on Nearby (wish #52, #337): a short list under the field, stops before
/// places. A place shows the departures of the stop closest to it, within `placeRadius`.
enum StopSearchHits {
    static let limit = 6
    /// A place farther than this (metres) from every stop has no departures "there".
    static let placeRadius = 1200

    static func shown(_ hits: [PlaceHit]) -> [PlaceHit] {
        Array((hits.filter(\.isStop) + hits.filter { !$0.isStop }).prefix(limit))
    }
}

import Foundation

/// A suggestion from Apple Maps' or Google's autocomplete: a name without coordinates yet.
/// It is looked up when picked (`PlaceSearchModel.resolve`).
struct PlaceSuggestion: Identifiable, Hashable, Sendable {
    enum Source: Hashable, Sendable { case apple, google }
    let id: String
    let title: String
    let subtitle: String
    let source: Source
    /// A street address (with or without number), not a shop or sight.
    var isAddress = false
    /// Google sometimes suggests stations; Apple's completer is asked for addresses and places only.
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

/// Order of the place search, like Apple Maps: what you are typing comes first.
///
/// Stops come from Transitous (they route best by their ID), addresses and places from Apple's
/// autocomplete, which finds every street and house number as you type. Stops that carry every
/// word of the query head the list; an address query with a house number puts the addresses first.
/// Hits in another town (farther than `SearchBias.farDistance` from `near`) come after everything
/// near you and after Apple's suggestions, which Apple already picks around you (#112).
enum PlaceSearchRanking {
    static let limit = 25

    static func order(transit: [GeocodeMatch], suggestions: [PlaceSuggestion], query: String,
                      scope: PlaceSearchScope, near: LatLon? = nil) -> [PlaceHit] {
        let words = SearchBias.words(query)
        let number = SearchBias.houseNumber(in: query)
        // A rank folds names, streets and areas. Compute it once, never inside the sort comparator.
        // Swift's stable sort keeps provider order within a rank.
        typealias Ranked = (match: GeocodeMatch, rank: Int, far: Bool)
        let ranked: [Ranked] = transit.map {
            ($0, SearchBias.rank($0, words: words, number: number), SearchBias.isFar($0, from: near))
        }.sorted { $0.1 < $1.1 }
        let stops = ranked.filter { $0.match.isStop && !$0.far }
        let farStops = ranked.filter { $0.match.isStop && $0.far }
        if scope == .stops { return (stops + farStops).prefix(limit).map { .match($0.match) } }

        // A suggestion that is a stop already listed (same name) only once: the stop routes better.
        // A street stays next to the stop named after it: it is another place to go to
        // ("Utendorfgasse" in Vienna, the bus stop and the street, #115).
        let stopNames = Set(stops.map { StopGrouping.normalizedName($0.match.name) })
        let kept = suggestions.filter { $0.isAddress || !stopNames.contains(StopGrouping.normalizedName($0.title)) }
        let keptNames = Set(kept.map { StopGrouping.normalizedName($0.title) })
        let allOthers = ranked.filter {
            !$0.match.isStop && (keptNames.isEmpty || !keptNames.contains(StopGrouping.normalizedName($0.match.name)))
        }
        let others = allOthers.filter { !$0.far }
        let farOthers = allOthers.filter(\.far)

        let strongStops = stops.filter { $0.rank == 0 }.map(\.match)
        let weakStops = stops.filter { $0.rank != 0 }.map(\.match)
        var out: [PlaceHit] = []
        switch scope {
        case .stops:
            break
        case .addresses, .places:
            out = kept.map(PlaceHit.suggestion)
            if kept.isEmpty { out += (others + farOthers).map { .match($0.match) } }
        case .all:
            if number != nil {
                // "Hauptstraße 12": the address is what is meant.
                out = kept.map(PlaceHit.suggestion) + strongStops.map(PlaceHit.match)
            } else {
                out = strongStops.prefix(3).map(PlaceHit.match) + kept.map(PlaceHit.suggestion)
                    + strongStops.dropFirst(3).map(PlaceHit.match)
            }
            // Without any suggestion (offline, Apple has nothing) Transitous' hits are all there is.
            let rest = kept.isEmpty ? others : others.filter { $0.rank == 0 }
            out += rest.map { PlaceHit.match($0.match) } + weakStops.map(PlaceHit.match)
            // Other towns last: the stop "Ulm Torstraße" after Berlin's Torstraße.
            let farRest = kept.isEmpty ? farOthers : farOthers.filter { $0.rank == 0 }
            out += (farStops + farRest).sorted { $0.rank < $1.rank }.map { .match($0.match) }
        }
        var seen = Set<String>()
        return Array(out.filter { seen.insert($0.id).inserted }.prefix(limit))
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

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// An airport with scheduled flights (table from OurAirports, `AirportTable`).
struct Airport: Hashable, Sendable, Identifiable {
    let iata: String
    let name: String
    let city: String
    let country: String
    let lat: Double
    let lon: Double
    /// In the Schengen area: no passport control within it.
    let schengen: Bool
    let large: Bool
    var id: String { iata }
    var coordinate: LatLon { LatLon(lat: lat, lon: lon) }
}

/// "To my flight" (#381, light flight support, decided 07.12.2026): Publit is no flight app, but it gets you to
/// the airport in time. With an airport as destination you enter when the flight leaves; Publit plans to arrive
/// early enough (2 h within Schengen, 3 h outside, 30 min less with hand luggage only). With the airport you fly
/// to, it offers a neutral flight search and, between cities close enough, the same trip by train to compare.
enum FlightPlan {
    static let all: [Airport] = AirportTable.rows.map {
        Airport(iata: $0.0, name: $0.1, city: $0.2, country: $0.3, lat: $0.4, lon: $0.5, schengen: $0.6, large: $0.7)
    }
    private static let byCode: [String: Airport] = Dictionary(all.map { ($0.iata, $0) }, uniquingKeysWith: { a, _ in a })

    /// A destination counts as the airport within this distance of its reference point (terminals, the station).
    static let radius = 3_000.0
    static let schengenMinutes = 120
    static let outsideMinutes = 180
    static let handLuggageSaves = 30
    /// Up to this straight-line distance between the airports the train is worth a look.
    static let trainCompareKm = 900.0

    static func airport(_ iata: String) -> Airport? { byCode[iata.uppercased()] }

    /// The airport a destination is at: the nearest within `radius`, or one whose code or name the place carries.
    static func airport(at point: LatLon, name: String = "") -> Airport? {
        if let near = all.map({ ($0, $0.coordinate.distance(to: point)) }).filter({ $0.1 <= radius }).min(by: { $0.1 < $1.1 }) {
            return near.0
        }
        // A station called "Flughafen Wien" lies a little outside the circle at some airports.
        let words = name.uppercased().split(whereSeparator: { !$0.isLetter })
        guard words.contains(where: { airportWords.contains(String($0)) }) else { return nil }
        return all.filter { $0.coordinate.distance(to: point) <= 8_000 }.min { $0.coordinate.distance(to: point) < $1.coordinate.distance(to: point) }
    }

    /// "Airport" in the app's languages, as stations and stops name it.
    static let airportWords: Set<String> = ["AIRPORT", "FLUGHAFEN", "AEROPORTO", "AÉROPORT", "AEROPORT", "AEROPUERTO", "LUCHTHAVEN",
        "LOTNISKO", "LETIŠTĚ", "LETISKO", "REPÜLŐTÉR", "ΑΕΡΟΔΡΟΜΙΟ", "ΑΕΡΟΛΙΜΆΝΑΣ", "HAVALIMANI", "АЕРОПОРТ", "ЛЕТИЩЕ", "ZRAČNA", "LETALIŠČE",
        "FLYGPLATS", "LUFTHAVN", "LENTOASEMA", "AEROPORTUL", "AIRFIELD"]

    /// Minutes before departure to be at the airport. Flying within Schengen needs no passport control.
    static func leadMinutes(schengen: Bool, handLuggageOnly: Bool) -> Int {
        (schengen ? schengenMinutes : outsideMinutes) - (handLuggageOnly ? handLuggageSaves : 0)
    }

    /// Within Schengen only when both airports are; without the destination airport the departure airport decides
    /// (most flights from a Schengen airport stay inside).
    static func withinSchengen(from: Airport, to: Airport?) -> Bool {
        from.schengen && (to?.schengen ?? true)
    }

    /// When to be at the airport.
    static func arriveBy(departure: Date, from: Airport, to: Airport?, handLuggageOnly: Bool) -> Date {
        departure.addingTimeInterval(-Double(leadMinutes(schengen: withinSchengen(from: from, to: to), handLuggageOnly: handLuggageOnly)) * 60)
    }

    /// Whether the train is worth comparing: different cities, close enough.
    static func compareTrain(from: Airport, to: Airport) -> Bool {
        from.iata != to.iata && from.city != to.city && from.coordinate.distance(to: to.coordinate) / 1000 <= trainCompareKm
    }

    /// Airports for a search text: by code first, then city and name, large airports first.
    static func search(_ text: String, limit: Int = 8) -> [Airport] {
        let t = text.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        guard t.count >= 2 else { return [] }
        func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let code = all.filter { $0.iata.lowercased() == t.lowercased() }
        let rest = all.filter { a in a.iata.lowercased() != t.lowercased() && (fold(a.city).hasPrefix(t) || fold(a.name).contains(t)) }
            .sorted { ($0.large ? 0 : 1, $0.city) < ($1.large ? 0 : 1, $1.city) }
        return Array((code + rest).prefix(limit))
    }

    /// A neutral flight search for the route (no tracking, no affiliate).
    static func searchURL(from: Airport, to: Airport?, on date: Date) -> URL {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let q = ["flights", from.iata, to.map { "to \($0.iata)" }, f.string(from: date)].compactMap { $0 }.joined(separator: " ")
        var c = URLComponents(string: "https://duckduckgo.com/")!
        c.queryItems = [URLQueryItem(name: "q", value: q)]
        return c.url!
    }
}

/// The flight entered for "To my flight".
struct FlightInfo: Hashable, Sendable {
    var departure: Date
    var from: Airport
    var to: Airport?
    var handLuggageOnly: Bool
    var arriveBy: Date { FlightPlan.arriveBy(departure: departure, from: from, to: to, handLuggageOnly: handLuggageOnly) }
    var leadMinutes: Int { FlightPlan.leadMinutes(schengen: FlightPlan.withinSchengen(from: from, to: to), handLuggageOnly: handLuggageOnly) }
}

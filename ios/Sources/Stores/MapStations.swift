import Foundation

/// A pin on the station map: one station as the map (TransitGraph) sends it. The map merges a station's
/// platforms and feeds itself, so the app groups nothing by name or distance.
struct MapStation: Identifiable, Hashable {
    let id: String
    let name: String
    let coordinate: LatLon
    let modes: [String]
    let importance: Double
    /// A stop where only buses or trams call; its departures are only those leaving from there.
    var isPole = false

    var mainMode: String {
        let order = ["HIGHSPEED_RAIL", "LONG_DISTANCE", "NIGHT_RAIL", "REGIONAL_FAST_RAIL", "REGIONAL_RAIL", "RAIL", "SUBURBAN",
                     "SUBWAY", "METRO", "TRAM", "FERRY", "AIRPLANE", "FUNICULAR", "AERIAL_LIFT", "COACH", "BUS"]
        return order.first(where: modes.contains) ?? modes.first ?? "BUS"
    }
    var isMajor: Bool { modes.contains { $0 != "BUS" && $0 != "COACH" } && !isPole }

    /// Map label without a leading "City, " (the city is obvious on the map).
    static func shortName(_ name: String) -> String {
        guard let r = name.range(of: ", ") else { return name }
        let city = name[..<r.lowerBound], rest = name[r.upperBound...]
        guard city.count <= 24, rest.count >= 3 else { return name }
        return String(rest)
    }

    /// At most this many pins; MapKit annotations get slow beyond a few hundred.
    static let maxStations = 250

    /// A stop where only buses or trams call.
    static func isPole(_ s: MapStop) -> Bool {
        guard let modes = s.modes, !modes.isEmpty else { return false }
        return modes.allSatisfy(StopGrouping.isStreetMode)
    }

    /// One pin per station, the most important first; the same station listed twice makes one pin.
    /// The result does not depend on the order of `stops`.
    static func group(_ stops: [MapStop]) -> [MapStation] {
        let sorted = stops.sorted { a, b in
            let ia = a.importance ?? 0, ib = b.importance ?? 0
            return ia != ib ? ia > ib : a.stopId < b.stopId
        }
        var seen = Set<String>()
        var out: [MapStation] = []
        for s in sorted where seen.insert(s.stopId).inserted {
            out.append(MapStation(id: s.stopId, name: s.name, coordinate: s.coordinate,
                                  modes: Array(Set(s.modes ?? [])).sorted(), importance: s.importance ?? 0, isPole: isPole(s)))
        }
        return Array(out.prefix(maxStations))
    }
}

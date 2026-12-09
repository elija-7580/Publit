import Foundation

/// Departures of one station as the map (TransitGraph) sends it. The map merges a station's platforms and
/// feeds itself, so the app groups nothing by name or distance: one board per station id.
struct StopGroup: Identifiable, Sendable {
    let id: String
    let name: String
    let coordinate: LatLon
    var stopIds: [String]
    var departures: [StopTime]
    var distance: Double?
    /// A single street stop: only its own departures, at its own position (not the station's middle).
    var isPole = false
    /// Main destinations from this street stop, to tell it from the one across the road.
    var directions: [String] = []
}

enum StopGrouping {
    /// A saved stop and a station with the same name closer than this are taken as the same place
    /// (matching saved stops to the nearby list; not used to group departures).
    static let mergeRadius = 300.0

    static func normalizedName(_ name: String) -> String {
        // Turkish dotless/dotted i do not fold to "i" on their own.
        name.replacingOccurrences(of: "ı", with: "i").replacingOccurrences(of: "İ", with: "I")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Buses, coaches and trams stop at the roadside, usually one stop per direction.
    static func isStreetMode(_ mode: String) -> Bool {
        switch mode {
        case "BUS", "COACH", "TRAM", "TROLLEYBUS", "CABLE_CAR": return true
        default: return false
        }
    }

    /// One group per station of the map, nearest first. The departures keep their order by time.
    /// - Parameter stations: the stations the board read; one without departures here is a group with none
    ///   (owner, 2026-12-09: a stop that is near is listed, never left out because its board is empty).
    /// - Parameter separatePoles: a station where only buses or trams stop is a street stop: its board
    ///   shows only its own departures and its main directions.
    static func group(_ stopTimes: [StopTime], stations: [NearbyStation] = [], around here: LatLon?,
                      separatePoles: Bool = true) -> [StopGroup] {
        var groups: [StopGroup] = []
        var index: [String: Int] = [:]
        for st in stopTimes.sorted(by: { $0.departureTime < $1.departureTime }) {
            let sid = st.place.stopId ?? st.place.stationId
            if let i = index[sid] {
                groups[i].departures.append(st)
            } else {
                index[sid] = groups.count
                let c = st.place.coordinate
                groups.append(StopGroup(id: sid, name: st.place.name, coordinate: c,
                                        stopIds: st.place.stopId.map { [$0] } ?? [],
                                        departures: [st], distance: here?.distance(to: c)))
            }
        }
        for i in groups.indices where separatePoles && groups[i].departures.allSatisfy({ isStreetMode($0.mode) }) {
            groups[i].isPole = true
            groups[i].directions = directions(groups[i].departures)
        }
        for station in stations where index[station.groupId] == nil {
            index[station.groupId] = groups.count
            let c = station.place.coordinate
            groups.append(StopGroup(id: station.groupId, name: station.place.name, coordinate: c,
                                    stopIds: station.place.stopId.map { [$0] } ?? [],
                                    departures: [], distance: here?.distance(to: c)))
        }
        return groups.sorted { ($0.distance ?? .infinity) < ($1.distance ?? .infinity) }
    }

    /// The most frequent destinations, at most `limit`.
    static func directions(_ departures: [StopTime], limit: Int = 2) -> [String] {
        var counts: [String: Int] = [:]
        var first: [String: Int] = [:]
        for (i, st) in departures.enumerated() {
            let d = st.directionName ?? st.headsign
            guard !d.isEmpty else { continue }
            counts[d, default: 0] += 1
            if first[d] == nil { first[d] = i }
        }
        return counts.keys.sorted { counts[$0]! != counts[$1]! ? counts[$0]! > counts[$1]! : first[$0]! < first[$1]! }
            .prefix(limit).map { $0 }
    }
}

import Foundation

/// Walks out of a station, for the boarding hint (`ExitAdvice`), and the "Not right?" corrections the user made
/// for it, kept on this device. The signed exit numbers ("Take exit B2") came from OpenStreetMap through the
/// public Overpass servers; Publit calls no server but ours, so they are gone and only these rules stay.
final class StationExits: @unchecked Sendable {
    static let shared = StationExits()

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    // MARK: Which walks

    /// Rides that end in a station building or underground: metro and trains (not trams and buses,
    /// which stop in the street).
    static let stationModes: Set<String> = ["SUBWAY", "METRO", "HIGHSPEED_RAIL", "LONG_DISTANCE", "REGIONAL_RAIL",
                                            "REGIONAL_FAST_RAIL", "NIGHT_RAIL", "RAIL", "SUBURBAN"]

    /// The walk after a ride that ends in a station (metro, train, or any ride whose walk starts
    /// below street level), unless it only changes to another platform of that station.
    static func leavesStation(_ legs: [Leg], at i: Int) -> Bool {
        guard legs.indices.contains(i), i > 0, !legs[i].isTransit else { return false }
        let walk = legs[i], before = legs[i - 1]
        guard before.isTransit else { return false }
        let levels = (walk.steps ?? []).flatMap { [$0.fromLevel, $0.toLevel] }.compactMap { $0 }
        let startsBelow = (levels.first ?? 0) < 0
        guard startsBelow || stationModes.contains(before.mode) else { return false }
        // Known levels: it has to come up to the street. Unknown: a short walk to another train is a change.
        if !levels.isEmpty, startsBelow { return levels.contains { $0 >= 0 } }
        if let next = legs[safe: i + 1], stationModes.contains(next.mode), (walk.distance ?? .infinity) < 250 { return false }
        return true
    }

    /// About 100 m: platforms of one station share their entrances.
    static func areaKey(_ p: LatLon) -> String { String(format: "%.3f,%.3f", p.lat, p.lon) }

    /// Posted when the user corrects the part of the train: routes and live trips show the new one.
    static let preferenceChanged = Notification.Name("StationExits.preferenceChanged")
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// One station around a place, for the "Stops nearby" shortcut.
struct NearbyStop: Hashable, Sendable {
    let stopId: String
    let name: String
    let coordinate: LatLon
    /// Metres from the place asked about.
    let distance: Double
    /// The strongest mode there (train before tram before bus), for its symbol.
    let mainMode: String
}

/// Stations within a radius the user picks (Shortcuts, Reddit wish 30.11.2026): every stop the map
/// knows there, also those with no departure in the next hour, one entry per station, nearest first.
enum NearbyStops {
    static let defaultRadius = 500
    static let minRadius = 50
    static let maxRadius = 3000
    static let defaultLimit = 10
    static let maxLimit = 50
    /// The map sends buses and trams from zoom 14; 16 is the most detailed answer.
    static let zoom = 16

    static func clampedRadius(_ radius: Int) -> Int { max(minRadius, min(maxRadius, radius)) }
    static func clampedLimit(_ limit: Int) -> Int { max(1, min(maxLimit, limit)) }

    /// The square around `center` that holds the circle of `radius` metres.
    static func box(around center: LatLon, radius: Double) -> (min: LatLon, max: LatLon) {
        let dLat = radius / 110_540
        let dLon = radius / (111_320 * max(0.01, cos(center.lat * .pi / 180)))
        return (LatLon(lat: max(-90, center.lat - dLat), lon: max(-180, center.lon - dLon)),
                LatLon(lat: min(90, center.lat + dLat), lon: min(180, center.lon + dLon)))
    }

    /// Platforms grouped into stations, only those within `radius`, nearest first.
    static func within(_ stops: [MapStop], of here: LatLon, radius: Double, limit: Int) -> [NearbyStop] {
        // Platforms a little outside still belong to a station whose main platform is inside.
        let candidates = stops.filter { $0.coordinate.isValidCoordinate && $0.coordinate.distance(to: here) <= radius + StopGrouping.mergeRadius }
            .sorted { $0.coordinate.distance(to: here) < $1.coordinate.distance(to: here) }
        // Grouping keeps at most `maxStations`, the most important first: only the nearest platforms go in,
        // so a small stop next door is never dropped for a big station further away.
        let stations = MapStation.group(Array(candidates.prefix(MapStation.maxStations)), separation: .none)
        return stations
            .map { NearbyStop(stopId: $0.id, name: $0.name, coordinate: $0.coordinate,
                              distance: $0.coordinate.distance(to: here), mainMode: $0.mainMode) }
            .filter { $0.distance <= radius }
            .sorted { $0.distance != $1.distance ? $0.distance < $1.distance : $0.name < $1.name }
            .prefix(limit)
            .map { $0 }
    }

    static func load(at here: LatLon, radius: Int, limit: Int) async throws -> [NearbyStop] {
        let r = Double(clampedRadius(radius))
        // Asked a bit wider, so a station on the edge comes with all its platforms.
        let (lo, hi) = box(around: here, radius: r + StopGrouping.mergeRadius)
        let stops = try await TransitousClient.shared.mapStops(min: lo, max: hi, zoom: zoom)
        return within(stops, of: here, radius: r, limit: clampedLimit(limit))
    }
}

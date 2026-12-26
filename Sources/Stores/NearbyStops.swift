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
        let dLat: Double = radius / 110_540
        let cosLat: Double = max(0.01, cos(center.lat * Double.pi / 180))
        let dLon: Double = radius / (111_320 * cosLat)
        return (LatLon(lat: max(-90, center.lat - dLat), lon: max(-180, center.lon - dLon)),
                LatLon(lat: min(90, center.lat + dLat), lon: min(180, center.lon + dLon)))
    }

    /// Platforms grouped into stations, only those within `radius`, nearest first.
    static func within(_ stops: [MapStop], of here: LatLon, radius: Double, limit: Int) -> [NearbyStop] {
        // Platforms a little outside still belong to a station whose main platform is inside.
        let reach: Double = radius + StopGrouping.mergeRadius
        var candidates: [(stop: MapStop, distance: Double)] = []
        for s in stops where s.coordinate.isValidCoordinate {
            let d: Double = s.coordinate.distance(to: here)
            if d <= reach { candidates.append((s, d)) }
        }
        candidates.sort { $0.distance < $1.distance }
        // Grouping keeps at most `maxStations`, the most important first: only the nearest platforms go in,
        // so a small stop next door is never dropped for a big station further away.
        let nearest: [MapStop] = candidates.prefix(MapStation.maxStations).map { $0.stop }
        let stations: [MapStation] = MapStation.group(nearest, separation: .none)
        var result: [NearbyStop] = []
        for station in stations {
            let d: Double = station.coordinate.distance(to: here)
            guard d <= radius else { continue }
            result.append(NearbyStop(stopId: station.id, name: station.name, coordinate: station.coordinate,
                                     distance: d, mainMode: station.mainMode))
        }
        result.sort { a, b in a.distance != b.distance ? a.distance < b.distance : a.name < b.name }
        return Array(result.prefix(limit))
    }

    static func load(at here: LatLon, radius: Int, limit: Int) async throws -> [NearbyStop] {
        let r = Double(clampedRadius(radius))
        // Asked a bit wider, so a station on the edge comes with all its platforms.
        let (lo, hi) = box(around: here, radius: r + StopGrouping.mergeRadius)
        let stops = try await TransitousClient.shared.mapStops(min: lo, max: hi, zoom: zoom)
        return within(stops, of: here, radius: r, limit: clampedLimit(limit))
    }
}

/// The board may be refreshed by a timer or by hand while the previous reply is still being grouped.
@MainActor
final class BoardRefresh {
    private(set) var current = UUID()

    func begin() -> UUID {
        current = UUID()
        return current
    }

    func accepts(_ request: UUID) -> Bool {
        current == request && !Task.isCancelled
    }

    func result<T: Sendable>(for request: UUID, _ work: () async -> T) async -> T? {
        guard accepts(request) else { return nil }
        let value = await work()
        return accepts(request) ? value : nil
    }
}

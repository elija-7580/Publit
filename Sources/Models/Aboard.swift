// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// "I'm already on board" (Nearby): the trams, buses and trains around you right now, nearest
/// first, so you can pick the one you sit in and plan on from it without first finding its stop
/// and departure. Positions are the same estimates as on the live map (the map's live vehicles).
enum Aboard {
    /// Vehicles farther away than this are not the one you sit in (GPS and estimated positions both drift).
    static let radius = 400.0
    static let maxShown = 8

    struct Candidate: Identifiable, Hashable, Sendable {
        let vehicle: LiveVehicle
        /// Straight-line distance from you.
        let meters: Double
        var id: String { vehicle.id }
    }

    /// A box of `meters` around `here`, for the map request.
    static func box(around here: LatLon, meters: Double) -> (min: LatLon, max: LatLon) {
        let dLat = meters / 111_000
        let dLon = meters / (111_000 * max(0.1, cos(here.lat * .pi / 180)))
        return (LatLon(lat: here.lat - dLat, lon: here.lon - dLon), LatLon(lat: here.lat + dLat, lon: here.lon + dLon))
    }

    /// The vehicles within `radius` of `here` at `t`, nearest first, at most `maxShown`.
    static func candidates(_ tracks: [VehicleTrack], here: LatLon, at t: Date, radius: Double = radius) -> [Candidate] {
        candidates(vehicles: tracks.compactMap { $0.vehicle(at: t) }, here: here, radius: radius)
    }

    /// The given vehicles within `radius` of `here`, nearest first, at most `maxShown`.
    static func candidates(vehicles: [LiveVehicle], here: LatLon, radius: Double = radius) -> [Candidate] {
        let list = vehicles.compactMap { v -> Candidate? in
            let d = here.distance(to: v.coordinate)
            return d <= radius ? Candidate(vehicle: v, meters: d) : nil
        }
        return Array(list.sorted { $0.meters != $1.meters ? $0.meters < $1.meters : $0.id < $1.id }.prefix(maxShown))
    }

    /// Asks the map for the live vehicles around `here` now. A failed call throws; the caller shows it. A vehicle the map
    /// gave no feed and vehicle id for cannot be opened (`LiveVehicle.rideId`), so it is not offered.
    static func load(here: LatLon) async throws -> [Candidate] {
        let (lo, hi) = box(around: here, meters: radius * 1.5)
        let vehicles = try await TransitousClient.shared.mapTrips(min: lo, max: hi)
        return candidates(vehicles: vehicles.filter { $0.rideId != nil }, here: here)
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import MapKit

/// Asks Apple Maps for car travel times on the stretch a bus drives (#238): once with the traffic
/// expected when the bus leaves, once for the quiet night. Only for the bus legs `RoadTraffic` picks
/// (no live times, a change after them, leaving within two hours), at most three per route, each
/// remembered for ten minutes: two requests per bus leg. Nothing when the setting is off.
enum RoadTrafficProvider {
    /// Fetches what is missing for this route; true when a new reading arrived (posts `RoadTrafficStore.changed`).
    @discardableResult
    static func load(_ it: Itinerary, now: Date = .now, store: RoadTrafficStore = .shared) async -> Bool {
        guard RoadTraffic.isEnabled else { return false }
        var got = false
        for leg in RoadTraffic.legsToCheck(it, at: now) where store.needsReading(leg, at: now) {
            guard !Task.isCancelled else { break }
            guard let reading = await reading(for: leg, now: now) else { continue }
            store.set(reading, for: leg)
            got = true
        }
        if got { NotificationCenter.default.post(name: RoadTrafficStore.changed, object: nil) }
        return got
    }

    private static func reading(for leg: Leg, now: Date) async -> RoadTraffic.Reading? {
        let tz = leg.from.tz.flatMap(TimeZone.init(identifier:)) ?? .current
        let departure = max(now, leg.scheduledStartTime)
        guard let busy = await eta(leg, departure: departure),
              let quiet = await eta(leg, departure: RoadTraffic.quietTime(after: departure, timeZone: tz)) else { return nil }
        return RoadTraffic.Reading(trafficSeconds: busy.expectedTravelTime, quietSeconds: quiet.expectedTravelTime,
                                   routeMeters: busy.distance, measuredAt: now)
    }

    private static func eta(_ leg: Leg, departure: Date) async -> MKDirections.ETAResponse? {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: leg.from.coordinate.clCoordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: leg.to.coordinate.clCoordinate))
        request.transportType = .automobile
        request.departureDate = departure
        // Throttled, offline or no road between the stops: no reading, no extra risk.
        return try? await MKDirections(request: request).calculateETA()
    }
}

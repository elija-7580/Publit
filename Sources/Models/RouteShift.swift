// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// The same connection at another time (wish #45): a route, often built leg by leg, keeps its
/// lines and its places to change, and only moves to an earlier or later departure. Each ride is
/// searched on its own, from where the one before it arrives, and only the same line counts.
enum RouteShift {
    enum Direction: Sendable { case earlier, later }

    /// One search: from, to, time, arrive by. Returns the routes found (the app asks the server).
    typealias Search = @Sendable (_ from: Place, _ to: Place, _ time: Date, _ arriveBy: Bool) async throws -> [Itinerary]

    /// Moving works for routes of rides and walks: a bike, car or rental part has no "same ride".
    static func canShift(_ route: Itinerary) -> Bool {
        !route.transitLegs.isEmpty && route.legs.allSatisfy { $0.isTransit || $0.mode == "WALK" }
    }

    /// The same ride: same mode and line, boarded and left at the same stops.
    static func sameRide(_ a: Leg, _ b: Leg) -> Bool {
        guard a.mode == b.mode else { return false }
        let line: Bool
        if let x = a.routeId, let y = b.routeId, !x.isEmpty, !y.isEmpty {
            line = x == y || TransitLabels.identity(a.lineName) == TransitLabels.identity(b.lineName)
        } else {
            line = TransitLabels.identity(a.lineName) == TransitLabels.identity(b.lineName)
        }
        return line && RouteBuilder.samePlace(a.from, b.from) && RouteBuilder.samePlace(a.to, b.to)
    }

    /// The found routes that ride only `ride`'s line between its stops, earliest departure first.
    static func matches(_ found: [Itinerary], like ride: Leg) -> [Itinerary] {
        found.filter { way in
            let rides = way.transitLegs
            return rides.count == 1 && sameRide(rides[0], ride)
        }
        .sorted { ($0.transitLegs[0].startTime, $0.endTime) < ($1.transitLegs[0].startTime, $1.endTime) }
    }

    /// The pieces to search: one per ride, from where the ride before arrives (the start for the
    /// first) to where this ride is left (the destination for the last).
    static func sections(of route: Itinerary) -> [(from: Place, to: Place, ride: Leg)] {
        let rides = route.transitLegs
        guard let start = route.legs.first?.from, let end = route.legs.last?.to else { return [] }
        return rides.enumerated().map { i, ride in
            (from: i == 0 ? start : rides[i - 1].to, to: i == rides.count - 1 ? end : ride.to, ride: ride)
        }
    }

    /// The route one departure earlier or later, or nil when the same lines cannot be found then.
    static func shift(_ route: Itinerary, _ direction: Direction, search: Search) async throws -> Itinerary? {
        guard canShift(route) else { return nil }
        let parts = sections(of: route)
        guard let first = parts.first else { return nil }
        var found: [Itinerary] = []
        // The first ride sets the new time: the next one after it, or the last one before it.
        switch direction {
        case .later:
            var time = route.startTime.addingTimeInterval(60)
            for _ in 0..<3 {
                let list = matches(try await search(first.from, first.to, time, false), like: first.ride)
                if let next = list.first(where: { $0.transitLegs[0].startTime > first.ride.startTime }) {
                    found.append(next)
                    break
                }
                // The line was not among the routes found: look a little later.
                guard let last = list.last?.startTime, last > time else { time = time.addingTimeInterval(20 * 60); continue }
                time = last.addingTimeInterval(60)
            }
        case .earlier:
            let sectionEnd = parts.count == 1 ? route.endTime : first.ride.endTime
            var time = sectionEnd.addingTimeInterval(-60)
            for _ in 0..<3 {
                let list = matches(try await search(first.from, first.to, time, true), like: first.ride)
                if let previous = list.last(where: { $0.transitLegs[0].startTime < first.ride.startTime }) {
                    found.append(previous)
                    break
                }
                time = time.addingTimeInterval(-20 * 60)
            }
        }
        guard var arrival = found.first?.endTime else { return nil }
        // Each further ride: the first one of the same line that can still be reached.
        for part in parts.dropFirst() {
            let list = matches(try await search(part.from, part.to, arrival, false), like: part.ride)
            guard let next = list.first(where: { $0.startTime >= arrival }) else { return nil }
            found.append(next)
            arrival = next.endTime
        }
        return RouteBuilder.chain(found)
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// Late trains in a route search. The router plans on the timetable, with live times where it has them.
/// So a train whose timetable departure
/// has passed is missing from a "now" search although it is late and still leaves, and every refresh
/// first showed the routes without their delay until the live times came in again (feedback 27 Nov 2026:
/// "the train is late, the app shows it on time, then it is gone").
enum LateTrains {
    /// How far back a search looks for trains that are late enough to still be caught.
    static let lookback: TimeInterval = 30 * 60

    /// The first ride leaves at least a minute after its timetable time.
    static func isLate(_ it: Itinerary) -> Bool {
        guard let first = it.firstTransitLeg else { return false }
        return first.startTime.timeIntervalSince(first.scheduledStartTime) >= 60
    }

    /// Out of a search from `lookback` before `base`, with live times applied: the routes whose first
    /// ride was due before `base` but is late enough that the route has not left yet. Routes already
    /// listed (`known` ride keys) are left out.
    static func stillReachable(_ found: [Itinerary], base: Date, now: Date, known: Set<String>) -> [Itinerary] {
        var seen = known
        return found.filter { it in
            guard let first = it.firstTransitLeg, first.scheduledStartTime < base,
                  isLate(it), !it.isCancelled, it.startTime >= now, it.startTime >= base.addingTimeInterval(-60) else { return false }
            return seen.insert(it.rideKey).inserted
        }
    }

    /// Routes from a search started `lookback` before `base` that may be late enough to catch: first
    /// ride due before `base`, not yet on the list.
    static func candidates(_ found: [Itinerary], base: Date, known: Set<String>) -> [Itinerary] {
        found.filter { it in
            guard let first = it.firstTransitLeg else { return false }
            return first.scheduledStartTime < base && !known.contains(it.rideKey)
        }
    }
}

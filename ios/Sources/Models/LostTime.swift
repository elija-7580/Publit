// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// "Lost time" (#321): how much time the user's own trips lost to delays, kept on the device only.
///
/// For every saved trip that is over, the arrival at the destination as planned is compared with the
/// last real-time arrival the app knew. A trip that arrived less than a minute late counts as on time;
/// arriving early never takes time off. Entries stay when the trip itself is deleted, so the totals
/// do not shrink when the list of past trips is tidied up. Nothing of this leaves the phone.
enum LostTime {
    static let fileName = "lost-time.json"
    /// Under a minute late is on time.
    static let onTimeLimit: TimeInterval = 60
    /// Old entries beyond this are dropped (oldest first); about ten trips a day for a year.
    static let maxEntries = 4000

    /// One finished trip.
    struct Entry: Codable, Equatable, Sendable, Identifiable {
        /// The saved trip's ID.
        var id: String
        var title: String
        /// Arrival at the destination as planned when the trip was saved.
        var plannedArrival: Date
        /// Last known real-time arrival.
        var actualArrival: Date
        /// The last ride (the one that arrived late), for "per line".
        var ride: Ride?

        /// Seconds lost: 0 when under a minute late or early.
        var lostSeconds: TimeInterval { LostTime.lost(planned: plannedArrival, actual: actualArrival) }
        var isDelayed: Bool { lostSeconds > 0 }
    }

    /// What is kept of a ride: just enough to name and colour its line like everywhere else.
    struct Ride: Codable, Equatable, Sendable, RouteStyled {
        var mode: String
        var routeColor: String?
        var routeTextColor: String?
        var routeShortName: String?
        var displayName: String?
        var routeLongName: String?
        var routeId: String?
        var tripShortName: String?
        var agency: String?
        var trip: String?
        var brandAgency: String? { agency }
        var brandTripId: String? { trip }

        init(_ leg: Leg) {
            mode = leg.mode; routeColor = leg.routeColor; routeTextColor = leg.routeTextColor
            routeShortName = leg.routeShortName; displayName = leg.displayName; routeLongName = leg.routeLongName
            routeId = leg.routeId; tripShortName = leg.tripShortName; agency = leg.agencyName; trip = leg.tripId
        }
    }

    static func lost(planned: Date, actual: Date) -> TimeInterval {
        let late = actual.timeIntervalSince(planned)
        return late < onTimeLimit ? 0 : late
    }

    /// Delay of the last ride at its arrival (0 without real-time data).
    static func arrivalDelay(_ it: Itinerary) -> TimeInterval {
        guard let last = it.transitLegs.last, last.realTime else { return 0 }
        return last.endTime.timeIntervalSince(last.scheduledEndTime)
    }

    /// Arrival at the destination by the timetable: the route's end without the last ride's delay.
    static func scheduledArrival(_ it: Itinerary) -> Date {
        it.endTime.addingTimeInterval(-arrivalDelay(it))
    }

    /// The entry for a trip that is over, or nil: not arrived yet, a walk only, no real-time data
    /// (nothing measured), or the last ride cancelled without a new connection.
    static func entry(for trip: SavedTrip, now: Date = .now) -> Entry? {
        let it = trip.itinerary
        guard it.endTime < now, let last = it.transitLegs.last, it.hasRealtime, last.cancelled != true else { return nil }
        return Entry(id: trip.id, title: trip.title,
                     plannedArrival: trip.plannedArrival ?? scheduledArrival(it),
                     actualArrival: it.endTime, ride: Ride(last))
    }

    /// Adds or refreshes the entries of trips that are over. Returns nil when nothing changed.
    static func merged(_ entries: [Entry], with trips: [SavedTrip], now: Date = .now) -> [Entry]? {
        var result = entries
        var index = Dictionary(result.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        var changed = false
        for trip in trips {
            guard let e = entry(for: trip, now: now) else { continue }
            if let i = index[e.id] {
                if result[i] != e { result[i] = e; changed = true }
            } else {
                index[e.id] = result.count
                result.append(e)
                changed = true
            }
        }
        guard changed else { return nil }
        result.sort { $0.plannedArrival < $1.plannedArrival }
        if result.count > maxEntries { result.removeFirst(result.count - maxEntries) }
        return result
    }

    /// Lost time of one line.
    struct LineTotal: Equatable, Sendable {
        var line: String
        /// One of its rides, for the badge.
        var ride: Ride
        var lostSeconds: TimeInterval
        var delayedTrips: Int
    }

    /// The numbers on the card.
    struct Summary: Equatable, Sendable {
        var month: TimeInterval = 0
        var year: TimeInterval = 0
        var total: TimeInterval = 0
        /// Trips with a measured arrival.
        var trips = 0
        var delayedTrips = 0
        var worst: Entry?
        /// Lines with lost time, most first.
        var lines: [LineTotal] = []

        var isEmpty: Bool { trips == 0 }
    }

    static func summary(_ entries: [Entry], now: Date = .now, calendar: Calendar = .current) -> Summary {
        var s = Summary()
        var perLine: [String: LineTotal] = [:]
        for e in entries {
            s.trips += 1
            let lost = e.lostSeconds
            guard lost > 0 else { continue }
            s.delayedTrips += 1
            s.total += lost
            if calendar.isDate(e.plannedArrival, equalTo: now, toGranularity: .year) {
                s.year += lost
                if calendar.isDate(e.plannedArrival, equalTo: now, toGranularity: .month) { s.month += lost }
            }
            if s.worst.map({ lost > $0.lostSeconds }) ?? true { s.worst = e }
            if let ride = e.ride {
                let line = "\(ride.mode)|\(ride.lineName)"
                var t = perLine[line] ?? LineTotal(line: ride.lineName, ride: ride, lostSeconds: 0, delayedTrips: 0)
                t.lostSeconds += lost
                t.delayedTrips += 1
                perLine[line] = t
            }
        }
        s.lines = perLine.values.sorted { $0.lostSeconds != $1.lostSeconds ? $0.lostSeconds > $1.lostSeconds : $0.line < $1.line }
        return s
    }

    /// "0 min", "47 min", "3 h 5 min".
    static func format(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return minutes == 0 ? L10n.f("%lld min", 0) : Fmt.duration(seconds: Int(seconds))
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// You caught another run of the same line than planned: an earlier U-Bahn because you were quick,
/// or a later one because you missed yours. Seen from the location fixes of a started trip: they
/// move along the ride's line faster than walking, from the boarding stop on, at a time the planned
/// run cannot be there. When the run you are on must have left the boarding stop is worked out from
/// where you are and the planned travel times; the departure of the same line closest to that time is
/// your run (`RunSwitchWatch` loads it and the live trip follows it, with the rest planned again
/// from where it gets off).
///
/// Underground there are no fixes: the sighting comes once you are back above ground, from the last
/// fix before the tunnel and the first one after it. Pure logic; the search and the alert sit on top.
enum RunSwitch {
    enum Kind: String, Equatable, Sendable { case earlier, later }

    struct Sighting: Equatable, Sendable {
        /// The ride (leg index) you are on another run of.
        let legIndex: Int
        let kind: Kind
        /// When the run you are on left the boarding stop (estimated).
        let leftBoarding: Date
        /// The fix it was seen at.
        let at: Date
        let point: LatLon
    }

    // MARK: Thresholds

    /// Fixes kept for a sighting: the last 15 minutes (a U-Bahn ride without any fix in between).
    static let window: TimeInterval = 15 * 60
    /// The newest fix must be this fresh.
    static let maxAge: TimeInterval = 90
    /// On the line: closer than this (or 1.5 × the accuracy).
    static let onLineMetres: Double = 150
    /// This far along the line from the boarding stop: you have left it.
    static let leftStopMetres: Double = 400
    /// Ridden at least this far along the line, faster than walking and not faster than a train.
    static let minRiddenMetres: Double = 400
    static let ridingSpeed: Double = 3
    static let maxSpeed: Double = 90
    static let minSpan: TimeInterval = 30
    /// Your run left at least this much earlier or later than the planned one, by the estimate.
    static let minGap: TimeInterval = 90
    /// The departure taken for your run is at most this far from the estimate.
    static let maxGap: TimeInterval = 4 * 60
    /// An upcoming ride is looked at this long before it leaves.
    static let lookAhead: TimeInterval = 40 * 60
    /// A ride is looked at for a later run until this long after its planned arrival.
    static let laterFor: TimeInterval = 30 * 60

    // MARK: Which ride

    /// The rides that may be on another run now: the one under way by the plan, and the next one
    /// (leaving within `lookAhead`) once the one under way has arrived by the plan.
    static func ridesToCheck(_ it: Itinerary, at now: Date) -> [Int] {
        var out: [Int] = []
        let rides = it.legs.indices.filter { it.legs[$0].isTransit }
        // A ride missed and taken much later is still looked at for half an hour after its planned
        // arrival, as long as the next ride has not left.
        let missed = rides.last { i in
            let leg = it.legs[i]
            let next = rides.first { $0 > i }.map { it.legs[$0].startTime }
            return leg.startTime <= now && leg.endTime.addingTimeInterval(laterFor) >= now && next.map { $0 > now } ?? true
        }
        let active = RideCheck.activeRide(it, at: now) ?? missed
        if let active { out.append(active) }
        if active.map({ it.legs[$0].endTime <= now }) ?? true,
           let next = it.legs.indices.first(where: { i in
               let leg = it.legs[i]
               return leg.isTransit && i != active && leg.startTime > now && leg.startTime <= now.addingTimeInterval(lookAhead)
           }) {
            out.append(next)
        }
        return out
    }

    // MARK: Seen on another run?

    /// On another run of `leg` than the planned one, from the fixes; nil when not (or not sure).
    static func sighting(_ track: [RideCheck.Fix], leg: Leg, legIndex: Int, now: Date) -> Sighting? {
        let ride = RideCheck.Ride(leg: leg)
        let line = ride.line
        guard ride.stops.count >= 2, line.count >= 2 else { return nil }
        let good = RideCheck.usable(track, now: now).filter { now.timeIntervalSince($0.at) <= window }
        guard let last = good.last, now.timeIntervalSince(last.at) <= maxAge else { return nil }
        func along(_ f: RideCheck.Fix) -> Double? {
            guard let p = PathGeometry.locate(f.point, on: line), p.offset <= max(onLineMetres, 1.5 * f.accuracy) else { return nil }
            return p.along
        }
        guard let here = along(last) else { return nil }
        let board = PathGeometry.locate(ride.stops[0].coordinate, on: line)?.along ?? 0
        let exit = PathGeometry.locate(ride.stops[ride.stops.count - 1].coordinate, on: line)?.along ?? PathGeometry.length(line)
        guard here - board >= leftStopMetres, here <= exit + onLineMetres else { return nil }
        // Ridden there: an earlier fix further back on the line, faster than walking.
        let rode = good.dropLast().contains { f in
            guard let a = along(f) else { return false }
            let seconds = last.at.timeIntervalSince(f.at), metres = here - a
            guard seconds >= minSpan, metres >= minRiddenMetres else { return false }
            let speed = metres / seconds
            return speed >= ridingSpeed && speed <= maxSpeed
        }
        guard rode, let elapsed = travelTime(to: here, ride: ride, line: line) else { return nil }
        let left = last.at.addingTimeInterval(-elapsed)
        let gap = left.timeIntervalSince(leg.startTime)
        // The planned run has not left yet, or left clearly earlier or later than yours.
        let notLeftYet = last.at < leg.startTime.addingTimeInterval(-30)
        guard notLeftYet || abs(gap) >= minGap else { return nil }
        return Sighting(legIndex: legIndex, kind: notLeftYet || gap < 0 ? .earlier : .later,
                        leftBoarding: left, at: last.at, point: last.point)
    }

    /// Seconds from leaving the first stop until `along` metres along the line, by the ride's (live)
    /// stop times; nil without times.
    static func travelTime(to along: Double, ride: RideCheck.Ride, line: [LatLon]) -> TimeInterval? {
        guard let start = ride.stops.first.flatMap({ $0.departure ?? $0.arrival }) else { return nil }
        var marks: [(along: Double, arrival: Date, departure: Date)] = []
        var last = 0.0
        for s in ride.stops {
            guard let arrival = s.arrival ?? s.departure, let departure = s.departure ?? s.arrival else { continue }
            last = max(last, PathGeometry.locate(s.coordinate, on: line)?.along ?? last)
            marks.append((last, arrival, departure))
        }
        guard let first = marks.first, let end = marks.last else { return nil }
        if along <= first.along { return 0 }
        if along >= end.along { return max(0, end.arrival.timeIntervalSince(start)) }
        for (a, b) in zip(marks, marks.dropFirst()) where along <= b.along {
            let span = b.along - a.along
            let f = span > 0 ? (along - a.along) / span : 1
            let t = a.departure.addingTimeInterval(f * b.arrival.timeIntervalSince(a.departure))
            return max(0, t.timeIntervalSince(start))
        }
        return nil
    }

    // MARK: Which run

    /// Your run among the departures at the boarding stop: the same line and direction, leaving
    /// closest to when yours left. Nil when the planned run is about as close (it is yours after all)
    /// or none is near enough.
    static func pick(_ departures: [StopTime], for leg: Leg, sighting: Sighting) -> StopTime? {
        let left = sighting.leftBoarding
        var bestGap = TimeInterval.infinity
        var best: StopTime?
        for d in departures where d.tripId != leg.tripId && d.cancelled != true && d.tripCancelled != true
            && sameLine(d, leg) {
            let g = abs(d.departureTime.timeIntervalSince(left))
            if g < bestGap { bestGap = g; best = d }
        }
        // Clearly closer than the planned run: a planned run running late without live times is still yours.
        let planned = abs(leg.startTime.timeIntervalSince(left))
        guard let best, bestGap <= maxGap, bestGap + 60 <= planned, bestGap * 2 <= planned else { return nil }
        // Earlier means earlier than planned, later means later.
        let earlier = best.departureTime < leg.startTime
        return earlier == (sighting.kind == .earlier) ? best : nil
    }

    /// Same route (by id, or by name when the feed has no id) and the same headsign.
    static func sameLine(_ d: StopTime, _ leg: Leg) -> Bool {
        let route: Bool
        if let a = d.routeId, let b = leg.routeId { route = a == b }
        else if let a = d.routeShortName, let b = leg.routeShortName { route = a == b }
        else { return false }
        guard route else { return false }
        guard let h = leg.headsign, !h.isEmpty else { return true }
        return d.headsign == h
    }

    /// The ride of `leg` (same boarding and exit stop) cut out of another run's whole trip.
    static func ride(in trip: Leg, like leg: Leg) -> (leg: Leg, from: Int, to: Int)? {
        let stops = trip.allStops
        guard let b = stops.firstIndex(where: { RouteBuilder.samePlace($0, leg.from) }),
              let e = stops.indices.dropFirst(b + 1).first(where: { RouteBuilder.samePlace(stops[$0], leg.to) }),
              let cut = OnBoardPlan.ride(trip, from: b, to: e) else { return nil }
        return (cut, b, e)
    }

    /// The run's own times put it about where you were seen (within two stops).
    static func confirms(_ ride: Leg, sighting: Sighting) -> Bool {
        let stops = ride.allStops
        guard stops.count >= 2,
              let mine = TripProgress.located(sighting.point, stops: stops, path: ride.legGeometry.coordinates, maxOffset: 300)
        else { return false }
        let byTime = TripProgress.at(sighting.at, stops: stops)
        if case .notStarted = byTime { return false }
        return abs(mine.stopValue(count: stops.count) - byTime.stopValue(count: stops.count)) <= 2
    }

    // MARK: The way on

    /// The way on from where the new run gets off, out of a search from there: the connection as
    /// planned (same next vehicle) unless another one arrives more than two minutes sooner; else
    /// the earliest. Ways that start before the run arrives, or ride on with the same vehicle, are no choice.
    static func rest(_ found: [Itinerary], after ride: Leg, original it: Itinerary, index: Int) -> Itinerary? {
        let usable = found.filter { way in
            RouteBuilder.fits(way, after: [ride]) && !way.legs.contains { $0.isTransit && $0.tripId != nil && $0.tripId == ride.tripId }
        }
        guard let best = usable.min(by: { ($0.endTime, $0.transfers) < ($1.endTime, $1.transfers) }) else { return nil }
        let planned = it.legs.indices.contains(index + 1)
            ? it.legs[(index + 1)...].first(where: \.isTransit)?.tripId : nil
        if let planned,
           let same = usable.filter({ $0.legs.first(where: \.isTransit)?.tripId == planned }).min(by: { $0.endTime < $1.endTime }),
           same.endTime <= best.endTime.addingTimeInterval(120) {
            return same
        }
        return best
    }

    // MARK: Texts

    static func title(_ kind: Kind, lineName: String) -> String {
        kind == .earlier ? L10n.f("On an earlier %@", lineName) : L10n.f("On a later %@", lineName)
    }

    static func message(lineName: String, departure: String, arrival: String) -> String {
        L10n.f("Your trip now follows the %1$@ that left at %2$@. Arrival: %3$@.", lineName, departure, arrival)
    }
}

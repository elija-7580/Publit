// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// Optional automatic detection of a ride (#239): when you turn it on, Publit notices that you
/// left a stop in a vehicle and suggests following that ride as a Live Trip, without planning it.
/// Off by default. Everything is worked out on the iPhone: the motion coprocessor's activity, the
/// place you set off from and the departures there at that time. Pure logic; sensors and the
/// departure search sit on top of it.
enum RideDetection {
    static let defaultsKey = "autoRideDetection"

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: defaultsKey) }

    // MARK: Are you riding?

    /// One stretch of the motion coprocessor's activity.
    struct Activity: Equatable, Sendable {
        enum Kind: String, Sendable { case automotive, walking, running, cycling, stationary, unknown }
        let start: Date
        let kind: Kind
        /// 0 low, 1 medium, 2 high (as `CMMotionActivityConfidence`).
        let confidence: Int
    }

    /// In a vehicle at least this long before a ride is suggested (a car stopping at lights is not enough).
    static let minRide: TimeInterval = 90
    /// Only rides that started this recently: after that the moment has passed.
    static let maxAge: TimeInterval = 20 * 60

    /// When the ride started, if the activity says you are in a vehicle now. Stretches are read in
    /// time order; each lasts until the next one starts. Short stands (a stop) do not end the ride,
    /// walking or cycling does. Nil when not riding.
    static func rideStart(_ activities: [Activity], now: Date) -> Date? {
        let sorted = activities.filter { $0.start <= now }.sorted { $0.start < $1.start }
        var start: Date?
        var lastVehicle: Date?
        for (k, a) in sorted.enumerated() {
            let end = k + 1 < sorted.count ? sorted[k + 1].start : now
            switch a.kind {
            case .automotive where a.confidence >= 1:
                if start == nil { start = a.start }
                lastVehicle = end
            case .stationary, .unknown, .automotive:
                // A stand at a stop or a moment of doubt keeps the ride going, for a while.
                if let last = lastVehicle, end.timeIntervalSince(last) > 4 * 60 { start = nil; lastVehicle = nil }
            case .walking, .running, .cycling:
                start = nil; lastVehicle = nil
            }
        }
        guard let start, let lastVehicle, now.timeIntervalSince(lastVehicle) < 4 * 60,
              lastVehicle.timeIntervalSince(start) >= minRide, now.timeIntervalSince(start) <= maxAge else { return nil }
        return start
    }

    // MARK: Which ride?

    /// A departure from near where you set off, with the vehicle's whole trip when it was fetched.
    struct Candidate: Equatable, Sendable {
        let tripId: String
        let lineName: String
        let headsign: String
        let mode: String
        let stopName: String
        let stop: LatLon
        let departure: Date
        /// The vehicle's stops (with live times), for the direction check; empty when not fetched.
        var stops: [Place] = []
        var path: [LatLon] = []
    }

    struct Match: Equatable, Sendable {
        let candidate: Candidate
        /// The stop you boarded at, in `candidate.stops` (0 without stops).
        let boardIndex: Int
        /// Lower is better.
        let score: Double
        /// Your location lies on the line, ahead of the boarding stop: very likely this ride.
        let onLine: Bool
    }

    /// Departures this far from where you set off can be the one you took (a large station).
    static let maxStopDistance = 350.0
    /// Departures this long before or after you set off can be yours (a late bus, a slow start).
    static let maxTimeGap: TimeInterval = 5 * 60

    /// The rides you may be on, most likely first (at most `limit`). With your location now, a ride
    /// whose line you are not on (once you are clearly away from the stop) is left out, and one you
    /// are on ahead of the boarding stop comes first.
    static func matches(_ candidates: [Candidate], setOff: LatLon?, at rideStart: Date, here: LatLon?,
                        now: Date, limit: Int = 3) -> [Match] {
        var best: [String: Match] = [:]
        for c in candidates where !c.tripId.isEmpty && c.mode != "WALK" {
            guard let m = match(c, setOff: setOff, at: rideStart, here: here, now: now) else { continue }
            if let old = best[c.tripId], old.score <= m.score { continue }
            best[c.tripId] = m
        }
        return Array(best.values.sorted { ($0.score, $0.candidate.departure) < ($1.score, $1.candidate.departure) }.prefix(limit))
    }

    /// - Parameter setOff: where you set off (the place you left, from a visit); nil when unknown.
    ///   Without it only a ride whose line you are clearly on counts.
    static func match(_ c: Candidate, setOff: LatLon?, at rideStart: Date, here: LatLon?, now: Date) -> Match? {
        let distance = setOff.map { c.stop.distance(to: $0) } ?? 0
        let gap = c.departure.timeIntervalSince(rideStart)
        guard distance <= maxStopDistance, abs(gap) <= maxTimeGap, c.departure <= now.addingTimeInterval(60) else { return nil }
        var score = abs(gap) / 60 + distance / 100
        let boardIndex = c.stops.indices.min { c.stops[$0].coordinate.distance(to: c.stop) < c.stops[$1].coordinate.distance(to: c.stop) } ?? 0
        var onLine = false
        if setOff == nil {
            guard let here, c.stops.count >= 2, here.distance(to: c.stop) > 400 else { return nil }
        }
        if let here, c.stops.count >= 2, here.distance(to: c.stop) > 400 {
            // Clearly under way: you must be on this line, past the boarding stop, about where the vehicle is.
            guard let mine = TripProgress.located(here, stops: c.stops, path: c.path, maxOffset: 300) else { return nil }
            let value = mine.stopValue(count: c.stops.count)
            guard value > Double(boardIndex) else { return nil }
            let byTime = TripProgress.at(now, stops: c.stops).stopValue(count: c.stops.count)
            guard abs(value - byTime) <= 3 else { return nil }
            onLine = true
            score += abs(value - byTime) - 3
        }
        return Match(candidate: c, boardIndex: boardIndex, score: score, onLine: onLine)
    }

    // MARK: When to ask

    /// Not again for the same vehicle, not more often than this, and never during a started trip.
    static let cooldown: TimeInterval = 15 * 60

    static func shouldSuggest(_ match: Match, lastTripId: String?, lastSuggested: Date?, tripRunning: Bool, now: Date) -> Bool {
        guard !tripRunning else { return false }
        if match.candidate.tripId == lastTripId { return false }
        if let lastSuggested, now.timeIntervalSince(lastSuggested) < cooldown { return false }
        return true
    }

    /// The question in the notification and the card: "On the U3 to Fürstenried West?"
    static func question(_ c: Candidate) -> String {
        L10n.f("On the %@ to %@?", c.lineName, c.headsign)
    }
}

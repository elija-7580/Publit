// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// On board a started trip: is the phone really riding the planned vehicle (#235), and did it ride on
/// past the stop to get off at (#236)? Decided from the last few minutes of location fixes, laid onto
/// the ride's line and compared with where the planned vehicle should be by its live stop times
/// (Transitous passes on no GPS positions of vehicles, see `VehiclePositionSource`).
///
/// It stays quiet whenever it cannot be sure: too few or too inaccurate fixes (a station, a tunnel),
/// a gap in them, standing or walking, or a position between "on the line" and "clearly away from it"
/// (a line running parallel a street away). Pure logic: the alert and the screen come on top of it.
enum RideCheck {
    struct Fix: Equatable, Sendable {
        let at: Date
        let point: LatLon
        /// Horizontal accuracy in metres (negative: no position).
        let accuracy: Double
    }

    enum Verdict: Equatable, Sendable {
        /// Not enough reliable data to say anything.
        case unsure
        /// Riding along the line, as planned.
        case onRide
        /// Moving like a vehicle, but clearly away from the line: another line.
        case offRoute
        /// On the line, but going the other way.
        case wrongDirection
        /// On the line and going the right way, but far from where the planned run is (an earlier or later one).
        case otherVehicle
        /// Rode on past the stop to get off at; `stops`: stops of the vehicle passed after it (0 when not known).
        case pastExit(stops: Int)

        /// Probably not on the planned vehicle.
        var isMismatch: Bool {
            switch self {
            case .offRoute, .wrongDirection, .otherVehicle: return true
            case .unsure, .onRide, .pastExit: return false
            }
        }

        /// Something to tell: a mismatch or riding past the stop.
        var needsNotice: Bool {
            if case .pastExit = self { return true }
            return isMismatch
        }

        /// Short name for remembering which alerts went out.
        var kind: String {
            switch self {
            case .unsure: return "unsure"
            case .onRide: return "onRide"
            case .offRoute, .wrongDirection, .otherVehicle: return "mismatch"
            case .pastExit: return "pastExit"
            }
        }
    }

    /// The ride being checked.
    struct Ride: Sendable {
        /// From the stop you board at to the one you get off at, with live times.
        let stops: [Place]
        /// The ride's shape; empty: straight lines between the stops.
        let path: [LatLon]
        /// Live stop times: only then is the planned vehicle's position good enough to compare with.
        let realTime: Bool
        /// The vehicle's stops after the one you get off at, when its whole trip is known.
        var after: [Place] = []

        init(stops: [Place], path: [LatLon], realTime: Bool, after: [Place] = []) {
            self.stops = stops
            self.path = path
            self.realTime = realTime
            self.after = after
        }

        init(leg: Leg, after: [Place] = []) {
            self.init(stops: leg.allStops, path: leg.legGeometry.coordinates, realTime: leg.realTime, after: after)
        }

        var line: [LatLon] { path.count >= 2 ? path : stops.map(\.coordinate) }
    }

    // MARK: Thresholds

    /// Fixes less accurate than this are left out (inside a station, in a tunnel, a cell-tower fix).
    static let maxAccuracy: Double = 100
    /// The fixes a verdict looks at: the last four minutes.
    static let window: TimeInterval = 240
    /// The newest fix must be this fresh; older means a gap (tunnel, no signal): nothing is said.
    static let maxAge: TimeInterval = 90
    /// At least this many fixes over at least this long.
    static let minFixes = 4
    static let minSpan: TimeInterval = 60
    /// Faster than a brisk walk (metres per second, straight line over the window): riding something.
    static let ridingSpeed: Double = 3
    /// Further from the line than this (or twice the accuracy) at every fix: off the route.
    static let offRouteMetres: Double = 300
    /// Closer than this (or 1.5 × the accuracy) at every fix: on the line.
    static let onLineMetres: Double = 150
    /// Back along the line by this much: the wrong way.
    static let backwardsMetres: Double = 300
    /// This far along the line from the planned vehicle at every fix: another vehicle.
    static let otherVehicleMetres: Double = 1_500
    /// Seen this close to the exit stop before riding past it.
    static let nearExitMetres: Double = 250
    /// This far beyond the exit stop: past it.
    static let pastExitMetres: Double = 400
    /// Moving away from the exit stop at least this fast: still on the vehicle, not walking off.
    static let leaveSpeed: Double = 4
    /// Riding past a stop follows the line: away from the stops after it by at most this.
    static let afterLineMetres: Double = 300
    /// Without the stops after the exit: the way on must keep roughly the ride's direction.
    static let maxTurnDegrees: Double = 60
    /// A mismatch must hold this long before it is told (one odd stretch is no reason to alarm).
    static let holdSeconds: TimeInterval = 20

    // MARK: Verdict

    /// The fixes to use: accurate ones, not from the future, oldest first.
    static func usable(_ track: [Fix], now: Date) -> [Fix] {
        track.filter { $0.accuracy >= 0 && $0.accuracy <= maxAccuracy && $0.at <= now.addingTimeInterval(1) }
            .sorted { $0.at < $1.at }
    }

    static func verdict(_ track: [Fix], ride: Ride, now: Date) -> Verdict {
        let good = usable(track, now: now)
        let line = ride.line
        guard ride.stops.count >= 2, line.count >= 2, let last = good.last,
              now.timeIntervalSince(last.at) <= maxAge else { return .unsure }
        if let passed = pastExit(good, ride: ride) { return .pastExit(stops: passed) }

        let recent = good.filter { last.at.timeIntervalSince($0.at) <= window }
        guard recent.count >= minFixes, let first = recent.first else { return .unsure }
        let span = last.at.timeIntervalSince(first.at)
        guard span >= minSpan, first.point.distance(to: last.point) / span >= ridingSpeed else { return .unsure }

        let located = recent.compactMap { fix in PathGeometry.locate(fix.point, on: line).map { (fix: fix, on: $0) } }
        guard located.count == recent.count else { return .unsure }
        if located.allSatisfy({ $0.on.offset > max(offRouteMetres, 2 * $0.fix.accuracy) }) { return .offRoute }
        guard located.allSatisfy({ $0.on.offset <= max(onLineMetres, 1.5 * $0.fix.accuracy) }) else { return .unsure }

        let along = located.map(\.on.along)
        let moved = along[along.count - 1] - along[0]
        if moved <= -backwardsMetres, mostlyFalling(along) { return .wrongDirection }
        guard moved > 0 else { return .unsure }
        if ride.realTime, located.allSatisfy({ farFromPlanned($0.fix, along: $0.on.along, ride: ride, line: line) }) {
            return .otherVehicle
        }
        return .onRide
    }

    /// At least two thirds of the steps go back along the line (GPS noise makes some go forward).
    private static func mostlyFalling(_ along: [Double]) -> Bool {
        let steps = zip(along, along.dropFirst()).map { $1 - $0 }
        guard !steps.isEmpty else { return false }
        return Double(steps.filter { $0 < 0 }.count) >= Double(steps.count) * 2 / 3
    }

    /// Where along the line the planned vehicle is at `at`, by its (live) stop times.
    static func plannedAlong(at: Date, ride: Ride, line: [LatLon]) -> Double? {
        let progress = TripProgress.at(at, stops: ride.stops)
        switch progress {
        case .notStarted:
            return PathGeometry.locate(ride.stops[0].coordinate, on: line)?.along
        case .finished:
            return PathGeometry.locate(ride.stops[ride.stops.count - 1].coordinate, on: line)?.along
        case .atStop, .between:
            return TripProgress.position(progress, stops: ride.stops, path: ride.path)
                .flatMap { PathGeometry.locate($0, on: line)?.along }
        }
    }

    private static func farFromPlanned(_ fix: Fix, along: Double, ride: Ride, line: [LatLon]) -> Bool {
        guard let planned = plannedAlong(at: fix.at, ride: ride, line: line) else { return false }
        return abs(along - planned) >= otherVehicleMetres
    }

    // MARK: Past the exit (#236)

    /// Stops passed after the exit when the phone rode on past it; nil when it did not.
    static func pastExit(_ good: [Fix], ride: Ride) -> Int? {
        guard let exit = ride.stops.last?.coordinate,
              let reached = good.lastIndex(where: { $0.point.distance(to: exit) <= max(nearExitMetres, $0.accuracy) }),
              reached + 2 < good.count else { return nil }
        let at = good[reached], later = Array(good[(reached + 1)...])
        guard let last = later.last else { return nil }
        let away = last.point.distance(to: exit)
        guard away >= max(pastExitMetres, 2 * last.accuracy) else { return nil }
        // Still moving away like a vehicle (not walking off), and getting further all the time.
        let seconds = last.at.timeIntervalSince(at.at)
        guard seconds > 0, (away - at.point.distance(to: exit)) / seconds >= leaveSpeed else { return nil }
        let distances = later.map { $0.point.distance(to: exit) }
        guard zip(distances, distances.dropFirst()).allSatisfy({ $1 >= $0 - 2 * maxAccuracy }) else { return nil }

        if !ride.after.isEmpty {
            // Along the vehicle's way on: near the line through the stops after the exit.
            let onward = [exit] + ride.after.map(\.coordinate)
            guard let me = PathGeometry.locate(last.point, on: onward),
                  me.offset <= max(afterLineMetres, 2 * last.accuracy) else { return nil }
            var walked = 0.0, passed = 0
            for (a, b) in zip(onward, onward.dropFirst()) {
                walked += a.distance(to: b)
                if me.along >= walked - 60 { passed += 1 } else { break }
            }
            return passed
        }
        // Only the ride is known: the way on keeps its direction (not off round a corner, in a car).
        let line = ride.line
        let length = PathGeometry.length(line)
        guard let before = PathGeometry.point(at: max(0, length - 300), on: line), before.distance(to: exit) > 20 else { return 0 }
        let turn = PathGeometry.turn(from: PathGeometry.bearing(before, exit), to: PathGeometry.bearing(exit, last.point))
        return abs(turn) <= maxTurnDegrees ? 0 : nil
    }

    // MARK: Which ride, and how long a verdict held

    /// The ride being travelled now: from shortly before its departure until after its arrival, and not
    /// once the next ride is about to leave.
    static func activeRide(_ itinerary: Itinerary, at now: Date) -> Int? {
        let rides = itinerary.legs.indices.filter { itinerary.legs[$0].isTransit }
        for (n, i) in rides.enumerated() {
            let leg = itinerary.legs[i]
            guard now >= leg.startTime.addingTimeInterval(-180), now <= leg.endTime.addingTimeInterval(600) else { continue }
            if n + 1 < rides.count, now >= itinerary.legs[rides[n + 1]].startTime.addingTimeInterval(-60) { continue }
            return i
        }
        return nil
    }

    /// Identifies one ride of a trip, for remembering its alerts and a "this is my vehicle".
    static func key(_ leg: Leg) -> String {
        "\(leg.tripId ?? leg.lineName)|\(Int64(leg.scheduledStartTime.timeIntervalSince1970))|\(leg.to.stationId)"
    }

    /// A verdict and since when it holds.
    struct Streak: Equatable, Sendable {
        let verdict: Verdict
        let since: Date
    }

    /// The streak after a new verdict, and whether it has held long enough to tell.
    static func hold(_ streak: Streak?, _ verdict: Verdict, now: Date) -> (streak: Streak, settled: Bool) {
        let next = streak.flatMap { $0.verdict.kind == verdict.kind ? Streak(verdict: verdict, since: $0.since) : nil }
            ?? Streak(verdict: verdict, since: now)
        return (next, now.timeIntervalSince(next.since) >= holdSeconds)
    }

    /// The stops of the vehicle's whole trip after the stop the ride gets off at.
    static func stopsAfter(_ ride: Leg, in trip: Leg) -> [Place] {
        let all = trip.allStops
        let board = all.firstIndex { RouteBuilder.samePlace($0, ride.from) } ?? 0
        guard let exit = all.indices.dropFirst(board + 1).first(where: { RouteBuilder.samePlace(all[$0], ride.to) }) else { return [] }
        return Array(all[(exit + 1)...]).filter { $0.cancelled != true }
    }

    // MARK: Texts

    static func title(_ verdict: Verdict) -> String {
        if case .pastExit = verdict { return L10n.t("Missed your stop?") }
        return L10n.t("Wrong vehicle?")
    }

    static func message(_ verdict: Verdict, lineName: String, exit: String, next: String?) -> String {
        switch verdict {
        case .offRoute: return L10n.f("You seem to be on another vehicle than %@: you are away from its route.", lineName)
        case .wrongDirection: return L10n.f("You seem to be going the wrong way: %@ runs the other direction.", lineName)
        case .otherVehicle: return L10n.f("You seem to be on another %@ than the planned one.", lineName)
        case .pastExit:
            if let next { return L10n.f("You have passed %@. Next stop: %@.", exit, next) }
            return L10n.f("You have passed %@, your stop.", exit)
        case .unsure, .onRide: return ""
        }
    }
}

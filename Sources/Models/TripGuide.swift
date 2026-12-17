import Foundation

/// One stage of a trip in the step-by-step guide: walk, wait for the vehicle, ride, arrive.
struct GuideStep: Hashable, Sendable, Identifiable {
    enum Kind: String, Sendable { case walk, wait, ride, arrive }
    let kind: Kind
    /// The walk or transit leg (for `arrive` the last leg).
    let legIndex: Int
    var id: String { "\(kind.rawValue)\(legIndex)" }
}

/// The guide through a started trip: which stage is on now, by the (live) times and, while the
/// screen is open, by the phone's position.
enum TripGuide {
    /// Walks shorter than this between two vehicles are part of the change, not a stage of their own.
    static let minWalk = 45

    static func steps(_ it: Itinerary) -> [GuideStep] {
        var out: [GuideStep] = []
        for (i, leg) in it.legs.enumerated() {
            if leg.isTransit {
                out.append(GuideStep(kind: .wait, legIndex: i))
                out.append(GuideStep(kind: .ride, legIndex: i))
            } else if leg.duration >= minWalk || it.legs.count == 1 {
                out.append(GuideStep(kind: .walk, legIndex: i))
            }
        }
        out.append(GuideStep(kind: .arrive, legIndex: max(it.legs.count - 1, 0)))
        return out
    }

    /// The stage by the clock alone.
    static func timeIndex(_ steps: [GuideStep], _ it: Itinerary, at now: Date) -> Int {
        for (k, s) in steps.enumerated() {
            guard it.legs.indices.contains(s.legIndex) else { continue }
            let leg = it.legs[s.legIndex]
            switch s.kind {
            case .walk, .ride: if now < leg.endTime { return k }
            case .wait: if now < leg.startTime { return k }
            case .arrive: return k
            }
        }
        return max(steps.count - 1, 0)
    }

    /// The stage now. A fix moves it on when the stop is reached early, and back to the walk
    /// while the stop is still far away.
    /// The trip is over: at the destination once the last ride is over, or ten minutes after the arrival.
    static func isFinished(_ it: Itinerary, at now: Date, location: LatLon?) -> Bool {
        guard let last = it.legs.last else { return true }
        if now > it.endTime.addingTimeInterval(10 * 60) { return true }
        let lastRideEnd = it.legs.last(where: \.isTransit)?.endTime ?? it.startTime
        if let location, now >= lastRideEnd, location.distance(to: last.to.coordinate) < 80 { return true }
        return false
    }

    /// How long after its (live) arrival a ride can still be the stage you are in.
    static let aboardLimit: TimeInterval = 30 * 60
    /// Closer than this to the stop where you get on or off, a fix says nothing about being on board.
    static let aboardMetres: Double = 300

    /// Still riding although the clock says the ride is over (tester feedback 12.12.2026: a train
    /// held outside the station, no live times; the guide went on to the walk while he sat in it):
    /// your fix lies on the ride's line, between the stop you got on at and the one you get off at.
    static func stillAboard(_ leg: Leg, at now: Date, location: LatLon) -> Bool {
        guard leg.isTransit, now >= leg.endTime, now <= leg.endTime.addingTimeInterval(aboardLimit),
              location.distance(to: leg.to.coordinate) > aboardMetres,
              location.distance(to: leg.from.coordinate) > aboardMetres else { return false }
        let stops = leg.allStops
        guard let gps = TripProgress.located(location, stops: stops, path: leg.legGeometry.coordinates, maxOffset: 100) else { return false }
        let value = gps.stopValue(count: stops.count)
        return value > 0 && value < Double(stops.count - 1)
    }

    /// The stage now, with the ride you said you are still in (#431, "Still on board"). The hold keeps that
    /// ride on screen up to `aboardLimit` after its arrival, until you are at its last stop or say you got off.
    static func current(_ steps: [GuideStep], _ it: Itinerary, at now: Date, location: LatLon?, heldLeg: Int?) -> Int {
        let k = current(steps, it, at: now, location: location)
        guard let heldLeg, let r = steps.firstIndex(where: { $0.kind == .ride && $0.legIndex == heldLeg }), k > r,
              it.legs.indices.contains(heldLeg) else { return k }
        let leg = it.legs[heldLeg]
        guard now <= leg.endTime.addingTimeInterval(aboardLimit) else { return k }
        if let location, location.distance(to: leg.to.coordinate) < 80 { return k }
        return r
    }

    /// The hold is spent once the trip has gone past the held ride anyway (at its last stop by your fix, or run out):
    /// the screen then lets it go for good, so walking away from the stop later cannot pull the ride back.
    static func holdOver(_ steps: [GuideStep], live: Int, heldLeg: Int?) -> Bool {
        guard let heldLeg, let r = steps.firstIndex(where: { $0.kind == .ride && $0.legIndex == heldLeg }) else { return false }
        return live > r
    }

    /// The ride you can say you are still in (#431): the stage right after a ride is on by the clock,
    /// and that ride arrived at most `aboardLimit` ago. Its step index, else nil.
    static func holdable(_ steps: [GuideStep], _ it: Itinerary, live k: Int, at now: Date) -> Int? {
        guard steps.indices.contains(k), steps[k].kind != .ride,
              let r = steps[..<k].lastIndex(where: { $0.kind == .ride }), k - r <= 2,
              it.legs.indices.contains(steps[r].legIndex) else { return nil }
        let leg = it.legs[steps[r].legIndex]
        guard now >= leg.endTime, now <= leg.endTime.addingTimeInterval(aboardLimit) else { return nil }
        return r
    }

    static func current(_ steps: [GuideStep], _ it: Itinerary, at now: Date, location: LatLon?) -> Int {
        let k = timeIndex(steps, it, at: now)
        guard let loc = location, steps.indices.contains(k) else { return k }
        let s = steps[k]
        // The stage right after a ride (walk, wait or arrival) does not begin while you are still in the vehicle.
        if s.kind != .ride, let r = steps[..<k].lastIndex(where: { $0.kind == .ride }), k - r <= 2,
           it.legs.indices.contains(steps[r].legIndex), stillAboard(it.legs[steps[r].legIndex], at: now, location: loc) {
            return r
        }
        if s.kind == .walk, k + 1 < steps.count {
            let next = steps[k + 1]
            let target = next.kind == .wait ? it.legs[next.legIndex].from.coordinate : it.legs[s.legIndex].to.coordinate
            if loc.distance(to: target) < (next.kind == .wait ? 50 : 30) { return k + 1 }
        }
        if s.kind == .wait, k > 0, steps[k - 1].kind == .walk,
           loc.distance(to: it.legs[s.legIndex].from.coordinate) > 250 {
            return k - 1
        }
        return k
    }

    /// Position along a ride: from GPS when it fits the timetable (within three stops), else by time.
    static func ridePosition(_ leg: Leg, at now: Date, location: LatLon?) -> (progress: TripProgress, fromGPS: Bool) {
        let stops = leg.allStops
        let byTime = TripProgress.at(now, stops: stops)
        guard let location, now >= leg.startTime.addingTimeInterval(-60), now <= leg.endTime.addingTimeInterval(aboardLimit),
              let gps = TripProgress.located(location, stops: stops, path: leg.legGeometry.coordinates) else {
            return (byTime, false)
        }
        // Late without live times: the clock is past the last stop, you are not.
        if stillAboard(leg, at: now, location: location) { return (gps, true) }
        guard now <= leg.endTime.addingTimeInterval(10 * 60) else { return (byTime, false) }
        guard abs(gps.stopValue(count: stops.count) - byTime.stopValue(count: stops.count)) <= 3 else { return (byTime, false) }
        return (gps, true)
    }

    /// Stops still to come before (and including) the one to get off at.
    static func stopsLeft(_ progress: TripProgress, count: Int) -> Int {
        switch progress {
        case .notStarted: return max(count - 1, 0)
        case .atStop(let i): return max(count - 1 - i, 0)
        case .between(let i, _): return max(count - 1 - i - 1, 0) + 1
        case .finished: return 0
        }
    }

    enum Check: Equatable, Sendable { case fine, offRoute, missed }

    /// Something to offer a new route for: walking away from the path, or still at the stop
    /// well after the vehicle left.
    static func check(_ step: GuideStep, _ it: Itinerary, at now: Date, location: LatLon?, accuracy: Double,
                      walk: WalkRoute?) -> Check {
        guard let location, it.legs.indices.contains(step.legIndex) else { return .fine }
        let leg = it.legs[step.legIndex]
        switch step.kind {
        case .walk:
            // Not before the walk is due (a trip started hours ahead, 16.12.2026: "You seem to be off
            // the route" an hour and a half before the first bus): where you are until then is your business.
            guard now >= leg.startTime, let walk, let pos = walk.position(of: location) else { return .fine }
            return WalkRoute.isOffRoute(pos, accuracy: accuracy) ? .offRoute : .fine
        case .ride:
            guard now > leg.startTime.addingTimeInterval(120),
                  location.distance(to: leg.from.coordinate) < 150 else { return .fine }
            let stops = leg.allStops
            guard let vehicle = TripProgress.position(TripProgress.at(now, stops: stops), stops: stops) else {
                return now < leg.endTime ? .fine : .missed
            }
            return vehicle.distance(to: leg.from.coordinate) > 600 ? .missed : .fine
        case .wait, .arrive:
            return .fine
        }
    }
}

/// "Still on board" by hand (#431): the ride of a started trip you said you are still in, kept on the
/// device per trip (no location needed: a tunnel, location off, a train held outside the station).
enum AboardHold {
    static let key = "aboardHolds"

    static func leg(for tripId: String, defaults: UserDefaults = .standard) -> Int? {
        (defaults.dictionary(forKey: key) as? [String: Int])?[tripId]
    }

    static func hold(_ tripId: String, legIndex: Int, defaults: UserDefaults = .standard) {
        var all = (defaults.dictionary(forKey: key) as? [String: Int]) ?? [:]
        // A handful of trips at most; older holds have long run out.
        if all.count > 20 { all = [:] }
        all[tripId] = legIndex
        defaults.set(all, forKey: key)
    }

    static func release(_ tripId: String, defaults: UserDefaults = .standard) {
        var all = (defaults.dictionary(forKey: key) as? [String: Int]) ?? [:]
        all[tripId] = nil
        defaults.set(all, forKey: key)
    }
}

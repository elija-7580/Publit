import Foundation

/// Smart routing (Settings → Smart routing): changes shown by their minutes (time to change, walk, what
/// breaks), a backup for each change, and the user's own walking speed. Routes are listed as the planner
/// returns them: the app ranks nothing and learns no weights (owner, 2026-12-09).
enum SmartRouting {
    static let enabledKey = "smartRouting"
    /// Minutes added to every change (luggage, children, slower walking).
    static let extraTransferKey = "smartExtraTransfer"
    static let ownSpeedKey = "smartOwnWalkingSpeed"
    /// Measured walking speed in m/s (`WalkingPace`).
    static let measuredSpeedKey = "smartMeasuredSpeed"
    /// "Use my cycling speed" (wish #30): the bike speed from Apple Health for bike routes.
    static let ownCyclingSpeedKey = "smartOwnCyclingSpeed"
    /// Measured cycling speed in m/s (`CyclingPace`).
    static let measuredCyclingSpeedKey = "smartMeasuredCyclingSpeed"
    /// Plausible cycling speeds in m/s (9 to 40 km/h); anything else is not used.
    static let cyclingSpeedRange = 2.5...11.0
    static let flatWalksKey = "smartFlatWalks"
    /// "Learn from my trips": walking times and changes from the user's own trips, on the device only (off by default).
    static let learnTripsKey = "smartLearnTrips"

    static let extraTransferChoices = [0, 2, 5, 10]

    private static var defaults: UserDefaults { .standard }

    static var isEnabled: Bool { defaults.object(forKey: enabledKey) as? Bool ?? true }

    /// Changes between vehicles (the planner's `transfers` can count a stay-seated through-run).
    static func transitChanges(_ it: Itinerary) -> Int { max(0, it.transitLegs.count - 1) }

    // MARK: Fewer, more different routes

    /// Drops routes that another one beats on everything: leaves no earlier, arrives no later,
    /// with no more changes and not more walking. Walking the whole way is never dropped.
    /// A few more minutes on foot don't save a route that arrives clearly later for it: when the
    /// other one gets there at least 10 min earlier and walks no longer than it saves, it wins
    /// (Krems, 2026-11-28: the same two buses at 19:41 twice, once walking 23 min to arrive 22:06,
    /// once changing again to arrive 22:32).
    static func pruned(_ list: [Itinerary]) -> [Itinerary] {
        withoutTwins(beatenOnEverything(list))
    }

    private static func beatenOnEverything(_ list: [Itinerary]) -> [Itinerary] {
        let walks = list.map { Double(RouteSort.walkSeconds($0)) }
        return list.enumerated().filter { i, a in
            guard !a.isDirect else { return true }
            return !list.enumerated().contains { j, b in
                guard j != i, !b.isDirect, !b.isCancelled else { return false }
                let saved = a.endTime.timeIntervalSince(b.endTime)
                let walkOK = walks[j] <= walks[i] + 60
                    || (saved >= Reach.longWalkMustSave && walks[j] - walks[i] <= saved)
                let noWorse = b.startTime >= a.startTime && b.endTime <= a.endTime
                    && transitChanges(b) <= transitChanges(a) && walkOK
                let better = b.startTime > a.startTime || b.endTime < a.endTime || transitChanges(b) < transitChanges(a)
                return noWorse && better
            }
        }.map(\.element)
    }

    /// Twins: routes that leave and arrive within a minute of each other on the same main ride, and
    /// only differ in a change or a walk somewhere on the way (Vienna → Bolzano overnight, 29 Nov 2026:
    /// the same night train at 19:41, arriving 08:40, listed twice with 6 and 7 changes). Of each group
    /// the one with the fewest changes stays, then the one with less walking, then the first.
    static func withoutTwins(_ list: [Itinerary]) -> [Itinerary] {
        let twinWindow: TimeInterval = 60
        func mainRide(_ it: Itinerary) -> String? {
            it.transitLegs.max { $0.duration < $1.duration }.map { "\($0.lineName)|\($0.startTime.timeIntervalSince1970)" }
        }
        func rank(_ it: Itinerary) -> (Int, Int) { (transitChanges(it), RouteSort.walkSeconds(it)) }
        return list.enumerated().filter { i, a in
            guard !a.isDirect, let ride = mainRide(a) else { return true }
            return !list.enumerated().contains { j, b in
                guard j != i, !b.isDirect, !b.isCancelled, mainRide(b) == ride,
                      abs(a.startTime.timeIntervalSince(b.startTime)) < twinWindow,
                      abs(a.endTime.timeIntervalSince(b.endTime)) < twinWindow else { return false }
                let (ra, rb) = (rank(a), rank(b))
                return rb < ra || (rb == ra && j < i)
            }
        }.map(\.element)
    }

    // MARK: Changes: facts and backup

    /// What a change means, decided from its numbers and its legs' status only.
    enum ChangeState: String, Codable, Sendable {
        /// The vehicle goes on as the next leg: nothing to miss.
        case throughRun
        /// A leg of the change is cancelled.
        case cancelled
        /// Less time is left than the walk takes: the next vehicle leaves first.
        case missed
        /// Under `tightMinutes` left after the walk.
        case tight
        /// Everything else.
        case ok
    }

    /// Minutes left after the walk below which a change is tight.
    static let tightMinutes = 2.0

    struct Change: Sendable {
        let stopName: String
        let incoming: Leg
        let outgoing: Leg
        /// Index of the outgoing leg in the itinerary.
        let outgoingIndex: Int
        let walkSeconds: Int
        /// Minutes left after the walk (negative: already missed). Live times when the legs have them.
        let spareMinutes: Double
        var source: Source = .planned
        var walk: TransferWalk? = nil

        /// The vehicle goes on as the next leg (a through-run, nothing to change), or the change is planned.
        enum Source: Equatable, Sendable {
            case planned
            case throughRun
        }

        var state: ChangeState {
            if source == .throughRun { return .throughRun }
            if incoming.cancelled == true || outgoing.cancelled == true || outgoing.from.cancelled == true { return .cancelled }
            if spareMinutes < 0 { return .missed }
            return spareMinutes < SmartRouting.tightMinutes ? .tight : .ok
        }

        /// The change in words: "6 min to change · 3 min walk", or what its state says.
        /// Minutes from the arriving vehicle to the leaving one, the walk included (live times when the legs have them).
        var gapMinutes: Double { outgoing.startTime.timeIntervalSince(incoming.endTime) / 60 }
        var factText: String { SmartRouting.changeText(state, gapMinutes: gapMinutes, walkSeconds: walkSeconds) }
    }

    /// The words for a change, from its numbers: the minutes to change and the walk (rounded up), or the state's words.
    /// `gapMinutes`: from the arriving vehicle to the leaving one, the walk included ("6 min to change · 3 min walk").
    static func changeText(_ state: ChangeState, gapMinutes: Double, walkSeconds: Int) -> String {
        switch state {
        case .throughRun: return L10n.t("Stay on board")
        case .cancelled: return L10n.t("Cancelled")
        case .missed: return L10n.t("Missed: arrives after the next one leaves")
        case .tight, .ok:
            let left = L10n.f("%lld min to change", Int(max(0, gapMinutes).rounded(.down)))
            guard walkSeconds > 0 else { return left }
            return left + " · " + L10n.f("%lld min walk", Int((Double(walkSeconds) / 60).rounded(.up)))
        }
    }

    static func changes(_ it: Itinerary, at now: Date = .now,
                        walkModel: WalkModel = .current, extraSeconds: Double = Double(Request.current.extraTransferMinutes) * 60) -> [Change] {
        var out: [Change] = []
        let legs = it.legs
        var i = 0
        while i < legs.count {
            guard legs[i].isTransit else { i += 1; continue }
            var j = i + 1
            var walk = 0
            while j < legs.count, !legs[j].isTransit { walk += legs[j].duration; j += 1 }
            guard j < legs.count else { break }
            let tw = TransferWalk(incoming: legs[i], walks: Array(legs[(i + 1)..<j]), outgoing: legs[j])
            let source: Change.Source = isThroughRun(legs[i], legs[j]) ? .throughRun : .planned
            out.append(Change(stopName: legs[i].to.name, incoming: legs[i], outgoing: legs[j], outgoingIndex: j, walkSeconds: walk,
                              spareMinutes: spare(incoming: legs[i], outgoing: legs[j], walk: tw, walkModel: walkModel, extraSeconds: extraSeconds),
                              source: source, walk: tw))
            i = j
        }
        return out
    }

    /// The vehicle goes on as the next leg: same trip, or the planner marks a stay-seated through-run.
    static func isThroughRun(_ incoming: Leg, _ outgoing: Leg) -> Bool {
        if outgoing.interlineWithPreviousLeg == true { return true }
        guard let a = incoming.tripId, let b = outgoing.tripId else { return false }
        return a == b
    }

    /// Minutes left after the walk: the planned or live gap, less the walk the user's own model expects
    /// beyond the router's (lifts, platform change, …) and the user's extra time for changes.
    static func spare(incoming: Leg, outgoing: Leg, walk: TransferWalk, walkModel: WalkModel, extraSeconds: Double) -> Double {
        let extras = walkModel.expectedSeconds(walk) - walkModel.factor * walk.plannedSeconds
        return (outgoing.startTime.timeIntervalSince(incoming.endTime) - walk.plannedSeconds - extras - extraSeconds) / 60
    }

    /// The next vehicle that can replace a leg if its change is missed (from `numLegAlternatives`).
    struct Backup: Sendable {
        let leg: Leg
        /// Arrival at the end of the replaced leg (with its walk).
        let arrival: Date
    }

    static func backup(for leg: Leg) -> Backup? {
        let options = (leg.alternatives ?? []).compactMap { alt -> Backup? in
            guard let ride = alt.first(where: \.isTransit), ride.startTime > leg.startTime.addingTimeInterval(59),
                  ride.cancelled != true else { return nil }
            return Backup(leg: ride, arrival: alt.last?.endTime ?? ride.endTime)
        }
        return options.min { $0.leg.startTime < $1.leg.startTime }
    }

    // MARK: Live trip

    /// A change still ahead that is missed or cancelled, or tight on live times: time to look for another way.
    static func changeAtRisk(_ it: Itinerary, at now: Date) -> Change? {
        changes(it, at: now).first { c in
            guard c.outgoing.startTime > now, c.incoming.endTime > now.addingTimeInterval(-120) else { return false }
            switch c.state {
            case .missed, .cancelled: return true
            case .tight: return c.incoming.realTime || c.outgoing.realTime
            case .throughRun, .ok: return false
            }
        }
    }

    // MARK: Request

    /// What smart routing adds to the search.
    struct Request: Equatable, Sendable {
        var enabled = false
        var pedestrianSpeed: Double? = nil
        /// m/s for own bike rides (whole way and Bike & Ride); the server's default is 4.2.
        var cyclingSpeed: Double? = nil
        var extraTransferMinutes = 0
        var flatWalks = false

        static var current: Request {
            guard SmartRouting.isEnabled else { return Request() }
            let d = UserDefaults.standard
            var r = Request(enabled: true)
            if d.bool(forKey: ownSpeedKey), let v = d.object(forKey: measuredSpeedKey) as? Double, (0.6...2.2).contains(v) {
                r.pedestrianSpeed = (v * 100).rounded() / 100
            }
            r.cyclingSpeed = SmartRouting.ownCyclingSpeed(d)
            r.extraTransferMinutes = max(0, d.integer(forKey: extraTransferKey))
            r.flatWalks = d.bool(forKey: flatWalksKey)
            return r
        }

        var queryItems: [URLQueryItem] { queryItems(arriveBy: false) }

        /// - Parameter arriveBy: "Arrive by" asks without the slower direct rides. With them Transitous
        ///   also plans routes from the destination back to the start: boarding and getting off swapped,
        ///   the stops in between and their times in reverse (#188; reported again 30.11.2026). In
        ///   "Arrive by" they add no other route (checked 30.11.2026 in eight cities), so nothing is lost.
        func queryItems(arriveBy: Bool) -> [URLQueryItem] {
            guard enabled else { return [] }
            var q = [URLQueryItem(name: "numLegAlternatives", value: "2")]
            if !arriveBy {
                // Direct rides that a faster route with changes overtakes; `pruned` drops the useless ones.
                q += [URLQueryItem(name: "slowDirect", value: "true"),
                      URLQueryItem(name: "fastestSlowDirectFactor", value: "1.5")]
            }
            if let pedestrianSpeed { q.append(URLQueryItem(name: "pedestrianSpeed", value: String(pedestrianSpeed))) }
            if let cyclingSpeed { q.append(URLQueryItem(name: "cyclingSpeed", value: String(cyclingSpeed))) }
            if extraTransferMinutes > 0 { q.append(URLQueryItem(name: "additionalTransferTime", value: String(extraTransferMinutes))) }
            if flatWalks { q.append(URLQueryItem(name: "elevationCosts", value: "LOW")) }
            return q
        }

        var key: String {
            enabled ? "s\(pedestrianSpeed.map { String($0) } ?? "-")|\(extraTransferMinutes)|\(flatWalks)\(cyclingSpeed.map { "|b\($0)" } ?? "")" : "off"
        }
    }

    /// Average speed of bike rides (`CyclingPace`): total distance over total time. Needs at least
    /// 3 km in all, so one short test ride does not set it; rides under 200 m or a minute, or faster
    /// than 72 km/h (a car trip logged as a ride), are left out.
    static func cyclingSpeed(fromRides rides: [(meters: Double, seconds: Double)]) -> Double? {
        let usable = rides.filter { $0.meters > 200 && $0.seconds > 60 && $0.meters / $0.seconds < 20 }
        let meters = usable.reduce(0) { $0 + $1.meters }, seconds = usable.reduce(0) { $0 + $1.seconds }
        guard meters >= 3_000, seconds > 0 else { return nil }
        return meters / seconds
    }

    /// The measured cycling speed, rounded to cm/s, when "Use my cycling speed" is on and it is plausible.
    /// Also used for the bike comparison under the routes.
    static func ownCyclingSpeed(_ d: UserDefaults = .standard) -> Double? {
        guard d.object(forKey: enabledKey) as? Bool ?? true, d.bool(forKey: ownCyclingSpeedKey), let v = d.object(forKey: measuredCyclingSpeedKey) as? Double,
              cyclingSpeedRange.contains(v) else { return nil }
        return (v * 100).rounded() / 100
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}

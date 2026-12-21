// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// Proactive rerouting (#446): while a trip runs, the rest of it is checked again whenever live data or
/// the user's position moves (`RerouteNotifier`). When a ride ahead is cancelled, a change is unlikely
/// to work, or the trip arrives clearly later than planned, Publit looks for another way from the
/// upcoming stops (the change stop, and stops of the ride you are on, so getting off earlier counts too)
/// and offers the best one with its arrival time and the reason. Accept switches the trip; "Keep my trip"
/// dismisses it. A cooldown keeps it from nagging: a new offer only after 10 minutes or when it is clearly
/// better, after a dismissal only after 15 minutes and clearly better. The router applies the user's own
/// preferences (modes, walking speed, extra change time), and the change stop counts the walk to another
/// platform before the first possible departure.
enum Reroute {
    static let enabledKey = "proactiveReroute"
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    /// The trip counts as late from this many minutes after its planned arrival.
    static let lateMinutes = 5
    /// For a late trip, another way must arrive at least this much earlier.
    static let mustSaveMinutes = 3
    /// Another offer for the same trip only after this long …
    static let renotifyAfter: TimeInterval = 10 * 60
    /// … or when it arrives at least this much earlier than the last one.
    static let clearlyBetter: TimeInterval = 5 * 60
    /// After "Keep my trip": quiet for this long, then only clearly better ways.
    static let quietAfterDismiss: TimeInterval = 15 * 60
    /// At most one search round per trip in this time (the router allows ~20 searches a minute per device).
    static let searchEvery: TimeInterval = 3 * 60
    /// At the change stop: time to reach another platform before the first possible departure.
    static let platformSeconds = 120.0
    /// Stops of the current ride considered for getting off earlier (besides the change stop).
    static let maxGetOffStops = 2

    enum Reason: Codable, Hashable, Sendable {
        case cancelled(stop: String)
        case atRisk(stop: String)
        case late(minutes: Int)
    }

    /// Where a new way may start: a stop ahead (on time to get there) or where you are now.
    struct Origin: Codable, Hashable, Sendable {
        var name: String
        var lat: Double
        var lon: Double
        var stopId: String?
        var time: Date
        /// A stop of the ride you are on, before where the plan has you get off.
        var getOff = false
        var coordinate: LatLon { LatLon(lat: lat, lon: lon) }
    }

    struct Suggestion: Codable, Sendable {
        var tripId: String
        var reason: Reason
        var origin: Origin
        var option: Itinerary
        var foundAt: Date
        /// Same way across searches (the server id changes with every delay).
        var key: String { option.routeKey }
    }

    // MARK: Why look

    /// The first reason ahead to look for another way, and the change it concerns (nil for a late trip).
    /// `changes`: the trip's changes with live data (`SmartRouting.changes`, chance lowered on foot).
    static func reason(_ it: Itinerary, changes: [SmartRouting.Change], now: Date) -> (Reason, SmartRouting.Change?)? {
        let ahead = changes.filter { $0.source != .throughRun && $0.outgoing.startTime > now }
        if let c = ahead.first(where: ChangeWatch.isCancelled) { return (.cancelled(stop: c.stopName), c) }
        if let c = ahead.first(where: { $0.chance < ChangeWatch.threshold && ChangeWatch.gotWorse($0) }) {
            return (.atRisk(stop: c.stopName), c)
        }
        // A ride still ahead that is cancelled without a change before it (the first ride).
        if let leg = it.transitLegs.first(where: { $0.cancelled == true && $0.startTime > now }) {
            return (.cancelled(stop: leg.from.name), nil)
        }
        guard let last = it.legs.last, last.endTime > now, it.transitLegs.contains(where: { $0.endTime > now }) else { return nil }
        let late = Int((last.endTime.timeIntervalSince(last.scheduledEndTime) / 60).rounded())
        return late >= lateMinutes ? (.late(minutes: late), nil) : nil
    }

    // MARK: Where from

    /// Where to search from. For a change: its stop, once you can be on another platform, and up to two
    /// stops of the ride that leads there that you can still get off at. For a late trip: the next stop of
    /// the ride you are on and the next change stop; before the first ride, where you are (or its stop).
    static func origins(_ it: Itinerary, problem: SmartRouting.Change?, here: LatLon?, now: Date) -> [Origin] {
        var out: [Origin] = []
        let soon = now.addingTimeInterval(platformSeconds)
        func stop(_ p: Place, at t: Date, getOff: Bool) -> Origin {
            Origin(name: p.name, lat: p.lat, lon: p.lon, stopId: p.parentId ?? p.stopId, time: t, getOff: getOff)
        }
        func getOffStops(_ leg: Leg) -> [Origin] {
            let ahead = (leg.intermediateStops ?? []).filter { p in
                p.cancelled != true && (p.arrival ?? p.scheduledArrival).map { $0 > soon } ?? false
            }
            guard !ahead.isEmpty else { return [] }
            // The next one and one halfway to the planned stop.
            let picks = Array(Set([0, ahead.count / 2])).sorted().prefix(maxGetOffStops)
            return picks.compactMap { i in
                let p = ahead[i]
                return (p.arrival ?? p.scheduledArrival).map { stop(p, at: $0.addingTimeInterval(60), getOff: true) }
            }
        }
        if let c = problem {
            let walk = max(platformSeconds, Double(c.walkSeconds) / 2)
            out.append(stop(c.incoming.to, at: max(now, c.incoming.endTime.addingTimeInterval(walk)), getOff: false))
            if c.incoming.endTime > now { out += getOffStops(c.incoming) }
            return out
        }
        // Late: the ride you are on (started, not yet arrived) or the first one ahead.
        if let ride = it.transitLegs.first(where: { $0.startTime <= now && $0.endTime > now }) {
            out += getOffStops(ride).prefix(1)
            let isLast = it.transitLegs.last.map { $0.tripId == ride.tripId && $0.startTime == ride.startTime } ?? true
            if !isLast { out.append(stop(ride.to, at: ride.endTime.addingTimeInterval(platformSeconds), getOff: false)) }
        } else if let next = it.firstTransitLeg, next.startTime > now {
            if let here { out.append(Origin(name: L10n.t("Current location"), lat: here.lat, lon: here.lon, stopId: nil, time: now)) }
            else { out.append(stop(next.from, at: now, getOff: false)) }
        }
        return out
    }

    // MARK: Which way

    /// The best way among the search results: running, catchable from its origin, not the failing ride,
    /// earliest arrival (then fewer changes, then staying on rather than getting off early). For a late
    /// trip only one that arrives `mustSaveMinutes` earlier; for a cancelled or shaky change any way that
    /// still arrives (the planned one is unlikely to).
    static func pick(_ results: [(origin: Origin, options: [Itinerary])], current: Itinerary, reason: Reason,
                     avoid: Leg?, now: Date) -> (origin: Origin, option: Itinerary)? {
        let currentKey = current.routeKey
        var best: (origin: Origin, option: Itinerary)?
        for (origin, options) in results {
            for o in options {
                guard !o.isCancelled, let first = o.firstTransitLeg, o.routeKey != currentKey,
                      first.startTime >= origin.time.addingTimeInterval(-60), first.startTime > now else { continue }
                if let avoid, o.transitLegs.contains(where: { same($0, avoid) }) { continue }
                if case .late = reason, o.endTime > current.endTime.addingTimeInterval(-Double(mustSaveMinutes) * 60) { continue }
                if let b = best {
                    let earlier = o.endTime < b.option.endTime.addingTimeInterval(-30)
                    let tie = abs(o.endTime.timeIntervalSince(b.option.endTime)) <= 30
                    let fewer = o.transfers < b.option.transfers || (o.transfers == b.option.transfers && !origin.getOff && b.origin.getOff)
                    guard earlier || (tie && fewer) else { continue }
                }
                best = (origin, o)
            }
        }
        return best
    }

    static func same(_ a: Leg, _ b: Leg) -> Bool {
        if let x = a.tripId, let y = b.tripId, x == y { return true }
        return a.routeShortName == b.routeShortName && a.from.stationId == b.from.stationId
            && abs(a.scheduledStartTime.timeIntervalSince(b.scheduledStartTime)) < 60
    }

    // MARK: Cooldown

    struct Memory: Codable, Hashable, Sendable {
        /// Arrival of the last offer.
        var arrival: Date
        var at: Date
        var key: String
        var dismissedAt: Date?
    }

    /// Whether to offer `option` now, given what was offered (and maybe dismissed) before for this trip.
    static func shouldOffer(arrival: Date, key: String, memory: Memory?, now: Date) -> Bool {
        guard let m = memory else { return true }
        let clearly = arrival <= m.arrival.addingTimeInterval(-clearlyBetter)
        if let d = m.dismissedAt { return now.timeIntervalSince(d) >= quietAfterDismiss && clearly }
        if key == m.key { return false }
        return clearly || now.timeIntervalSince(m.at) >= renotifyAfter
    }

    // MARK: Texts

    static func title(_ r: Reason) -> String {
        switch r {
        case .cancelled(let stop): return L10n.f("Your connection at %@ is cancelled", stop)
        case .atRisk(let stop): return L10n.f("Your change at %@ is unlikely", stop)
        case .late(let m): return L10n.f("Your trip runs %lld min late", m)
        }
    }

    /// "Better: S2 at 8:12 from Meidling, arrive 8:41." / "Get off at Meidling: S2 at 8:12, arrive 8:41."
    static func body(_ s: Suggestion) -> String {
        let o = s.option
        let first = o.firstTransitLeg
        let line = first.map { $0.routeShortName ?? $0.displayName ?? $0.mode.capitalized } ?? L10n.t("Walk")
        let tz = first?.from.tz
        let dep = first.map { Fmt.time($0.startTime, tz: tz) } ?? Fmt.time(o.startTime, tz: tz)
        let arr = Fmt.time(o.endTime, tz: o.legs.last?.to.tz)
        if s.origin.getOff { return L10n.f("Get off at %@: %@ at %@, arrive %@.", s.origin.name, line, dep, arr) }
        return L10n.f("Better: %@ at %@ from %@, arrive %@.", line, dep, first?.from.name ?? s.origin.name, arr)
    }

    // MARK: State

    private static let memoryKey = "rerouteMemory"

    static func memory(_ tripId: String) -> Memory? { memories()[tripId] }

    static func remember(_ tripId: String, _ m: Memory?) {
        var all = memories()
        all[tripId] = m
        if all.count > 30 { all = Dictionary(uniqueKeysWithValues: all.sorted { $0.value.at < $1.value.at }.suffix(30).map { ($0.key, $0.value) }) }
        if let data = try? JSONEncoder().encode(all) { UserDefaults.standard.set(data, forKey: memoryKey) }
    }

    private static func memories() -> [String: Memory] {
        UserDefaults.standard.data(forKey: memoryKey).flatMap { try? JSONDecoder().decode([String: Memory].self, from: $0) } ?? [:]
    }
}

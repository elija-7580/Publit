// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// "U3 to Barmbek is 6 min late" (#509): decides for a saved or started trip which ride gets a delay message
/// (`DelayNotifier` shows it). Pure, the same rules as Android `DelayWatch`: a ride still ahead counts with its
/// departure, the one under way with its arrival; live times only. One message per ride, a second one only when the
/// delay grew by the threshold again; in between the shown text follows without a sound and goes once it is not true
/// any more. A cancelled ride is not late, and a ride another message already speaks about (`taken`) gets none.
enum DelayWatch {
    static let defaultsKey = "delayAlertMinutes"
    /// Minutes late from which a ride is told; 0 is off.
    static let choices = [0, 3, 5, 10, 15]
    static let defaultMinutes = 5

    static func threshold(stored: Int?) -> Int {
        stored.flatMap { choices.contains($0) ? $0 : nil } ?? defaultMinutes
    }

    enum Kind: String, Codable, Sendable { case departure, arrival }

    /// What a message says; a different one means the shown text is out of date.
    struct Notice: Codable, Equatable, Sendable {
        var kind: Kind
        var minutes: Int
        var time: Date
        var track: String?
    }

    /// Per ride: the delay the next message is measured against, and what is shown now.
    struct Told: Codable, Equatable, Sendable {
        var baseline: Int
        var shown: Notice?
    }

    /// By `key`.
    typealias Memory = [String: Told]

    enum Action: Equatable, Sendable {
        /// A new message, with sound.
        case alert(key: String, Notice)
        /// The text of a message still shown, silently.
        case update(key: String, Notice)
        case remove(key: String)
    }

    struct Outcome: Equatable, Sendable {
        var actions: [Action] = []
        var memory: Memory = [:]
    }

    // MARK: Keys

    private static func prefix(_ tripId: String) -> String { "delay|\(tripId)|" }

    static func key(_ tripId: String, _ leg: Leg) -> String {
        prefix(tripId) + "\(leg.tripId ?? leg.lineName)|\(leg.from.stationId)|\(Int64(leg.scheduledStartTime.timeIntervalSince1970))"
    }

    static func tripId(ofKey key: String) -> String? {
        let parts = key.split(separator: "|", omittingEmptySubsequences: false)
        return parts.count > 2 && parts[0] == "delay" ? String(parts[1]) : nil
    }

    // MARK: Decision

    /// `taken`: rides (leg indices) another message speaks about. `throughRuns`: rides that go on with the vehicle
    /// of the ride before (nobody gets on or off in between).
    static func decide(tripId: String, itinerary: Itinerary, threshold: Int, memory: Memory,
                       taken: Set<Int> = [], throughRuns: Set<Int> = [], now: Date) -> Outcome {
        let mine = prefix(tripId)
        var out = Outcome(memory: memory.filter { !$0.key.hasPrefix(mine) })
        var left = memory.filter { $0.key.hasPrefix(mine) }
        let rides = itinerary.legs.indices.filter { itinerary.legs[$0].isTransit }
        for (n, i) in rides.enumerated() where threshold > 0 {
            let leg = itinerary.legs[i]
            let id = key(tripId, leg)
            let told = left.removeValue(forKey: id)
            let staysSeated = n + 1 < rides.count && throughRuns.contains(rides[n + 1])
            let notice = notice(leg, isThroughRun: throughRuns.contains(i), staysSeated: staysSeated, now: now)
            let (next, action) = step(told, notice: notice, threshold: threshold, taken: taken.contains(i), key: id)
            if let next { out.memory[id] = next }
            if let action { out.actions.append(action) }
        }
        // Switched off, or rides the trip no longer has.
        out.actions += left.filter { $0.value.shown != nil }.keys.sorted().map { .remove(key: $0) }
        return out
    }

    /// The delay to speak about now; nil when there is nothing to claim (gone, cancelled, no live times).
    private static func notice(_ leg: Leg, isThroughRun: Bool, staysSeated: Bool, now: Date) -> Notice? {
        guard leg.realTime, leg.cancelled != true, leg.endTime > now else { return nil }
        if leg.startTime > now {
            guard !isThroughRun, leg.from.cancelled != true else { return nil }
            return Notice(kind: .departure, minutes: leg.delayMinutes, time: leg.startTime, track: TransitLabels.clean(leg.from.track))
        }
        guard !staysSeated, leg.to.cancelled != true else { return nil }
        let minutes = Int((leg.endTime.timeIntervalSince(leg.scheduledEndTime) / 60).rounded())
        return Notice(kind: .arrival, minutes: minutes, time: leg.endTime, track: nil)
    }

    private static func step(_ told: Told?, notice: Notice?, threshold: Int, taken: Bool, key: String) -> (Told?, Action?) {
        let remove: Action? = told?.shown != nil ? .remove(key: key) : nil
        guard let notice else { return (told.map { Told(baseline: $0.baseline, shown: nil) }, remove) }
        if taken {
            guard told != nil || notice.minutes >= threshold else { return (nil, nil) }
            return (Told(baseline: max(told?.baseline ?? 0, notice.minutes), shown: nil), remove)
        }
        if notice.minutes >= threshold, told.map({ notice.minutes >= $0.baseline + threshold }) ?? true {
            return (Told(baseline: notice.minutes, shown: notice), .alert(key: key, notice))
        }
        guard let told else { return (nil, nil) }
        let baseline = max(0, min(told.baseline, notice.minutes))
        guard let shown = told.shown, notice.minutes > 0 else { return (Told(baseline: baseline, shown: nil), remove) }
        return (Told(baseline: baseline, shown: notice), shown == notice ? nil : .update(key: key, notice))
    }

    /// Takes back everything about trips that are deleted, over or ended.
    static func forget(except keep: Set<String>, memory: Memory) -> Outcome {
        let gone = memory.filter { entry in tripId(ofKey: entry.key).map { !keep.contains($0) } ?? true }
        return Outcome(actions: gone.filter { $0.value.shown != nil }.keys.sorted().map { .remove(key: $0) },
                       memory: memory.filter { gone[$0.key] == nil })
    }

    // MARK: Messages that come first

    /// Rides another message speaks about: both rides of a change at risk or cancelled (`ChangeWatch`, when it watches
    /// this trip, or a way offered for that change), all of them once another way was offered because the trip runs
    /// late (`Reroute`), and the first ride of a commute already told late or cancelled (`CommuteWatch`).
    static func taken(_ it: Itinerary, changes: [SmartRouting.Change], changeAlerts: Bool, offer: Reroute.Reason?,
                      commutes: [CommuteSnapshot], now: Date) -> Set<Int> {
        let rides = it.legs.indices.filter { it.legs[$0].isTransit }
        var offeredStop: String?
        switch offer {
        case .late: return Set(rides)
        case .cancelled(let stop), .atRisk(let stop): offeredStop = stop
        case nil: break
        }
        var out = Set<Int>()
        for c in changes where c.source != .throughRun && c.outgoing.startTime > now {
            guard changeAlerts || offeredStop == c.stopName,
                  ChangeWatch.isCancelled(c) || (c.chance < ChangeWatch.threshold && ChangeWatch.gotWorse(c)) else { continue }
            out.insert(c.outgoingIndex)
            if let feeder = rides.last(where: { $0 < c.outgoingIndex }) { out.insert(feeder) }
        }
        if let i = rides.first, it.legs[i].startTime > now, commutes.contains(where: { told($0, about: it) }) { out.insert(i) }
        return out
    }

    private static func told(_ commute: CommuteSnapshot, about it: Itinerary) -> Bool {
        (commute.toldDelay > 0 || commute.toldCancelled) && CommuteWatch.sameRide(commute, in: [it]) != nil
    }

    /// Rides that go on with the vehicle of the ride before.
    static func throughRuns(_ changes: [SmartRouting.Change]) -> Set<Int> {
        Set(changes.filter { $0.source == .throughRun }.map(\.outgoingIndex))
    }

    // MARK: When to look

    /// A saved trip is looked at from this long before it begins …
    static let lead: TimeInterval = 60 * 60
    /// … about this often while Publit is closed (the system decides) …
    static let every: TimeInterval = 15 * 60
    /// … and at most this many trips at a time, the soonest first.
    static let maxTrips = 3

    struct Window: Equatable, Sendable {
        var id: String
        var start: Date
        var end: Date
        /// "End trip" was tapped.
        var endedByHand = false

        /// Still to be watched: not over, and not ended by hand once under way.
        func isOn(_ now: Date) -> Bool { end > now && !(endedByHand && start <= now) }
        func isDue(_ now: Date) -> Bool { isOn(now) && start.addingTimeInterval(-DelayWatch.lead) <= now }
    }

    static func due(_ windows: [Window], now: Date) -> [Window] {
        Array(windows.filter { $0.isDue(now) }.sorted { $0.start < $1.start }.prefix(maxTrips))
    }

    /// The next look while Publit is closed, `last` being the one before; nil without a trip ahead.
    static func nextCheck(_ windows: [Window], last: Date?, now: Date) -> Date? {
        guard let start = windows.filter({ $0.isOn(now) }).map(\.start).min() else { return nil }
        return [start.addingTimeInterval(-lead), last?.addingTimeInterval(every) ?? now, now].max()
    }

    // MARK: Texts

    /// "U3 to Barmbek is 6 min late".
    static func title(_ n: Notice, leg: Leg) -> String {
        let line = leg.directionName.map { L10n.f("%@ to %@", leg.lineName, $0) } ?? leg.lineName
        return L10n.f("%@ is %lld min late", line, n.minutes)
    }

    /// "Departs 14:38 instead of 14:32, platform 2." / "Arrives at Barmbek at 14:58 instead of 14:52."
    static func body(_ n: Notice, leg: Leg) -> String {
        switch n.kind {
        case .departure:
            let live = Fmt.time(n.time, tz: leg.from.tz), planned = Fmt.time(leg.scheduledStartTime, tz: leg.from.tz)
            guard let track = n.track else { return L10n.f("Departs %@ instead of %@.", live, planned) }
            return PlatformWord.f("Departs %@ instead of %@, platform %@.", live, planned, track, mode: leg.mode)
        case .arrival:
            return L10n.f("Arrives at %@ at %@ instead of %@.", leg.to.name, Fmt.time(n.time, tz: leg.to.tz),
                          Fmt.time(leg.scheduledEndTime, tz: leg.to.tz))
        }
    }
}

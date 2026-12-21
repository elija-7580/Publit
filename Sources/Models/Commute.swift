// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// Smart Commute (#444): a saved connection you ride on set weekdays to arrive by a set time.
/// Publit finds the connection for each of those mornings, says when to leave and tells you when
/// that connection is late or cancelled. Kept on the device only, per saved connection.
struct Commute: Codable, Hashable, Sendable {
    /// Calendar weekdays, 1 = Sunday … 7 = Saturday (Gregorian).
    var weekdays: Set<Int>
    /// The commute's time, minutes after local midnight: arrive by it, or with `departs` leave at it.
    /// (Named for the first version, which only knew "Arrive by"; the stored key stays.)
    var arriveBy: Int
    /// "Leave now" and delay notifications.
    var alerts: Bool = true
    /// The time is when you leave ("Leave at", Elijá 21.12.2026: not only arriving), not when you arrive.
    var departs: Bool = false
    /// The line you take for the first ride ("U1"); nil = any. Publit prefers connections with it.
    var line: String? = nil

    static let workdays: Set<Int> = [2, 3, 4, 5, 6]

    var hour: Int { arriveBy / 60 }
    var minute: Int { arriveBy % 60 }

    init(weekdays: Set<Int>, arriveBy: Int, alerts: Bool = true, departs: Bool = false, line: String? = nil) {
        self.weekdays = weekdays
        self.arriveBy = arriveBy
        self.alerts = alerts
        self.departs = departs
        self.line = line
    }

    // Commutes saved before Build 181 have no `departs` and `line`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weekdays = try c.decode(Set<Int>.self, forKey: .weekdays)
        arriveBy = try c.decode(Int.self, forKey: .arriveBy)
        alerts = try c.decodeIfPresent(Bool.self, forKey: .alerts) ?? true
        departs = try c.decodeIfPresent(Bool.self, forKey: .departs) ?? false
        line = try c.decodeIfPresent(String.self, forKey: .line)
    }
}

enum CommuteSchedule {
    /// From this long before the arrival time, the commute is "on": Publit looks for its connection.
    static let window: TimeInterval = 2 * 3600
    /// The "leave" notification comes this long before leaving (or at once when that is past).
    static let leaveLead: TimeInterval = 10 * 60
    /// Publit plans the next commute this far ahead (the evening before a morning commute), so "Leave at …"
    /// is set early and the card on Nearby can show it, even when the app does not open in the morning.
    static let lookAhead: TimeInterval = 18 * 3600
    /// Within the window, a new search at most this often (the app opens often).
    static let recheck: TimeInterval = 2 * 60

    /// The arrival time on the day of `date`.
    static func arrival(_ c: Commute, onDayOf date: Date, calendar: Calendar = .current) -> Date? {
        calendar.date(bySettingHour: c.hour, minute: c.minute, second: 0, of: date)
    }

    /// The next arrival time still ahead of `now` on one of the commute's weekdays (within a week).
    static func next(_ c: Commute, after now: Date, calendar: Calendar = .current) -> Date? {
        guard !c.weekdays.isEmpty else { return nil }
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: now),
                  c.weekdays.contains(calendar.component(.weekday, from: day)),
                  let at = arrival(c, onDayOf: day, calendar: calendar), at > now else { continue }
            return at
        }
        return nil
    }

    /// The arrival time when the commute is on now (at most `window` ahead), else nil.
    static func active(_ c: Commute, now: Date, calendar: Calendar = .current) -> Date? {
        guard let at = next(c, after: now, calendar: calendar), at.timeIntervalSince(now) <= window else { return nil }
        return at
    }

    /// The next arrival time when it is at most `lookAhead` away, else nil.
    static func upcoming(_ c: Commute, now: Date, calendar: Calendar = .current) -> Date? {
        guard let at = next(c, after: now, calendar: calendar), at.timeIntervalSince(now) <= lookAhead else { return nil }
        return at
    }

    /// Whether a new search is worth it: the first look at a commute day (as soon as it is `lookAhead` away),
    /// then again only within the two-hour window, at most every `recheck`, and not once the ride is gone.
    static func needsSearch(_ snap: CommuteSnapshot?, target: Date, now: Date) -> Bool {
        guard let snap, snap.target == target else { return true }
        if snap.departure < now.addingTimeInterval(-60) { return false }
        guard target.timeIntervalSince(now) <= window else { return false }
        if let checked = snap.checked, now.timeIntervalSince(checked) < recheck { return false }
        return true
    }

    /// The commute for the card on Nearby: of the planned ones not gone yet, the one you leave for first.
    static func card(_ snapshots: [String: CommuteSnapshot], ids: Set<String>, now: Date) -> (id: String, snapshot: CommuteSnapshot)? {
        snapshots.filter { ids.contains($0.key) && $0.value.departure > now.addingTimeInterval(-60)
            && $0.value.target.timeIntervalSince(now) <= lookAhead }
            .min { $0.value.leave < $1.value.leave }
            .map { (id: $0.key, snapshot: $0.value) }
    }

    /// "Mon–Fri", "Every day", "Sat, Sun", "Mon, Wed" … in the app language.
    static func weekdaysText(_ days: Set<Int>, calendar: Calendar = .current) -> String {
        if days.count == 7 { return L10n.t("Every day") }
        if days == Commute.workdays { return L10n.t("Mon–Fri") }
        let symbols = calendar.shortWeekdaySymbols
        // In the order of the week as the region counts it (Monday first in most of Europe).
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        return order.filter(days.contains).map { symbols[$0 - 1] }.joined(separator: ", ")
    }

    /// "Mon–Fri · arrive 8:30", "Mon–Fri · leave 7:45 · U1".
    static func summary(_ c: Commute, calendar: Calendar = .current) -> String {
        let time = arrival(c, onDayOf: Date(), calendar: calendar).map { Fmt.time($0) } ?? ""
        var parts = [weekdaysText(c.weekdays, calendar: calendar), L10n.f(c.departs ? "leave %@" : "arrive %@", time)]
        if let line = c.line { parts.append(line) }
        return parts.joined(separator: " · ")
    }

    /// The connection to take for `commute` at `target` (its arrival or leaving time): with "Leave at" the first one
    /// leaving at that time or later, else the last one arriving in time (`best(_:arriveBy:now:)`). When a line is set,
    /// connections whose first ride is on that line come first; without one, any.
    static func best(_ routes: [Itinerary], commute: Commute, target: Date, now: Date) -> Itinerary? {
        func pick(_ list: [Itinerary]) -> Itinerary? {
            guard commute.departs else { return best(list, arriveBy: target, now: now) }
            return list.filter { !$0.isCancelled && $0.startTime >= target.addingTimeInterval(-60) && $0.startTime >= now.addingTimeInterval(-60) }
                .min { a, b in a.startTime != b.startTime ? a.startTime < b.startTime : a.transfers < b.transfers }
        }
        if let line = commute.line, let onLine = pick(routes.filter { $0.firstTransitLeg?.lineName == line }) { return onLine }
        return pick(routes)
    }

    /// The connection to take: arrives by `target` (a minute of slack), leaves no earlier than `now`,
    /// is not cancelled; of those the one leaving last, then the one with fewer changes.
    static func best(_ routes: [Itinerary], arriveBy target: Date, now: Date) -> Itinerary? {
        routes.filter { !$0.isCancelled && $0.endTime <= target.addingTimeInterval(60) && $0.startTime >= now.addingTimeInterval(-60) }
            .max { a, b in a.startTime != b.startTime ? a.startTime < b.startTime : a.transfers > b.transfers }
    }
}

/// What Publit last told you about today's commute, to tell only what is new (one entry per commute and day).
struct CommuteSnapshot: Codable, Equatable, Sendable {
    /// The arrival time it belongs to (one commute day).
    var target: Date
    /// The first ride of the connection Publit suggested: trip and planned departure.
    var tripId: String?
    var scheduledDeparture: Date
    var leave: Date
    var departure: Date
    var arrival: Date
    var line: String
    var fromStop: String
    /// The "leave" notification was scheduled.
    var leaveNoticed: Bool = false
    /// The last delay (minutes) or cancellation already told, so the same news never comes twice.
    var toldDelay: Int = 0
    var toldCancelled: Bool = false
    /// When Publit last searched for it (optional: older saved snapshots have none).
    var checked: Date?

    /// Minutes the first ride leaves late (0 when on time).
    var lateMinutes: Int { max(0, Int((departure.timeIntervalSince(scheduledDeparture) / 60).rounded())) }
}

/// Decides what to tell about a commute after a new search (pure, so it can be tested).
enum CommuteWatch {
    /// A notice worth a notification.
    enum Notice: Equatable {
        /// The connection to take; the "leave" notification is scheduled for it.
        case leave(Itinerary.ID)
        /// The suggested first ride is late by `minutes`; `instead` is a better connection, if any.
        case late(minutes: Int, instead: Itinerary.ID?)
        /// The suggested first ride is cancelled; `instead` is the next best connection, if any.
        case cancelled(instead: Itinerary.ID?)
    }

    struct Outcome: Equatable {
        var snapshot: CommuteSnapshot?
        var notice: Notice?
        /// The route to show and to schedule the "leave" notification for.
        var route: Itinerary.ID?
    }

    /// Late by at least this many minutes is news.
    static let lateMinutes = 3

    static func snapshot(_ it: Itinerary, target: Date) -> CommuteSnapshot? {
        guard let ride = it.firstTransitLeg else { return nil }
        return CommuteSnapshot(target: target, tripId: ride.tripId, scheduledDeparture: ride.scheduledStartTime,
                               leave: it.startTime, departure: ride.startTime, arrival: it.endTime,
                               line: ride.lineName, fromStop: ride.from.name)
    }

    /// The suggested first ride in new results: same vehicle, or same line and planned departure.
    static func sameRide(_ previous: CommuteSnapshot, in routes: [Itinerary]) -> Itinerary? {
        routes.first { it in
            guard let ride = it.firstTransitLeg else { return false }
            if let id = previous.tripId, let rid = ride.tripId { return id == rid }
            return ride.lineName == previous.line && ride.scheduledStartTime == previous.scheduledDeparture
        }
    }

    static func decide(previous: CommuteSnapshot?, routes: [Itinerary], target: Date, now: Date,
                       commute: Commute = Commute(weekdays: [], arriveBy: 0)) -> Outcome {
        let best = CommuteSchedule.best(routes, commute: commute, target: target, now: now)
        guard let previous, previous.target == target else {
            // First look at this commute day: suggest the best connection.
            guard let best, var snap = snapshot(best, target: target) else { return Outcome(snapshot: nil, notice: nil, route: nil) }
            snap.leaveNoticed = true
            return Outcome(snapshot: snap, notice: .leave(best.id), route: best.id)
        }
        // Gone already: nothing more to say about it.
        guard previous.departure > now.addingTimeInterval(-60) else { return Outcome(snapshot: previous, notice: nil, route: nil) }
        let same = sameRide(previous, in: routes)
        let ride = same?.firstTransitLeg
        // Missing from the new results says nothing for sure (another search window): no news then.
        let cancelled = same?.isCancelled == true
        var snap = previous
        if cancelled {
            guard !previous.toldCancelled else { return Outcome(snapshot: previous, notice: nil, route: nil) }
            snap.toldCancelled = true
            let instead = best.flatMap { b in sameRide(previous, in: [b]) == nil ? b : nil }
            if let instead, let next = snapshot(instead, target: target) {
                snap = next
                snap.leaveNoticed = true
                snap.toldCancelled = false
            }
            return Outcome(snapshot: snap, notice: .cancelled(instead: instead?.id), route: instead?.id)
        }
        guard let same, let ride else { return Outcome(snapshot: previous, notice: nil, route: nil) }
        let late = max(0, Int((ride.startTime.timeIntervalSince(ride.scheduledStartTime) / 60).rounded()))
        snap.departure = ride.startTime
        snap.leave = same.startTime
        snap.arrival = same.endTime
        // News: late by 3 min or more, and at least 3 min more than last told.
        guard late >= lateMinutes, late >= previous.toldDelay + lateMinutes else { return Outcome(snapshot: snap, notice: nil, route: same.id) }
        snap.toldDelay = late
        // Another connection is better when the late one now misses the arrival time, or the other leaves later;
        // with "Leave at" when the other now gets you there earlier.
        let instead = best.flatMap { b -> Itinerary? in
            guard sameRide(previous, in: [b]) == nil else { return nil }
            if commute.departs { return b.endTime < same.endTime ? b : nil }
            return same.endTime > target.addingTimeInterval(60) || b.startTime > same.startTime ? b : nil
        }
        return Outcome(snapshot: snap, notice: .late(minutes: late, instead: instead?.id), route: (instead ?? same).id)
    }
}

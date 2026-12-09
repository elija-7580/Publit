// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

// The pure rules of a usual route: its schedule, when the phone checks it, what a check says, which prices changed and what
// was already told. Ported from the Sherlane app (MAUI, `UsualRouteSchedule`, `UsualRouteRules`, `UsualRouteNotified`); no
// UIKit, no network. Every instant comes from the route's own zone (the first transit leg's), never the phone's.

// MARK: - Schedule

extension SherlaneUsualSchedule {
    /// The leads a schedule may use, in minutes (30 minutes, 1 hour, 2 hours).
    static let leadChoices = [30, 60, 120]
    static let defaultLead = 60
    /// Monday to Friday, as the weekday bitmask.
    static let weekdays = 31
    /// All seven days.
    static let everyDay = 127

    /// The rules the server checks too (`USUAL_SCHEDULE_INVALID`): weekdays 1 to 127, "HH:mm", a lead of 30, 60 or 120.
    var isValid: Bool {
        (1...127).contains(days) && leaveTime != nil && Self.leadChoices.contains(leadMinutes)
    }

    /// The leave time as hour and minute, or nil when `leaveAt` is not "HH:mm" (24 hours, two digits each).
    var leaveTime: (hour: Int, minute: Int)? { Self.parseLeaveAt(leaveAt) }

    static func parseLeaveAt(_ text: String) -> (hour: Int, minute: Int)? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 2, parts[1].count == 2,
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return (hour, minute)
    }

    static func formatLeaveAt(hour: Int, minute: Int) -> String {
        String(format: "%02d:%02d", hour, minute)
    }

    /// Whether the route runs on a weekday, given `Calendar`'s weekday (1 = Sunday … 7 = Saturday).
    func runs(onCalendarWeekday weekday: Int) -> Bool {
        days & Self.bit(forCalendarWeekday: weekday) != 0
    }

    /// The bit of a `Calendar` weekday: Monday 1, Tuesday 2 … Sunday 64.
    static func bit(forCalendarWeekday weekday: Int) -> Int {
        1 << ((weekday + 5) % 7)
    }

    /// The `Calendar` weekdays from Monday, as the schedule lists them.
    static let weekOrder = [2, 3, 4, 5, 6, 7, 1]
}

// MARK: - When the phone checks

/// Morning: the lead before the leave time. Evening: 20:00 the day before a scheduled day, for that day's window.
enum UsualCheckKind: String, Codable, Sendable {
    case morning
    case evening
}

/// One check: when the phone runs it and the window of the trip it reads.
struct UsualCheck: Equatable, Sendable {
    let kind: UsualCheckKind
    let at: Date
    let windowStart: Date
    let windowEnd: Date
}

/// A route's schedule as the phone checks it: everything in `zone`, the first transit leg's zone.
struct UsualTiming: Equatable, Sendable {
    let schedule: SherlaneUsualSchedule
    /// The planned duration of the route as saved (last leg's end less first leg's start).
    let duration: TimeInterval
    let zone: TimeZone
}

enum UsualRouteSchedule {
    /// The evening-before check's wall time, in the route's zone.
    static let eveningHour = 20
    /// The window a leave time reads when the route has no planned duration: one hour.
    static let fallbackWindow: TimeInterval = 3600

    /// The zone of a route's checks: its first transit leg's boarding zone. Nil when it has none, or an unknown one: the zone
    /// is never guessed, and such a route gets no checks.
    static func zone(of legs: [SherlaneLeg]) -> TimeZone? {
        guard let first = legs.first(where: \.isTransit), let id = first.fromTimeZone else { return nil }
        return TimeZone(identifier: id)
    }

    /// The timing of a route's checks, or nil when it has none: no schedule, notifications off, an invalid schedule or no zone.
    static func timing(of route: UsualRoute) -> UsualTiming? {
        guard let schedule = route.schedule, schedule.notify, schedule.isValid, let zone = zone(of: route.legs),
              let start = route.legs.first?.startDate, let end = route.legs.last?.endDate else { return nil }
        return UsualTiming(schedule: schedule, duration: max(0, end.timeIntervalSince(start)), zone: zone)
    }

    /// A calendar in `zone`.
    static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    /// The instant of a wall time on `day` in the calendar's zone. A time in a spring-forward gap moves forward, and an autumn
    /// overlap takes the earlier instant (as `Ballast.Time.PlaceTime.WallToUtc` does).
    static func wall(_ hour: Int, _ minute: Int, on day: Date, _ calendar: Calendar) -> Date? {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: calendar.startOfDay(for: day),
                      matchingPolicy: .nextTimePreservingSmallerComponents, repeatedTimePolicy: .first, direction: .forward)
    }

    /// Every check of the schedule near `now`: the days from yesterday to nine days on, in time order. A morning check is the
    /// leave time less the lead. An evening check is 20:00 the day before, kept only when it comes before that morning check.
    static func plans(_ timing: UsualTiming, now: Date) -> [UsualCheck] {
        let calendar = calendar(timing.zone)
        let schedule = timing.schedule
        guard let time = schedule.leaveTime else { return [] }
        let today = calendar.startOfDay(for: now)
        var checks: [UsualCheck] = []
        for offset in -1...9 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  schedule.runs(onCalendarWeekday: calendar.component(.weekday, from: day)),
                  let leave = wall(time.hour, time.minute, on: day, calendar),
                  let eveDay = calendar.date(byAdding: .day, value: -1, to: day),
                  let evening = wall(eveningHour, 0, on: eveDay, calendar) else { continue }
            let windowEnd = leave.addingTimeInterval(timing.duration)
            let morning = leave.addingTimeInterval(-Double(schedule.leadMinutes) * 60)
            checks.append(UsualCheck(kind: .morning, at: morning, windowStart: leave, windowEnd: windowEnd))
            if evening < morning {
                checks.append(UsualCheck(kind: .evening, at: evening, windowStart: leave, windowEnd: windowEnd))
            }
        }
        return checks.sorted { $0.at < $1.at }
    }

    /// The first check after `now`.
    static func next(_ timing: UsualTiming, now: Date) -> UsualCheck? {
        plans(timing, now: now).first { $0.at > now }
    }

    /// The most recent check at or before `now`.
    static func lastDue(_ timing: UsualTiming, now: Date) -> UsualCheck? {
        plans(timing, now: now).last { $0.at <= now }
    }

    /// The window a check reads, from now: from the trip's start (or now, once it has begun) to its end. A window already over
    /// reads to the end of the route's local day instead; an empty one reads an hour.
    static func window(for check: UsualCheck, now: Date, zone: TimeZone) -> (from: Date, to: Date) {
        let from = max(check.windowStart, now)
        var to = check.windowEnd > from ? check.windowEnd : endOfLocalDay(now, zone: zone)
        if to <= from { to = from.addingTimeInterval(fallbackWindow) }
        return (from, to)
    }

    /// The next midnight in the route's zone: "today" is the operator's day, never the phone's.
    static func endOfLocalDay(_ now: Date, zone: TimeZone) -> Date {
        let calendar = calendar(zone)
        let start = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: 1, to: start) ?? now.addingTimeInterval(24 * 3600)
    }

    /// The departure a price check uses: today at the leave time while it is still ahead, else the next scheduled day at that
    /// time. A route with no valid schedule is priced from now.
    static func pricingDeparture(now: Date, zone: TimeZone, schedule: SherlaneUsualSchedule?) -> Date {
        guard let schedule, (1...127).contains(schedule.days), let time = schedule.leaveTime else { return now }
        let calendar = calendar(zone)
        let today = calendar.startOfDay(for: now)
        if let leave = wall(time.hour, time.minute, on: today, calendar), leave > now { return leave }
        for offset in 1...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  schedule.runs(onCalendarWeekday: calendar.component(.weekday, from: day)),
                  let leave = wall(time.hour, time.minute, on: day, calendar) else { continue }
            return leave
        }
        return now
    }

    /// The legs moved so the first starts at `firstStart`: each keeps its offset from the first departure.
    static func retime(_ legs: [SherlaneLeg], firstStart: Date) -> [SherlaneLeg] {
        guard let start = legs.first?.startDate else { return legs }
        let shift = firstStart.timeIntervalSince(start)
        return legs.map { $0.shifted(by: shift) }
    }
}

// MARK: - What a check says

/// Whether a usual route's line is still in the timetable, as the map's usual-status answer says.
enum UsualLineState: String, Sendable {
    case found = "Found"
    case notFound = "NotFound"
    case notAsked = "NotAsked"
}

/// What a usual route's stop is now.
enum UsualStationKind: String, Sendable {
    case active = "Active"
    case replaced = "Replaced"
    case retired = "Retired"
    case gone = "Gone"
    case unknown = "Unknown"
    case notAsked = "NotAsked"
}

struct UsualStationFact: Equatable, Sendable {
    let kind: UsualStationKind
    let name: String
    var successorName: String? = nil
}

/// The recorded cancellations of a leg's line today. A leg with no observable live data has none (nil), never zero.
struct UsualCancellationFact: Equatable, Sendable {
    let cancelled: Int
    let scheduled: Int
    let observable: Int
    let source: String
}

/// One leg as the status check read it, in the app's own words.
struct UsualLegFact: Equatable, Sendable {
    let lineLabel: String
    let agencyName: String
    let lineState: UsualLineState
    let from: UsualStationFact?
    let to: UsualStationFact?
    let alertsChecked: Bool
    let warnings: [String]
    let cancellations: UsualCancellationFact?
}

/// One line of a card's status. Warning lines get the warning colour.
struct UsualStatusLine: Equatable, Sendable {
    let text: String
    let warning: Bool
}

/// One thing a check found, keyed for the once-per-change rule.
struct UsualCheckItem: Equatable, Sendable {
    let key: String
    let text: String
}

/// One ticket's price: product, name, state and amount.
struct UsualPriceFact: Equatable, Sendable {
    let productId: Int
    let name: String
    let state: String
    let amount: Decimal?
    let currency: String
}

/// A ticket whose price differs from the saved one, in the same currency.
struct UsualPriceChange: Equatable, Sendable {
    let name: String
    let was: Decimal
    let now: Decimal
    let currency: String
    let productId: Int
}

enum UsualRouteRules {
    /// A card whose check is older than this is checked again while it is on screen.
    static let staleAfter: TimeInterval = 3 * 60
    /// The most usual routes a rider keeps (`USUAL_ROUTE_LIMIT`).
    static let limit = 10

    static func isStale(_ checkedAt: Date?, now: Date) -> Bool {
        guard let checkedAt else { return true }
        return now.timeIntervalSince(checkedAt) > staleAfter
    }

    /// "tram 2": the mode in lower case and the line, or the mode alone when no line is known.
    static func lineLabel(_ leg: SherlaneLeg) -> String {
        let mode = leg.mode.trimmingCharacters(in: .whitespaces).lowercased()
        let line = (leg.routeShortName ?? leg.tripShortName ?? "").trimmingCharacters(in: .whitespaces)
        return [mode, line].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// A leg the map can check: transit, an agency id, and a line, a train number or a station id.
    static func isCheckable(_ leg: SherlaneLeg) -> Bool {
        func has(_ text: String?) -> Bool { !(text?.trimmingCharacters(in: .whitespaces).isEmpty ?? true) }
        return leg.isTransit && has(leg.operatorGlobalId)
            && (has(leg.routeShortName) || has(leg.tripShortName) || has(leg.fromStationGlobalId) || has(leg.toStationGlobalId))
    }

    /// The lines of one leg's status. A line the map did not check is never "no changes"; a line not in the timetable says so
    /// and stops there; "No changes" only when every fact is clean, with "(timetable only, no live data)" when no live count.
    static func legLines(_ leg: UsualLegFact) -> [UsualStatusLine] {
        let label = leg.lineLabel.trimmingCharacters(in: .whitespaces)
        if leg.lineState == .notFound {
            return [UsualStatusLine(text: L10n.f("%@ is no longer in the timetable. Plan the trip again and save a new usual route.",
                                                 capitalised(label)), warning: true)]
        }
        var lines: [UsualStatusLine] = []
        if !leg.alertsChecked {
            lines.append(UsualStatusLine(text: L10n.f("Alerts for %@ couldn't be read just now", lineOrRoute(label)), warning: true))
        }
        for warning in leg.warnings where !warning.trimmingCharacters(in: .whitespaces).isEmpty {
            lines.append(UsualStatusLine(text: warning, warning: true))
        }
        for stop in [leg.from, leg.to].compactMap({ $0 }) {
            if let text = stationText(stop) { lines.append(UsualStatusLine(text: text, warning: true)) }
        }
        if let cancellations = leg.cancellations, cancellations.cancelled > 0 {
            lines.append(UsualStatusLine(text: cancellationText(label, cancellations), warning: true))
        }
        if lines.isEmpty, leg.alertsChecked {
            // The operator is named only when the map or the saved price gave one; it is never invented.
            let agency = leg.agencyName.trimmingCharacters(in: .whitespaces)
            var text: String
            switch (!label.isEmpty, !agency.isEmpty) {
            case (true, true): text = L10n.f("No changes reported for %1$@ today (%2$@)", label, agency)
            case (true, false): text = L10n.f("No changes reported for %@ today", label)
            case (false, true): text = L10n.f("No changes reported by %@ today", agency)
            case (false, false): text = L10n.t("No changes reported today")
            }
            if leg.cancellations == nil { text += " " + L10n.t("(timetable only, no live data)") }
            lines.append(UsualStatusLine(text: text, warning: false))
        }
        return lines
    }

    static func statusLines(_ legs: [UsualLegFact]) -> [UsualStatusLine] {
        legs.flatMap(legLines)
    }

    /// The status line of a check that failed: never a "no changes" line.
    static func failedStatus(_ lineLabel: String) -> UsualStatusLine {
        UsualStatusLine(text: L10n.f("Couldn't check %@ just now", lineOrRoute(lineLabel.trimmingCharacters(in: .whitespaces))), warning: true)
    }

    /// What a check found that a rider should hear about once: a line not in the timetable, each warning, a stop closed, gone
    /// or moved, and the day's cancellations (keyed by the local day, so a new day counts again).
    static func items(_ legs: [UsualLegFact], day: String) -> [UsualCheckItem] {
        var items: [UsualCheckItem] = []
        for fact in legs {
            if fact.lineState == .notFound {
                items.append(UsualCheckItem(key: "line|" + fact.lineLabel, text: legLines(fact)[0].text))
                continue
            }
            for warning in fact.warnings where !warning.trimmingCharacters(in: .whitespaces).isEmpty {
                items.append(UsualCheckItem(key: "warn|" + warning, text: warning))
            }
            for stop in [fact.from, fact.to].compactMap({ $0 }) {
                if let text = stationText(stop) {
                    items.append(UsualCheckItem(key: "stop|\(stop.name)|\(stop.kind.rawValue)", text: text))
                }
            }
            if let cancellations = fact.cancellations, cancellations.cancelled > 0 {
                items.append(UsualCheckItem(key: "cancel|\(fact.lineLabel)|\(day)", text: cancellationText(fact.lineLabel, cancellations)))
            }
        }
        return items
    }

    /// "Tram 2 → Bus 109 · Trg bana Jelačića → Savski most": the lines, then the two ends.
    static func summary(lineLabels: [String], from: String?, to: String?) -> String {
        func join(_ parts: [String]) -> String {
            parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " → ")
        }
        let lines = join(lineLabels.map(capitalised))
        let stops = join([from ?? "", to ?? ""])
        return lines.isEmpty ? stops : stops.isEmpty ? lines : "\(lines) · \(stops)"
    }

    /// "3 of 12 runs of tram 2 cancelled today (ZET's live data)": the count's own source is named.
    static func cancellationText(_ label: String, _ c: UsualCancellationFact) -> String {
        L10n.f("%1$lld of %2$lld runs of %3$@ cancelled today (%4$@'s live data)", c.cancelled, c.scheduled, lineOrRoute(label), c.source)
    }

    /// The warning about a stop that is closed, gone or moved; nil when it is fine or its state is not known.
    static func stationText(_ stop: UsualStationFact) -> String? {
        let name = stop.name.trimmingCharacters(in: .whitespaces)
        switch stop.kind {
        case .retired: return L10n.f("%@ is closed", name)
        case .gone: return L10n.f("%@ is no longer in the timetable", name)
        case .replaced:
            guard let successor = stop.successorName?.trimmingCharacters(in: .whitespaces), !successor.isEmpty else { return nil }
            return L10n.f("%1$@: now %2$@", name, successor)
        default: return nil
        }
    }

    // MARK: Prices

    /// The tickets whose price changed since the save: priced in both answers, same currency, a different amount, matched by
    /// product. An unknown, failed or missing price is never a change, and neither is a currency difference.
    static func priceChanges(saved: [UsualPriceFact], now: [UsualPriceFact]) -> [UsualPriceChange] {
        var current: [Int: UsualPriceFact] = [:]
        for fact in now where current[fact.productId] == nil { current[fact.productId] = fact }
        var changes: [UsualPriceChange] = []
        for before in saved {
            guard isPriced(before), let after = current[before.productId], isPriced(after),
                  before.currency.caseInsensitiveCompare(after.currency) == .orderedSame,
                  let was = before.amount, let new = after.amount, was != new else { continue }
            changes.append(UsualPriceChange(name: after.name, was: was, now: new, currency: after.currency, productId: after.productId))
        }
        return changes
    }

    /// The price facts of an answer; tickets without a product id cannot be matched and are left out.
    static func priceFacts(_ response: SherlanePriceResponse?) -> [UsualPriceFact] {
        (response?.tickets ?? []).compactMap { ticket in
            guard let product = ticket.productId else { return nil }
            return UsualPriceFact(productId: product, name: ticket.nameEn ?? ticket.schemeName ?? "", state: ticket.priceState,
                                  amount: ticket.amount, currency: ticket.currency ?? "EUR")
        }
    }

    /// "Price changed: €1.59 → €1.99 (ZET 60-minute ticket)".
    static func priceLine(_ change: UsualPriceChange) -> String {
        L10n.f("Price changed: %1$@ → %2$@ (%3$@)", SherlaneMoney.text(change.was, change.currency),
               SherlaneMoney.text(change.now, change.currency), change.name)
    }

    static func priceItems(_ changes: [UsualPriceChange]) -> [UsualCheckItem] {
        changes.map { UsualCheckItem(key: "price|\($0.productId)|\($0.now)", text: priceLine($0)) }
    }

    private static func isPriced(_ fact: UsualPriceFact) -> Bool {
        fact.state == "Priced" && fact.amount != nil
    }

    // MARK: Schedule text and notifications

    /// "Weekdays at 07:30, warns 1 h before", or "No schedule".
    static func scheduleSummary(_ schedule: SherlaneUsualSchedule?, calendar: Calendar = .current) -> String {
        guard let schedule, schedule.isValid else { return L10n.t("No schedule") }
        let daysText: String
        switch schedule.days {
        case SherlaneUsualSchedule.weekdays: daysText = L10n.t("Weekdays")
        case SherlaneUsualSchedule.everyDay: daysText = L10n.t("Every day")
        default:
            let names = calendar.shortWeekdaySymbols
            daysText = SherlaneUsualSchedule.weekOrder.filter { schedule.runs(onCalendarWeekday: $0) }
                .map { names[$0 - 1] }.joined(separator: ", ")
        }
        let base = L10n.f("%1$@ at %2$@", daysText, schedule.leaveAt)
        guard schedule.notify else { return base }
        return L10n.f("%1$@, warns %2$@", base, leadText(schedule.leadMinutes))
    }

    static func leadText(_ minutes: Int) -> String {
        switch minutes {
        case 30: return L10n.t("30 min before")
        case 60: return L10n.t("1 h before")
        default: return L10n.t("2 h before")
        }
    }

    /// The notification's title: "Work (tram 2)".
    static func notificationTitle(name: String, legs: [SherlaneLeg]) -> String {
        let label = legs.first(where: \.isTransit).map(lineLabel) ?? ""
        return label.isEmpty ? name : L10n.f("%1$@ (%2$@)", name, label)
    }

    /// One notification's body: at most two items, then "and N more", then "Checked 07:02". An evening check says
    /// "Tomorrow:" before each item.
    static func notificationBody(_ texts: [String], kind: UsualCheckKind, checkedAt: String) -> String {
        let shown = texts.map { kind == .evening ? L10n.f("Tomorrow: %@", $0) : $0 }
        var lines = Array(shown.prefix(2))
        if shown.count > 2 { lines.append(L10n.f("and %lld more", shown.count - 2)) }
        lines.append(L10n.f("Checked %@", checkedAt))
        return lines.joined(separator: "\n")
    }

    private static func lineOrRoute(_ label: String) -> String {
        label.isEmpty ? L10n.t("this route") : label
    }

    static func capitalised(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }
}

// MARK: - Told once

/// The once-per-change rules: a change is told once, keyed by its route and item. An item seen within the last 14 days is not
/// told again; an older one is forgotten. Pure: the caller keeps the map.
enum UsualRouteNotified {
    static let expiryDays = 14

    static func key(_ routeId: String, _ itemKey: String) -> String { routeId + "|" + itemKey }

    static func isExpired(_ seen: Date, now: Date) -> Bool {
        now.timeIntervalSince(seen) > Double(expiryDays) * 24 * 3600
    }

    /// The item keys of one route not told yet (never seen, or seen and since forgotten). Repeats count once, in order.
    static func unseen(_ seen: [String: Date], routeId: String, itemKeys: [String], now: Date) -> [String] {
        var fresh: [String] = []
        var listed = Set<String>()
        for item in itemKeys {
            let k = key(routeId, item)
            guard listed.insert(k).inserted else { continue }
            if let first = seen[k], !isExpired(first, now: now) { continue }
            fresh.append(item)
        }
        return fresh
    }

    /// Records the item keys as told. An item keeps the day it was first seen; the forgotten ones are dropped.
    static func remember(_ seen: inout [String: Date], routeId: String, itemKeys: [String], now: Date) {
        for item in itemKeys {
            let k = key(routeId, item)
            if let first = seen[k], !isExpired(first, now: now) { continue }
            seen[k] = now
        }
        seen = seen.filter { !isExpired($0.value, now: now) }
    }
}

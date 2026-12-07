// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import UserNotifications

/// A usual route's weekly schedule (`UsualScheduleDto`): weekdays as a bitmask (Monday 1 … Sunday 64), the wall-clock time the
/// rider usually leaves ("HH:mm", in the first transit leg's zone), the lead before it (30, 60 or 120 minutes), and whether
/// the phone notifies about changes.
struct SherlaneUsualSchedule: Codable, Equatable, Sendable {
    var days: Int
    var leaveAt: String
    var leadMinutes: Int
    var notify: Bool

    static let leadChoices = [30, 60, 120]
    /// The check at 20:00 the evening before a run.
    static let eveningHour = 20

    /// The rules the server checks too (`USUAL_SCHEDULE_INVALID`): weekdays 1 to 127, a valid time, a lead of 30, 60 or 120.
    var isValid: Bool {
        (1...127).contains(days) && leaveTime != nil && Self.leadChoices.contains(leadMinutes)
    }

    /// The leave time as hour and minute, or nil when `leaveAt` is not "HH:mm".
    var leaveTime: (hour: Int, minute: Int)? {
        let parts = leaveAt.split(separator: ":")
        guard parts.count == 2, parts[0].count == 2, parts[1].count == 2,
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return (hour, minute)
    }

    /// Whether the route runs on a weekday, given `Calendar`'s weekday (1 = Sunday … 7 = Saturday).
    func runs(onCalendarWeekday weekday: Int) -> Bool {
        days & Self.bit(forCalendarWeekday: weekday) != 0
    }

    /// The bit of a `Calendar` weekday: Monday 1, Tuesday 2 … Sunday 64.
    static func bit(forCalendarWeekday weekday: Int) -> Int {
        1 << ((weekday + 5) % 7)
    }
}

/// When the phone checks a usual route: at its lead before each leave time, and at 20:00 the evening before. Pure: the calendar
/// (and so the zone) is the caller's.
enum SherlaneUsualTiming {
    enum CheckKind: Equatable, Sendable {
        case beforeLeave
        case eveningBefore
    }

    struct Check: Equatable, Sendable {
        let kind: CheckKind
        let fireAt: Date
        let leaveAt: Date
    }

    /// Every check after `now` in the next `days` days (counting from today's start), earliest first.
    static func checks(for schedule: SherlaneUsualSchedule, from now: Date, days: Int = 8, calendar: Calendar) -> [Check] {
        guard schedule.isValid, let time = schedule.leaveTime else { return [] }
        let today = calendar.startOfDay(for: now)
        var result: [Check] = []
        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  schedule.runs(onCalendarWeekday: calendar.component(.weekday, from: day)),
                  let leave = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day),
                  let eveningDay = calendar.date(byAdding: .day, value: -1, to: day),
                  let evening = calendar.date(bySettingHour: SherlaneUsualSchedule.eveningHour, minute: 0, second: 0, of: eveningDay)
            else { continue }
            let lead = leave.addingTimeInterval(-Double(schedule.leadMinutes) * 60)
            if lead > now {
                result.append(Check(kind: .beforeLeave, fireAt: lead, leaveAt: leave))
            }
            if evening > now {
                result.append(Check(kind: .eveningBefore, fireAt: evening, leaveAt: leave))
            }
        }
        return result.sorted { $0.fireAt < $1.fireAt }
    }

    static func identifierPrefix(routeID: Int) -> String {
        "sherlane.usual.\(routeID)."
    }

    static func identifier(routeID: Int, check: Check) -> String {
        "\(identifierPrefix(routeID: routeID))\(check.kind == .beforeLeave ? "lead" : "evening").\(Int(check.fireAt.timeIntervalSince1970))"
    }
}

/// Each change to a usual route is notified once. The ledger keeps the signatures of the changes already told (on the device).
enum SherlaneUsualChangeLedger {
    static let key = "publit.sherlane.usualChangesNotified.v1"

    /// True the first time `signature` is seen for `routeID`; it is recorded, so the same change is not told twice.
    @discardableResult
    static func markIfNew(routeID: Int, signature: String, defaults: UserDefaults = .standard) -> Bool {
        var seen = Set(defaults.stringArray(forKey: key) ?? [])
        let entry = "\(routeID)|\(signature)"
        guard !seen.contains(entry) else { return false }
        seen.insert(entry)
        defaults.set(Array(seen).sorted(), forKey: key)
        return true
    }
}

/// Schedules a usual route's checks as local notifications. Replaces the route's earlier ones, so an edit never leaves two.
enum SherlaneUsualNotifier {
    static func reschedule(route: SherlaneJourney, zone: TimeZone, now: Date = .now, center: UNUserNotificationCenter = .current()) async {
        let prefix = SherlaneUsualTiming.identifierPrefix(routeID: route.id)
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })

        guard let schedule = route.usualSchedule, schedule.notify else { return }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        for check in SherlaneUsualTiming.checks(for: schedule, from: now, calendar: calendar) {
            let interval = check.fireAt.timeIntervalSince(now)
            guard interval > 1 else { continue }
            let content = UNMutableNotificationContent()
            content.title = route.name
            content.body = check.kind == .beforeLeave
                ? L10n.t("Checking your usual route before you leave.")
                : L10n.t("Your usual route is checked for tomorrow.")
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let request = UNNotificationRequest(
                identifier: SherlaneUsualTiming.identifier(routeID: route.id, check: check),
                content: content,
                trigger: trigger)
            try? await center.add(request)
        }
    }

    static func remove(routeID: Int, center: UNUserNotificationCenter = .current()) async {
        let prefix = SherlaneUsualTiming.identifierPrefix(routeID: routeID)
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation
import UserNotifications

/// Smart Commute (#444) notifications: up to two hours before a commute's arrival time Publit looks for its
/// connection (one route search per commute and check; when the app opens and in iOS's background refresh).
/// The first look schedules "Leave at …" ten minutes before leaving; later looks tell when the first ride
/// is late or cancelled, with a better connection when there is one (`CommuteWatch` decides). Only with
/// notifications allowed; tapping opens the connection.
enum CommuteMonitor {
    static func identifier(_ connectionId: String) -> String { "commute|\(connectionId)" }

    /// Saved connections, read straight from storage (the background task has no store).
    static func connections(_ defaults: UserDefaults = .standard) -> [SavedConnection] {
        defaults.data(forKey: "publit.connections.v1").flatMap { try? JSONDecoder().decode([SavedConnection].self, from: $0) } ?? []
    }

    /// Commutes with notifications whose connection is still saved.
    static func watched(_ defaults: UserDefaults = .standard) -> [(SavedConnection, Commute)] {
        let commutes = CommuteStore.loadCommutes(defaults)
        return connections(defaults).compactMap { c in commutes[c.id].flatMap { $0.alerts && !$0.weekdays.isEmpty ? (c, $0) : nil } }
    }

    /// When the next background check is worth it: the start of the next commute window (nil without commutes).
    static func nextCheck(now: Date = .now) -> Date? {
        watched().compactMap { _, commute in
            CommuteSchedule.next(commute, after: now).map { $0.addingTimeInterval(-CommuteSchedule.window) }
        }.min().map { max($0, now) }
    }

    /// Looks at every commute that is on now. Returns how many notifications were posted or scheduled.
    @discardableResult
    static func check(now: Date = .now) async -> Int {
        let list = watched()
        guard !list.isEmpty else { return 0 }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return 0 }
        var posted = 0
        var snapshots = CommuteStore.snapshots()
        for (connection, commute) in list {
            guard let target = CommuteSchedule.active(commute, now: now) else { continue }
            // Told already and nothing left to watch (gone): no search.
            if let s = snapshots[connection.id], s.target == target, s.departure < now.addingTimeInterval(-60) { continue }
            let res = try? await PlanBudget.$extra.withValue(true) {
                try await TransitousClient.shared.plan(from: connection.from.coordinate, to: connection.to.coordinate,
                                                       time: target, arriveBy: true,
                                                       stops: PlanStops(from: connection.from.stopId, to: connection.to.stopId))
            }
            guard let routes = res?.itineraries, !routes.isEmpty else { continue }
            let old = snapshots[connection.id]
            let outcome = CommuteWatch.decide(previous: old, routes: routes, target: target, now: now)
            snapshots[connection.id] = outcome.snapshot
            CommuteStore.saveSnapshot(outcome.snapshot, for: connection.id)
            let route = outcome.route.flatMap { id in routes.first { $0.id == id } }
            if let notice = outcome.notice {
                if await post(notice, connection: connection, routes: routes, previous: old, route: route, now: now) { posted += 1 }
            }
        }
        return posted
    }

    private static func post(_ notice: CommuteWatch.Notice, connection: SavedConnection, routes: [Itinerary],
                             previous: CommuteSnapshot?, route: Itinerary?, now: Date) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.sound = .default
        content.interruptionLevel = .active
        content.threadIdentifier = "commute"
        if let route {
            content.userInfo = ["url": DeepLink.route(SharedRoute(route, fromName: connection.from.name, toName: connection.to.name)).url.absoluteString]
        }
        switch notice {
        case .leave:
            guard let route else { return false }
            content.title = L10n.f("Leave at %@ for %@", Fmt.time(route.startTime, tz: route.legs.first?.from.tz), connection.to.name)
            content.body = rideText(route)
            // Ten minutes before leaving; at once when that is past.
            let fire = max(now.addingTimeInterval(5), route.startTime.addingTimeInterval(-CommuteSchedule.leaveLead))
            try? await center.add(request(identifier(connection.id), content, at: fire))
            return true
        case .late(let minutes, _):
            content.title = L10n.f("%@ is %lld min late", previous?.line ?? "", minutes)
            content.body = route.map(insteadText) ?? ""
        case .cancelled:
            content.title = L10n.f("%@ at %@ is cancelled", previous?.line ?? "", previous.map { Fmt.time($0.scheduledDeparture) } ?? "")
            content.body = route.map(insteadText) ?? L10n.t("No other connection arrives in time.")
        }
        try? await center.add(UNNotificationRequest(identifier: "\(identifier(connection.id))|news|\(Int(now.timeIntervalSince1970))", content: content, trigger: nil))
        // The pending "leave" notification was for the old ride: gone, unless a new connection takes its place.
        cancel(connection.id)
        // The "leave" notification follows the connection to take now.
        if let route, route.startTime.addingTimeInterval(-CommuteSchedule.leaveLead) > now {
            let leave = UNMutableNotificationContent()
            leave.title = L10n.f("Leave at %@ for %@", Fmt.time(route.startTime, tz: route.legs.first?.from.tz), connection.to.name)
            leave.body = rideText(route)
            leave.sound = .default
            leave.interruptionLevel = .active
            leave.threadIdentifier = "commute"
            leave.userInfo = content.userInfo
            try? await center.add(request(identifier(connection.id), leave, at: route.startTime.addingTimeInterval(-CommuteSchedule.leaveLead)))
        }
        return true
    }

    /// "U1 at 7:58 from Karlsplatz, arrive 8:24."
    static func rideText(_ route: Itinerary) -> String {
        guard let ride = route.firstTransitLeg else { return L10n.f("Arrive at %@", Fmt.time(route.endTime, tz: route.legs.last?.to.tz)) }
        return L10n.f("%@ at %@ from %@, arrive %@.", ride.lineName, Fmt.time(ride.startTime, tz: ride.from.tz), ride.from.name,
                      Fmt.time(route.endTime, tz: route.legs.last?.to.tz))
    }

    /// "Leave at 7:48: U4 at 7:55 from Karlsplatz, arrive 8:26."
    static func insteadText(_ route: Itinerary) -> String {
        L10n.f("Leave at %@: %@", Fmt.time(route.startTime, tz: route.legs.first?.from.tz), rideText(route))
    }

    static func cancel(_ connectionId: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier(connectionId)])
    }

    private static func request(_ id: String, _ content: UNNotificationContent, at date: Date) -> UNNotificationRequest {
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return UNNotificationRequest(identifier: id, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
    }
}

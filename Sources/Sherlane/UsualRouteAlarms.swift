// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import UserNotifications
#if canImport(BackgroundTasks)
import BackgroundTasks
#endif

/// The usual routes' checks on iPhone, as the Sherlane app did them (MAUI `IosUsualRouteAlarms`). One background refresh is
/// asked for the earliest next check of all routes, and iOS decides when it runs: near that time, usually, never exactly.
/// Each run, and every app open, checks each route whose last due check (the lead before the leave time, or 20:00 the
/// evening before) has not run yet, and posts one notification per route with the changes not told before.
///
/// A check the map could not answer is not marked as run, so the next run or open retries it, and nothing is said; a check
/// more than 12 hours late is marked as run without a notification (its trip has begun or ended). A failed price check is
/// never a change. Nothing is reported as clear when a check failed.
@MainActor
final class UsualRouteAlarms {
    static let shared = UsualRouteAlarms()

    /// The BGTaskScheduler identifier; listed in Info.plist under `BGTaskSchedulerPermittedIdentifiers`.
    nonisolated static let taskId = "io.github.elija7580.publit.usualroutes"
    /// A check later than this is not told: its trip has begun or ended.
    static let staleAfter: TimeInterval = 12 * 3600
    /// The longest one route's check may take in a run. Background runs are short, so a slow check is a failed one.
    nonisolated static let checkLimit: Duration = .seconds(20)

    private static let ranKeyPrefix = "usual.ios.ran."
    private static let notifiedKey = "usual.notified"

    private let defaults: UserDefaults
    private var running = false

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// Runs every route's due check that has not run yet, then asks for the next background run. One run at a time: a
    /// background run and an app open may meet.
    func runDueChecks(routes: [UsualRoute], now: Date = .now) async {
        guard !running else { return }
        running = true
        defer { running = false }
        for route in routes {
            await run(route, now: now)
        }
        scheduleNext(routes: routes, now: now)
    }

    /// The background refresh and app opens: every route kept on this iPhone.
    static func runDueChecksForStoredRoutes() async {
        await shared.runDueChecks(routes: UsualRouteStore.shared.routes)
    }

    /// Asks iOS for one background run at the earliest next check of the routes, or cancels it when none has a check.
    func scheduleNext(routes: [UsualRoute], now: Date = .now) {
        #if canImport(BackgroundTasks) && os(iOS)
        let earliest = routes.compactMap { UsualRouteSchedule.timing(of: $0) }
            .compactMap { UsualRouteSchedule.next($0, now: now)?.at }
            .min()
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.taskId)
        guard let earliest else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.taskId)
        request.earliestBeginDate = earliest
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            HangLog.shared.note("usual routes: background check not armed: \(error.localizedDescription)")
        }
        #endif
    }

    /// Forgets what was run and told (a deleted route keeps nothing behind).
    func forget(routeId: String) {
        defaults.removeObject(forKey: Self.ranKeyPrefix + routeId)
        var seen = notified()
        seen = seen.filter { !$0.key.hasPrefix(routeId + "|") }
        defaults.set(seen.mapValues { $0.timeIntervalSince1970 }, forKey: Self.notifiedKey)
    }

    /// Whether notifications may be posted now.
    static func notificationsAllowed() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }

    /// Asks for the permission (Alert, Sound) when it was never asked. Returns whether notifications may be posted.
    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        }
        return settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }

    // MARK: One route

    private func run(_ route: UsualRoute, now: Date) async {
        guard let timing = UsualRouteSchedule.timing(of: route),
              let due = UsualRouteSchedule.lastDue(timing, now: now), !hasRun(route.id, due.at) else { return }
        if now.timeIntervalSince(due.at) > Self.staleAfter {
            markRan(route.id, due.at)
            return
        }
        let answered = await withTaskGroup(of: Bool?.self) { group -> Bool in
            group.addTask { await self.check(route, timing: timing, check: due, now: now) }
            group.addTask {
                try? await Task.sleep(for: Self.checkLimit)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? false
        }
        if answered { markRan(route.id, due.at) }
    }

    /// One check. True when it answered (with or without changes); false when it failed and must be retried.
    private func check(_ route: UsualRoute, timing: UsualTiming, check: UsualCheck, now: Date) async -> Bool {
        let window = UsualRouteSchedule.window(for: check, now: now, zone: timing.zone)
        let status = await UsualRouteChecker.status(route, now: now, from: window.from, to: window.to)
        guard status.ok else { return false }
        // A price that failed is no change; it never adds an item.
        let price = await UsualRouteChecker.price(route, now: now)
        let items = status.items + (price.ok ? UsualRouteRules.priceItems(price.changes) : [])

        var seen = notified()
        let keys = items.map(\.key)
        let fresh = Set(UsualRouteNotified.unseen(seen, routeId: route.id, itemKeys: keys, now: now))
        UsualRouteNotified.remember(&seen, routeId: route.id, itemKeys: keys, now: now)
        defaults.set(seen.mapValues { $0.timeIntervalSince1970 }, forKey: Self.notifiedKey)
        guard !fresh.isEmpty else { return true }

        let texts = items.filter { fresh.contains($0.key) }.map(\.text)
        let content = UNMutableNotificationContent()
        content.title = UsualRouteRules.notificationTitle(name: route.name, legs: route.legs)
        content.body = UsualRouteRules.notificationBody(texts, kind: check.kind, checkedAt: Fmt.time(now, tz: nil))
        content.sound = .default
        content.threadIdentifier = "usual-route-\(route.id)"
        let request = UNNotificationRequest(identifier: "usualroute:\(route.id):\(Int(now.timeIntervalSince1970))",
                                            content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            HangLog.shared.note("usual routes: notification not posted: \(error.localizedDescription)")
        }
        return true
    }

    private func notified() -> [String: Date] {
        let raw = defaults.dictionary(forKey: Self.notifiedKey) as? [String: Double] ?? [:]
        return raw.mapValues { Date(timeIntervalSince1970: $0) }
    }

    private func hasRun(_ routeId: String, _ at: Date) -> Bool {
        let ran = defaults.double(forKey: Self.ranKeyPrefix + routeId)
        return ran > 0 && ran >= at.timeIntervalSince1970
    }

    private func markRan(_ routeId: String, _ at: Date) {
        defaults.set(at.timeIntervalSince1970, forKey: Self.ranKeyPrefix + routeId)
    }
}

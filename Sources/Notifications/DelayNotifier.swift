// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation
import UserNotifications

/// "Your train is N min late" (#509) for saved trips and the started one: `DelayWatch` decides after each live refresh
/// of a trip, this shows, updates and takes back the notifications. Only when notifications are already allowed (this
/// never asks) and Settings → Notifications → "Delays on your trips" is not off. Nothing leaves the device.
@MainActor
enum DelayNotifier {
    private static let memoryKey = "delayAlertsTold"

    static var threshold: Int {
        DelayWatch.threshold(stored: UserDefaults.standard.object(forKey: DelayWatch.defaultsKey) as? Int)
    }

    static func isAllowed() async -> Bool {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional || status == .ephemeral
    }

    // MARK: Which trips

    private static func window(_ trip: SavedTrip, in trips: TripStore) -> DelayWatch.Window {
        DelayWatch.Window(id: trip.id, start: trip.startTime, end: trip.endTime,
                          endedByHand: trip.followLive == false && trips.activeTripId != trip.id)
    }

    private static func windows(_ trips: TripStore) -> [DelayWatch.Window] {
        trips.trips.filter { !trips.pendingRemoval.contains($0.id) }.map { window($0, in: trips) }
    }

    /// Trips that begin soon or are under way, looked at while Publit is closed (one live refresh each).
    static func dueTrips(_ trips: TripStore, now: Date = .now) async -> Set<String> {
        guard threshold > 0, await isAllowed() else { return [] }
        return Set(DelayWatch.due(windows(trips), now: now).map(\.id))
    }

    /// When the background check is worth it for a saved trip.
    static func nextCheck(_ trips: TripStore, now: Date = .now) -> Date? {
        threshold > 0 ? DelayWatch.nextCheck(windows(trips), last: now, now: now) : nil
    }

    // MARK: Messages

    /// After a live refresh of `trip` was stored.
    static func follow(_ trip: SavedTrip, in trips: TripStore, now: Date = .now) async {
        guard await isAllowed(), window(trip, in: trips).isOn(now) else { return }
        let it = trip.itinerary
        let changes = SmartRouting.changes(it, at: now)
        // Change alerts and other ways are only looked for on a trip that is followed.
        let followed = trips.activeTripId == trip.id || LiveTripActivity.isRunning(trip.id)
        let commutes = CommuteStore.loadCommutes(.standard), snapshots = CommuteStore.snapshots()
        let taken = DelayWatch.taken(it, changes: changes,
                                     changeAlerts: followed && SmartRouting.isEnabled && ChangeWatch.isEnabled,
                                     offer: RerouteStore.shared.suggestions[trip.id]?.reason,
                                     commutes: snapshots.filter { commutes[$0.key]?.alerts == true }.map(\.value), now: now)
        // Decided and noted in one step: two refreshes at the same time never tell the same delay twice.
        let out = DelayWatch.decide(tripId: trip.id, itinerary: it, threshold: threshold, memory: memory,
                                    taken: taken, throughRuns: DelayWatch.throughRuns(changes), now: now)
        memory = out.memory
        await show(out.actions, trip: trip)
    }

    /// Takes back what is shown about trips that were deleted, are over or were ended.
    static func tidy(_ trips: TripStore, now: Date = .now) {
        let keep = threshold > 0 ? Set(windows(trips).filter { $0.isOn(now) }.map(\.id)) : []
        let old = memory
        guard !old.isEmpty else { return }
        let out = DelayWatch.forget(except: keep, memory: old)
        guard out.memory != old else { return }
        memory = out.memory
        remove(out.actions)
    }

    private static func remove(_ actions: [DelayWatch.Action]) {
        let ids = actions.compactMap { action -> String? in
            if case .remove(let key) = action { return key }
            return nil
        }
        if !ids.isEmpty { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids) }
    }

    private static func show(_ actions: [DelayWatch.Action], trip: SavedTrip) async {
        guard !actions.isEmpty else { return }
        remove(actions)
        let center = UNUserNotificationCenter.current()
        for action in actions {
            switch action {
            case .alert(let key, let notice):
                await post(key, notice, trip: trip, quiet: false)
            case .update(let key, let notice):
                // Swiped away: it stays away until there is news.
                guard await center.deliveredNotifications().contains(where: { $0.request.identifier == key }) else { continue }
                await post(key, notice, trip: trip, quiet: true)
            case .remove: break
            }
        }
    }

    private static func post(_ key: String, _ notice: DelayWatch.Notice, trip: SavedTrip, quiet: Bool) async {
        guard let leg = trip.itinerary.transitLegs.first(where: { DelayWatch.key(trip.id, $0) == key }) else { return }
        let content = UNMutableNotificationContent()
        content.title = DelayWatch.title(notice, leg: leg)
        content.body = DelayWatch.body(notice, leg: leg)
        content.sound = quiet ? nil : .default
        content.interruptionLevel = quiet ? .passive : .active
        content.userInfo = ["url": trip.deepLink.absoluteString]
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: key, content: content, trigger: nil))
    }

    // MARK: State

    private static var memory: DelayWatch.Memory {
        get {
            UserDefaults.standard.data(forKey: memoryKey)
                .flatMap { try? JSONDecoder().decode(DelayWatch.Memory.self, from: $0) } ?? [:]
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: memoryKey) }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation
import CoreLocation
import Observation
import UserNotifications

/// On board a started trip: "Wrong vehicle?" (#235) and "Missed your stop?" (#236). Keeps the last
/// minutes of location fixes of the ride in memory (never stored, never sent), lets `RideCheck`
/// decide, shows the result on the live trip screen and sends one notification per ride and kind
/// (on a paired Apple Watch it appears like every other notification of the iPhone). It runs only
/// while the location already follows the trip for the get-off alert, and can be turned off in
/// Settings → Started trips.
@MainActor
@Observable
final class RideWatch {
    static let shared = RideWatch()
    static let enabledKey = "rideCheck"
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    /// What the live trip screen shows.
    struct Notice: Equatable {
        let rideKey: String
        let legIndex: Int
        let verdict: RideCheck.Verdict
        let lineName: String
        let exitName: String
        /// The vehicle's next stop after the exit, when known.
        let nextStop: String?

        var title: String { RideCheck.title(verdict) }
        var message: String { RideCheck.message(verdict, lineName: lineName, exit: exitName, next: nextStop) }
    }

    /// By trip ID: only mismatches and riding past the stop.
    private(set) var notices: [String: Notice] = [:]

    @ObservationIgnored private var track: [RideCheck.Fix] = []
    @ObservationIgnored private var trackKey = ""
    @ObservationIgnored private var streak: RideCheck.Streak?
    /// The vehicle's whole trip, by ride key (for the stops after the exit and "Plan from this vehicle").
    @ObservationIgnored private var vehicles: [String: Leg] = [:]
    @ObservationIgnored private var loading: Set<String> = []
    /// Notices closed by hand ("ride key|kind"): not shown again for that ride.
    @ObservationIgnored private var dismissed: Set<String> = []

    /// Fixes kept: the last ten minutes, at most this many.
    private static let keptSeconds: TimeInterval = 600
    private static let keptFixes = 120
    private static let confirmedKey = "rideCheckConfirmed"
    private static let alertedKey = "rideCheckAlerted"

    func notice(for tripId: String) -> Notice? { notices[tripId] }

    /// The vehicle's whole trip when it was loaded for this ride.
    func vehicle(_ rideKey: String) -> Leg? { vehicles[rideKey] }

    func handle(_ fix: CLLocation, trip: SavedTrip, now: Date = .now) async {
        guard Self.isEnabled, fix.horizontalAccuracy >= 0, now.timeIntervalSince(fix.timestamp) < 30 else { return }
        guard let index = RideCheck.activeRide(trip.itinerary, at: now) else {
            clear(trip.id)
            return
        }
        let leg = trip.itinerary.legs[index]
        let key = RideCheck.key(leg)
        if trackKey != key {
            trackKey = key
            track = []
            streak = nil
        }
        let point = LatLon(lat: fix.coordinate.latitude, lon: fix.coordinate.longitude)
        track = (track + [RideCheck.Fix(at: fix.timestamp, point: point, accuracy: fix.horizontalAccuracy)])
            .filter { now.timeIntervalSince($0.at) <= Self.keptSeconds }
            .suffix(Self.keptFixes)
            .map { $0 }

        var verdict = evaluate(leg, key: key, now: now)
        if case .pastExit = verdict, vehicles[key] == nil, let tripId = leg.tripId {
            // Which stops come after yours: the vehicle's whole trip, loaded once for this ride.
            await loadVehicle(tripId, key: key)
            verdict = evaluate(leg, key: key, now: now)
        }
        let held = RideCheck.hold(streak, verdict, now: now)
        streak = held.streak
        guard verdict.needsNotice else {
            // Back on the ride (or unsure): nothing to show any more.
            if verdict == .onRide { clear(trip.id) }
            return
        }
        guard held.settled, !dismissed.contains("\(key)|\(verdict.kind)") else { return }
        let notice = Notice(rideKey: key, legIndex: index, verdict: verdict, lineName: leg.lineName,
                            exitName: leg.to.name, nextStop: nextStop(after: verdict, key: key, leg: leg))
        if notices[trip.id] != notice { notices[trip.id] = notice }
        let alertId = "\(key)|\(verdict.kind)"
        guard !Self.wasAlerted(alertId) else { return }
        Self.markAlerted(alertId)
        await post(notice, trip: trip)
    }

    /// "I'm on this vehicle": no more warnings that it is the wrong one for this ride.
    func confirm(_ tripId: String) {
        guard let notice = notices[tripId] else { return }
        var list = UserDefaults.standard.stringArray(forKey: Self.confirmedKey) ?? []
        list.append(notice.rideKey)
        UserDefaults.standard.set(Array(list.suffix(50)), forKey: Self.confirmedKey)
        clear(tripId)
    }

    /// The notice is closed by hand (it comes back only for another ride).
    func dismiss(_ tripId: String) {
        if let notice = notices[tripId] { dismissed.insert("\(notice.rideKey)|\(notice.verdict.kind)") }
        clear(tripId)
    }

    func forget(_ tripId: String) {
        clear(tripId)
        track = []
        trackKey = ""
        streak = nil
    }

    // MARK: Private

    private func evaluate(_ leg: Leg, key: String, now: Date) -> RideCheck.Verdict {
        let after = vehicles[key].map { RideCheck.stopsAfter(leg, in: $0) } ?? []
        let verdict = RideCheck.verdict(track, ride: RideCheck.Ride(leg: leg, after: after), now: now)
        if verdict.isMismatch, Self.isConfirmed(key) { return .onRide }
        return verdict
    }

    private func nextStop(after verdict: RideCheck.Verdict, key: String, leg: Leg) -> String? {
        guard case .pastExit(let passed) = verdict, let vehicle = vehicles[key] else { return nil }
        let after = RideCheck.stopsAfter(leg, in: vehicle)
        return after.indices.contains(passed) ? after[passed].name : nil
    }

    private func loadVehicle(_ tripId: String, key: String) async {
        guard !loading.contains(key) else { return }
        loading.insert(key)
        defer { loading.remove(key) }
        do {
            let fresh = try await TransitousClient.shared.trip(id: tripId)
            if let leg = fresh.legs.first(where: \.isTransit) { vehicles[key] = leg }
        } catch {
            // Offline or not found: the check goes on without the stops after the exit.
            HangLog.shared.note("ride check: trip not loaded (\(error.localizedDescription))")
        }
    }

    private func clear(_ tripId: String) {
        if notices[tripId] != nil { notices[tripId] = nil }
    }

    private static func isConfirmed(_ key: String) -> Bool {
        (UserDefaults.standard.stringArray(forKey: confirmedKey) ?? []).contains(key)
    }

    private static func wasAlerted(_ id: String) -> Bool {
        (UserDefaults.standard.stringArray(forKey: alertedKey) ?? []).contains(id)
    }

    private static func markAlerted(_ id: String) {
        let list = (UserDefaults.standard.stringArray(forKey: alertedKey) ?? []) + [id]
        UserDefaults.standard.set(Array(list.suffix(50)), forKey: alertedKey)
    }

    /// Only when notifications are allowed already; this never asks. Tapping it opens the trip, where
    /// the notice offers "I'm on this vehicle", other routes from here and "Plan from this vehicle".
    private func post(_ notice: Notice, trip: SavedTrip) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.message + " " + (notice.verdict.isMismatch
            ? L10n.t("Tap to confirm your vehicle or find another way.")
            : L10n.t("Tap for routes from here."))
        content.sound = .default
        content.interruptionLevel = .active
        content.userInfo = ["url": trip.deepLink.absoluteString]
        let id = "ridecheck|\(notice.rideKey)|\(notice.verdict.kind)"
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
        } catch {
            HangLog.shared.note("ride check: notification failed (\(error.localizedDescription))")
        }
    }
}

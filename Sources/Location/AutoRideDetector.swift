// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import CoreLocation
import CoreMotion
import Foundation
import Observation
import UIKit
import UserNotifications

/// Optional automatic ride detection (#239), off by default (Settings → Travel preferences). When on:
/// - the motion coprocessor's activity (already recorded by iOS, read only when needed) says
///   whether you are in a vehicle and since when;
/// - with "Always" location, iOS wakes Publit for visits (you left a place) and significant
///   location changes (cell towers, no GPS): the battery-friendly services, no continuous location;
/// - departures near where you set off at that time are looked up, the likely ride is checked
///   against your position on its line (`RideDetection`), and Publit suggests following it.
/// With "While using" location the check runs only when you open Publit. No location history is
/// kept beyond the last place you left (in memory); nothing leaves the iPhone except the departure
/// search that the app makes anyway.
@MainActor
@Observable
final class AutoRideDetector: NSObject, CLLocationManagerDelegate {
    static let shared = AutoRideDetector()

    /// The rides you may be on, shown as a card; nil when there is nothing to ask.
    struct Suggestion: Identifiable, Equatable {
        let matches: [RideDetection.Match]
        let made: Date
        var id: String { matches.first?.candidate.tripId ?? "" }
        /// After this the ride is probably over: the card is not shown any more.
        func isCurrent(at now: Date) -> Bool { now.timeIntervalSince(made) <= RideDetection.maxAge }
    }

    private(set) var suggestion: Suggestion?

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let activity = CMMotionActivityManager()
    @ObservationIgnored private var trips: TripStore?
    /// Where and when you last left a place (from a visit). In memory only.
    @ObservationIgnored private var setOff: (place: LatLon, time: Date)?
    /// The vehicles' trips fetched for the last check, to start a Live Trip without fetching again.
    @ObservationIgnored private(set) var tripLegs: [String: Leg] = [:]
    @ObservationIgnored private var checking = false
    /// The ride the last departure search was for and when: one search per ride, at most every few minutes.
    @ObservationIgnored private var lastSearch: (rideStart: Date, at: Date)?
    private static let searchInterval: TimeInterval = 5 * 60

    private static let lastTripKey = "autoRideLastTrip"
    private static let lastSuggestedKey = "autoRideLastSuggested"
    private static let notificationId = "detectedRide"

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    static var motionAvailable: Bool { CMMotionActivityManager.isActivityAvailable() }
    var motionAllowed: Bool { CMMotionActivityManager.authorizationStatus() == .authorized }
    var backgroundAllowed: Bool { manager.authorizationStatus == .authorizedAlways }

    /// At launch, before any window: continues what the setting says (iOS relaunches Publit for visits while it is on).
    func resume() { apply() }

    /// Once the app's stores exist: no suggestion while a trip is running.
    func attach(trips: TripStore) {
        self.trips = trips
        apply()
    }

    /// The switch in Settings. On asks for Motion & Fitness and for "Always" location, each with its reason.
    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: RideDetection.defaultsKey)
        if on {
            // A short read of the activity asks for Motion & Fitness the first time.
            if Self.motionAvailable, CMMotionActivityManager.authorizationStatus() == .notDetermined {
                activity.queryActivityStarting(from: Date().addingTimeInterval(-60), to: Date(), to: .main) { _, _ in }
            }
            if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .notDetermined {
                manager.requestAlwaysAuthorization()
            }
        }
        apply()
    }

    private func apply() {
        guard RideDetection.isEnabled, backgroundAllowed else {
            manager.stopMonitoringVisits()
            manager.stopMonitoringSignificantLocationChanges()
            if !RideDetection.isEnabled { setOff = nil; suggestion = nil; tripLegs = [:] }
            return
        }
        manager.startMonitoringVisits()
        manager.startMonitoringSignificantLocationChanges()
    }

    /// "Not now": this ride is not suggested again.
    func dismiss() {
        if let id = suggestion?.id { UserDefaults.standard.set(id, forKey: Self.lastTripKey) }
        suggestion = nil
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.notificationId])
    }

    /// A started trip, also right after a background relaunch, before the app's own store is attached.
    private var tripRunning: Bool { (trips ?? TripStore()).activeTrip != nil }

    /// Looks whether you are riding and on what. `locate` gives the location now; it is asked only
    /// once the activity says you are in a vehicle (no GPS for nothing).
    func check(now: Date = .now, locate: () async -> LatLon?) async {
        guard RideDetection.isEnabled, Self.motionAvailable, motionAllowed, !checking else { return }
        guard !tripRunning else { suggestion = nil; return }
        checking = true
        defer { checking = false }
        let activities = await recentActivity(since: now.addingTimeInterval(-RideDetection.maxAge - 5 * 60), until: now)
        guard let rideStart = RideDetection.rideStart(activities, now: now) else { return }
        // One departure search per ride and not more often than every few minutes (a car drive is
        // "in a vehicle" too, and each search sends a rough position to the timetable server).
        if let last = lastSearch, last.rideStart == rideStart || now.timeIntervalSince(last.at) < Self.searchInterval { return }
        let here = await locate()
        // The place you left counts only when you left it about when the ride started.
        let from = setOff.flatMap { abs($0.time.timeIntervalSince(rideStart)) < 10 * 60 ? $0.place : nil }
        guard let center = from ?? here else { return }
        lastSearch = (rideStart, now)
        let matches = await findMatches(center: Self.rounded(center), setOff: from, rideStart: rideStart, here: here, now: now)
        guard let best = matches.first,
              RideDetection.shouldSuggest(best, lastTripId: UserDefaults.standard.string(forKey: Self.lastTripKey),
                                          lastSuggested: UserDefaults.standard.object(forKey: Self.lastSuggestedKey) as? Date,
                                          tripRunning: tripRunning, now: now) else { return }
        UserDefaults.standard.set(best.candidate.tripId, forKey: Self.lastTripKey)
        UserDefaults.standard.set(now, forKey: Self.lastSuggestedKey)
        suggestion = Suggestion(matches: matches, made: now)
        if UIApplication.shared.applicationState != .active { await notify(best.candidate) }
    }

    /// About 100 m: the search does not need (and does not get) the exact place you left, often home or work.
    static func rounded(_ p: LatLon) -> LatLon {
        LatLon(lat: (p.lat * 1000).rounded() / 1000, lon: (p.lon * 1000).rounded() / 1000)
    }

    private func findMatches(center: LatLon, setOff: LatLon?, rideStart: Date, here: LatLon?, now: Date) async -> [RideDetection.Match] {
        let radius = setOff == nil ? 1_500 : Int(RideDetection.maxStopDistance) + 100
        guard let found = try? await TransitousClient.shared.departures(
            center: center, radius: radius, time: rideStart.addingTimeInterval(-RideDetection.maxTimeGap),
            window: Int(2 * RideDetection.maxTimeGap), count: 40, maxAge: 60) else { return [] }
        // Where Transitous has no live times (Austria), the extra sources' delays: a late train
        // leaves later than its timetable says (feedback 09.12.2026).
        let res = await LiveOverlay.apply(found, now: now, budget: 3)
        let candidates = res.stopTimes.compactMap(Self.candidate)
        // A first pass by place and time; only the best few vehicles' trips are fetched for the direction check.
        let pool: [RideDetection.Candidate]
        if setOff != nil {
            pool = RideDetection.matches(candidates, setOff: setOff, at: rideStart, here: nil, now: now, limit: 4).map(\.candidate)
        } else {
            var seen = Set<String>()
            pool = Array(candidates
                .filter { abs($0.departure.timeIntervalSince(rideStart)) <= RideDetection.maxTimeGap && seen.insert($0.tripId).inserted }
                .sorted { abs($0.departure.timeIntervalSince(rideStart)) < abs($1.departure.timeIntervalSince(rideStart)) }
                .prefix(6))
        }
        var detailed: [RideDetection.Candidate] = []
        var legs: [String: Leg] = [:]
        for c in pool {
            guard let trip = try? await TransitousClient.shared.trip(id: c.tripId),
                  let leg = trip.legs.first(where: \.isTransit).map({ TripLive.merge($0, opened: nil) }) else {
                detailed.append(c); continue
            }
            legs[c.tripId] = leg
            var full = c
            full.stops = leg.allStops
            full.path = leg.legGeometry.coordinates
            detailed.append(full)
        }
        tripLegs = legs
        return RideDetection.matches(detailed, setOff: setOff, at: rideStart, here: here, now: now)
    }

    private static func candidate(_ s: StopTime) -> RideDetection.Candidate? {
        guard s.cancelled != true, s.tripCancelled != true,
              let departure = s.place.departure ?? s.place.scheduledDeparture else { return nil }
        return RideDetection.Candidate(tripId: s.tripId, lineName: s.lineName, headsign: s.headsign, mode: s.mode,
                                       stopName: s.place.name, stop: s.place.coordinate, departure: departure)
    }

    private func recentActivity(since start: Date, until end: Date) async -> [RideDetection.Activity] {
        await withCheckedContinuation { c in
            activity.queryActivityStarting(from: start, to: end, to: .main) { list, _ in
                c.resume(returning: (list ?? []).map(Self.activity))
            }
        }
    }

    nonisolated private static func activity(_ a: CMMotionActivity) -> RideDetection.Activity {
        let kind: RideDetection.Activity.Kind = a.automotive ? .automotive : a.cycling ? .cycling
            : a.running ? .running : a.walking ? .walking : a.stationary ? .stationary : .unknown
        let confidence = a.confidence == .high ? 2 : a.confidence == .medium ? 1 : 0
        return RideDetection.Activity(start: a.startDate, kind: kind, confidence: confidence)
    }

    private func notify(_ c: RideDetection.Candidate) async {
        let content = UNMutableNotificationContent()
        content.title = RideDetection.question(c)
        content.body = L10n.t("Tap to follow this ride as a Live Trip.")
        content.interruptionLevel = .active
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.notificationId, content: content, trigger: nil))
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        // A visit that ended: you left that place, at its departure time.
        guard visit.departureDate != .distantFuture else { return }
        let place = LatLon(lat: visit.coordinate.latitude, lon: visit.coordinate.longitude)
        let time = visit.departureDate
        Task { @MainActor in
            self.setOff = (place, time)
            await self.check { nil }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        let here = LatLon(lat: last.coordinate.latitude, lon: last.coordinate.longitude)
        Task { @MainActor in await self.check { here } }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.apply() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

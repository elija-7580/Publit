// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import CoreLocation
import Foundation
import Observation

/// Keeps a started ride going without GPS (#237): every usable fix on board is remembered as the
/// last confirmed place on the line; when fixes stop (underground, a long tunnel) the motion
/// sensors start and the stops are counted from there (`RideEstimate`). The trip screen, the Live
/// Activity's "next stop" and the get-off alert then follow the estimate, marked as such. The
/// clock-based get-off reminder stays as the fallback. Everything stays on the iPhone.
@MainActor
@Observable
final class RideEstimator {
    static let shared = RideEstimator()
    /// Settings → Travel preferences: "Estimate the position underground" (on unless turned off).
    static let defaultsKey = "estimateUnderground"

    static var isEnabled: Bool { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true }

    /// The estimate of the ride on now, while there is no GPS; nil with GPS or when off.
    private(set) var current: (legKey: String, result: RideEstimate.Result)?

    @ObservationIgnored private var lastFix: Date?
    @ObservationIgnored private var anchors: [String: RideEstimate.Anchor] = [:]
    @ObservationIgnored private var trips: TripStore?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var lastTick = Date.distantPast

    /// Checks this often whether the fixes have stopped (no fix wakes anything underground).
    private static let checkEvery: Duration = .seconds(5)
    /// The sensors start once the last fix is this old, well before it counts as lost (`RideEstimate.gpsTimeout`):
    /// a stop made while waiting for the timeout is counted too.
    private static let preRoll: TimeInterval = 8
    /// After the arrival nothing is counted any more (the sensors stop).
    private static let afterArrival: TimeInterval = 2 * 60

    /// Once, at launch: follows the started trip from here on.
    func attach(trips: TripStore) {
        self.trips = trips
        RideMotion.shared.onSample = { [weak self] in self?.tickIfDue() }
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.checkEvery)
                await self?.tick()
            }
        }
    }

    /// The estimate for this leg, if it is the one being estimated now.
    func estimate(for leg: Leg) -> RideEstimate.Result? {
        guard let current, current.legKey == GetOffReminder.identifier(for: leg) else { return nil }
        return current.result
    }

    /// Each usable fix on board (from `GetOffAlerts.handle`): where on the line you are for sure.
    func noteFix(_ progress: TripProgress, leg: Leg, at time: Date) {
        lastFix = time
        if let anchor = RideEstimate.Anchor.from(progress, at: time, stops: leg.allStops) {
            anchors[GetOffReminder.identifier(for: leg)] = anchor
        }
        if current != nil { current = nil }
        RideMotion.shared.stop()
    }

    func forget() {
        anchors = [:]
        lastFix = nil
        current = nil
        RideMotion.shared.reset()
    }

    private func tickIfDue() {
        let now = Date()
        guard now.timeIntervalSince(lastTick) >= 10 else { return }
        lastTick = now
        Task { await tick(now: now) }
    }

    func tick(now: Date = .now) async {
        lastTick = now
        guard Self.isEnabled, let trip = trips?.activeTrip, GetOffAlerts.wantsTracking(trip),
              let leg = trip.itinerary.transitLegs.first(where: {
                  $0.startTime.addingTimeInterval(-60) <= now && $0.endTime.addingTimeInterval(Self.afterArrival) >= now }) else {
            if current != nil || RideMotion.shared.isRunning { current = nil; RideMotion.shared.stop() }
            return
        }
        let key = GetOffReminder.identifier(for: leg)
        // With GPS nothing is estimated; the sensors rest while fixes keep coming.
        guard !RideEstimate.gpsIsFresh(lastFix: lastFix, now: now) else {
            if current != nil { current = nil }
            if let lastFix, now.timeIntervalSince(lastFix) >= Self.preRoll { RideMotion.shared.start() } else { RideMotion.shared.stop() }
            return
        }
        // No fix on this ride at all (boarded underground): counted from the boarding stop, from a
        // minute before the departure (the sensors run from then, see the leg window above).
        let anchor = anchors[key] ?? RideEstimate.Anchor(stopIndex: 0, time: leg.startTime.addingTimeInterval(-60), atStop: true)
        RideMotion.shared.start()
        let stops = leg.allStops
        let result = RideEstimate.estimate(stops: stops, now: now, realTime: leg.realTime, gps: nil,
                                           anchor: anchor, samples: RideMotion.shared.samples)
        guard result.basis == .motion || result.basis == .lastFix else {
            if current != nil { current = nil }
            return
        }
        if current?.legKey != key || current?.result != result { current = (key, result) }
        await GetOffAlerts.follow(estimate: result.progress, leg: leg, trip: trip, now: now)
    }
}

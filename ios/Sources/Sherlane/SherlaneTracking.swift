// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The trip-tracking rules ported from the MAUI `JourneyMonitor` and GetThere's CLAUDE.md ("Tracking follows the phone's
/// position", owner 2026-11-08 and 2026-11-27). Pure: the caller supplies the clock, the position and the live-data state.
enum SherlaneTracking {
    /// A city ride (bus, tram, metro) the phone may re-plan by itself; a fixed ride is never replaced without the rider's choice.
    enum RideKind: Equatable, Sendable {
        case city
        case fixed
    }

    /// A fixed ride's next departure this far away or further is fixed whatever its mode.
    static let fixedLeadTime: TimeInterval = 30 * 60
    /// A fixed ride with no live data is missed only this long after its departure time.
    static let missedGrace: TimeInterval = 15 * 60
    /// Tracking of a trip stops this long after its planned arrival when the rider never arrives.
    static let trackingEndCap: TimeInterval = 2 * 60 * 60

    /// Train, ferry and plane are fixed rides. So is any ride that departs 30 minutes or more from now.
    static func rideKind(mode: String, departsIn: TimeInterval) -> RideKind {
        let upper = mode.uppercased()
        let fixedMode = upper.contains("RAIL") || upper.contains("TRAIN") || upper.contains("FERRY") || upper.contains("AIR")
        return fixedMode || departsIn >= fixedLeadTime ? .fixed : .city
    }

    /// Whether the phone may swap this ride for another route by itself. Only a city ride near its departure may.
    static func mayReplaceAutomatically(_ kind: RideKind) -> Bool {
        kind == .city
    }

    /// The end of tracking when the rider never arrives: two hours after the planned arrival.
    static func trackingEnd(plannedArrival: Date) -> Date {
        plannedArrival.addingTimeInterval(trackingEndCap)
    }

    /// Whether tracking has stopped by the cap at `now`. A stopped trip says "Tracking stopped", never "You've arrived".
    static func isTrackingStopped(plannedArrival: Date, now: Date) -> Bool {
        now >= trackingEnd(plannedArrival: plannedArrival)
    }

    enum FixedRideState: Equatable, Sendable {
        /// Due and no live data yet: said at once ("was due … no live data"), not yet missed.
        case dueWithoutLiveData
        /// Missed: 15 minutes past due with no live data, or the rider has walked away from the stop.
        case missed
        /// Nothing to say yet (not due, or live data is there).
        case onTime
    }

    /// The state of a fixed ride whose departure has come. `walkedAway` is the rider's position being away from the stop.
    static func fixedRideState(due: Date, hasLiveData: Bool, walkedAway: Bool, now: Date) -> FixedRideState {
        guard !hasLiveData, now >= due else { return .onTime }
        if walkedAway || now >= due.addingTimeInterval(missedGrace) {
            return .missed
        }
        return .dueWithoutLiveData
    }

    /// Whether the trip has reached its destination by position. `distanceMeters` is the phone's distance to the destination and
    /// `radiusMeters` the arrival radius the caller uses. The MAUI radius was not found in the code kept in history, so the
    /// caller must pass it (NEEDS VERIFICATION).
    static func hasArrivedByPosition(distanceMeters: Double, radiusMeters: Double) -> Bool {
        distanceMeters <= radiusMeters
    }

    /// The get-off reminder: once per ride, only when the next stop is the one the rider gets off at, and only when switched on.
    static func shouldSendGetOffReminder(nextStopIsAlighting: Bool, alreadySent: Bool, enabled: Bool) -> Bool {
        enabled && nextStopIsAlighting && !alreadySent
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation
import CoreLocation
import Observation
import UserNotifications

/// On a started trip: you caught an earlier (or later) run of the same line than planned, and the
/// live trip follows it by itself (`RunSwitch`). From the same location fixes as the get-off alert
/// and "Wrong vehicle?" (kept in memory only, never stored or sent). Once seen, the departures at the
/// boarding stop say which run it is; its trip is loaded, the rest of the way is planned again from
/// where it gets off, and the trip is switched: times, reminders, Live Activity and Dynamic Island,
/// and the Apple Watch (it follows the stored trip). The live trip screen says so with "Undo"; one
/// notification goes out. Off together with Settings → Started trips → "Wrong vehicle".
@MainActor
@Observable
final class RunSwitchWatch {
    static let shared = RunSwitchWatch()

    /// The last switch of a trip, for the card on the live trip screen.
    struct Switched: Equatable {
        let kind: RunSwitch.Kind
        let lineName: String
        let departure: Date
        let arrival: Date
        let tz: String?
        /// The trip before the switch, for "Undo".
        let previous: Itinerary
        /// The run switched to, so it is not taken again after "Undo".
        let runTripId: String
        /// The planned ride (`RideCheck.key`): after "Undo" it is left as planned.
        let legKey: String
        let at: Date

        var title: String { RunSwitch.title(kind, lineName: lineName) }
        var message: String {
            RunSwitch.message(lineName: lineName, departure: Fmt.time(departure, tz: tz), arrival: Fmt.time(arrival, tz: tz))
        }

        static func == (a: Switched, b: Switched) -> Bool { a.runTripId == b.runTripId && a.at == b.at }
    }

    /// By trip ID.
    private(set) var switched: [String: Switched] = [:]

    @ObservationIgnored private var track: [RideCheck.Fix] = []
    @ObservationIgnored private var trackTrip = ""
    @ObservationIgnored private var busy = false
    /// When a ride (by `RideCheck.key`) was last looked up: at most once a minute.
    @ObservationIgnored private var tried: [String: Date] = [:]
    /// Runs not to switch to by itself: the planned one left.
    @ObservationIgnored private var refused: Set<String> = []
    /// Rides undone by hand: they stay as planned.
    @ObservationIgnored private var kept: Set<String> = []

    private static let keptFixes = 180
    /// The card stays this long on the live trip screen.
    static let shownFor: TimeInterval = 15 * 60

    func notice(for tripId: String, now: Date = .now) -> Switched? {
        guard let s = switched[tripId], now.timeIntervalSince(s.at) < Self.shownFor else { return nil }
        return s
    }

    func handle(_ fix: CLLocation, trip: SavedTrip, trips: TripStore, now: Date = .now) async {
        guard RideWatch.isEnabled, fix.horizontalAccuracy >= 0, now.timeIntervalSince(fix.timestamp) < 30 else { return }
        if trackTrip != trip.id {
            trackTrip = trip.id
            track = []
        }
        let point = LatLon(lat: fix.coordinate.latitude, lon: fix.coordinate.longitude)
        track = (track + [RideCheck.Fix(at: fix.timestamp, point: point, accuracy: fix.horizontalAccuracy)])
            .filter { now.timeIntervalSince($0.at) <= RunSwitch.window }
            .suffix(Self.keptFixes)
            .map { $0 }
        guard !busy else { return }
        let it = trip.itinerary
        for index in RunSwitch.ridesToCheck(it, at: now) {
            let leg = it.legs[index]
            guard let sighting = RunSwitch.sighting(track, leg: leg, legIndex: index, now: now) else { continue }
            let key = RideCheck.key(leg)
            if kept.contains(key) { continue }
            if let last = tried[key], now.timeIntervalSince(last) < 60 { return }
            tried[key] = now
            busy = true
            defer { busy = false }
            await follow(sighting, leg: leg, trip: trip, trips: trips)
            return
        }
    }

    /// "Undo": back to the trip as it was, and that ride is not switched again by itself.
    func undo(_ tripId: String, trips: TripStore) async {
        guard let s = switched[tripId], let trip = trips.trip(tripId) else { return }
        kept.insert(s.legKey)
        switched[tripId] = nil
        await TripSession.switchRun(trip, to: s.previous, in: trips)
    }

    func dismiss(_ tripId: String) { switched[tripId] = nil }

    func forget(_ tripId: String) {
        switched[tripId] = nil
        if trackTrip == tripId { track = []; trackTrip = "" }
    }

    // MARK: Private

    private func follow(_ sighting: RunSwitch.Sighting, leg: Leg, trip: SavedTrip, trips: TripStore) async {
        guard let stopId = leg.from.stopId,
              let board = try? await TransitousClient.shared.departures(
                stopId: stopId, time: sighting.leftBoarding.addingTimeInterval(-10 * 60), window: 20 * 60,
                modes: leg.mode, count: 40, maxAge: 60) else { return }
        let deps = board.stopTimes.filter { !refused.contains($0.tripId) }
        guard let run = RunSwitch.pick(deps, for: leg, sighting: sighting) else { return }
        let fresh: Itinerary
        do {
            fresh = try await TransitousClient.shared.trip(id: run.tripId)
        } catch {
            HangLog.shared.note("run switch: \(run.tripId) not loaded (\(error.localizedDescription))")
            return
        }
        guard let tripLeg = fresh.legs.first(where: \.isTransit),
              let cut = RunSwitch.ride(in: tripLeg, like: leg),
              RunSwitch.confirms(cut.leg, sighting: sighting) else {
            HangLog.shared.note("run switch: \(run.tripId) not confirmed")
            return
        }
        let it = trip.itinerary
        let index = sighting.legIndex
        var rest: Itinerary?
        if it.legs.indices.contains(index + 1), it.legs[(index + 1)...].contains(where: \.isTransit),
           let dest = it.legs.last?.to {
            let exit = cut.leg.to
            if let res = try? await TransitousClient.shared.plan(
                from: exit.coordinate, to: dest.coordinate, time: cut.leg.endTime, arriveBy: false,
                options: RouteOptions.load(), stops: PlanStops(from: exit.stopId, to: dest.stopId)) {
                let found = res.itineraries
                rest = RunSwitch.rest(found, after: cut.leg, original: it, index: index)
            }
        }
        let rideId = OnBoardPlan.rideId(tripId: run.tripId, from: cut.from, to: cut.to)
        guard let new = RouteBuilder.otherRun(it, at: index, ride: cut.leg, rideId: rideId, rest: rest) else { return }
        // The trip may have moved on while the answers came in.
        guard let current = trips.trip(trip.id), trips.activeTripId == trip.id,
              current.itinerary.legs.indices.contains(index),
              RideCheck.key(current.itinerary.legs[index]) == RideCheck.key(leg) else { return }
        if let planned = leg.tripId { refused.insert(planned) }
        await TripSession.switchRun(current, to: new, in: trips)
        let info = Switched(kind: sighting.kind, lineName: leg.lineName, departure: cut.leg.startTime,
                            arrival: new.endTime, tz: new.legs.last?.to.tz, previous: current.itinerary,
                            runTripId: run.tripId, legKey: RideCheck.key(leg), at: .now)
        switched[trip.id] = info
        await post(info, trip: current)
    }

    /// Only when notifications are allowed already; this never asks.
    private func post(_ info: Switched, trip: SavedTrip) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = info.title
        content.body = info.message
        content.sound = .default
        content.interruptionLevel = .active
        content.userInfo = ["url": trip.deepLink.absoluteString]
        do {
            try await center.add(UNNotificationRequest(identifier: "runswitch|\(trip.id)|\(info.runTripId)", content: content, trigger: nil))
        } catch {
            HangLog.shared.note("run switch: notification failed (\(error.localizedDescription))")
        }
    }
}

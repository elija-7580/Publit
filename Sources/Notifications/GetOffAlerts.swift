import Foundation
import CoreLocation
import UserNotifications

/// The get-off alert from where the phone is on board (#69): while a started trip rides a vehicle,
/// each location fix is laid onto the line; at the chosen milestone ("one stop before" …) a
/// notification goes out at once and replaces the time-based reminder of that ride. Each ride gets
/// one alert, whichever comes first. Everything happens on the phone; nothing about the position leaves it.
@MainActor
enum GetOffAlerts {
    /// Fixes less accurate than this are ignored (inside a station, in a tunnel).
    static let maxAccuracy: CLLocationAccuracy = 100
    private static let deliveredKey = "getOffDelivered"

    /// How long before the first ride the location starts to follow a started trip.
    static let trackingLead: TimeInterval = 20 * 60

    /// Location follows a started trip from shortly before its first ride until after its last one,
    /// without a gap, and only when the alert uses location at all. It used to follow each ride from
    /// two minutes before it: with the phone locked earlier than that, or during a longer change,
    /// tracking was off, iOS suspended the app, and nothing woke it for the ride: no alert.
    static func wantsTracking(_ trip: SavedTrip?, now: Date = .now) -> Bool {
        guard let trip, GetOffAlert.current.usesLocation else { return false }
        return TripStatus.isBetweenRides(trip.itinerary, at: now, lead: trackingLead, after: 10 * 60)
    }

    /// A ride whose alert has gone out (by location or by the clock): no second one.
    static func wasDelivered(_ leg: Leg) -> Bool {
        (UserDefaults.standard.stringArray(forKey: deliveredKey) ?? []).contains(GetOffReminder.identifier(for: leg))
    }

    private static func markDelivered(_ leg: Leg) {
        var list = UserDefaults.standard.stringArray(forKey: deliveredKey) ?? []
        list.append(GetOffReminder.identifier(for: leg))
        UserDefaults.standard.set(Array(list.suffix(50)), forKey: deliveredKey)
    }

    /// The last "next stop" told to the Live Activity, so it is updated only when that changes.
    private static var lastRideNote: [String: String] = [:]
    /// "Next stop: Odeonsplatz · 2 stops to go", per running trip, for the Live Activity.
    static func rideNote(_ tripId: String) -> String? { lastRideNote[tripId] }
    /// Stops still to go until getting off, counted from where the phone is, per running trip (wish #65).
    private static var lastStopsLeft: [String: Int] = [:]
    static func stopsLeft(_ tripId: String) -> Int? { lastStopsLeft[tripId] }

    static func handle(_ fix: CLLocation, trip: SavedTrip, now: Date = .now) async {
        guard fix.horizontalAccuracy >= 0, fix.horizontalAccuracy <= maxAccuracy,
              now.timeIntervalSince(fix.timestamp) < 30 else { return }
        let here = LatLon(lat: fix.coordinate.latitude, lon: fix.coordinate.longitude)
        guard let leg = trip.itinerary.transitLegs.first(where: { $0.startTime.addingTimeInterval(-60) <= now && $0.endTime.addingTimeInterval(10 * 60) >= now }) else { return }
        let ride = TripGuide.ridePosition(leg, at: now, location: here)
        guard ride.fromGPS else { return }
        // The last confirmed place on the line: counting stops underground starts here (#237).
        RideEstimator.shared.noteFix(ride.progress, leg: leg, at: now)
        await follow(ride.progress, leg: leg, trip: trip, now: now, estimated: false,
                     metresToExit: here.distance(to: leg.to.coordinate))
    }

    /// Without GPS: the position counted with the motion sensors (`RideEstimator`). The Live Activity
    /// says it is an estimate; the get-off alert comes at the same milestones.
    static func follow(estimate progress: TripProgress, leg: Leg, trip: SavedTrip, now: Date = .now) async {
        await follow(progress, leg: leg, trip: trip, now: now, estimated: true, metresToExit: nil)
    }

    private static func follow(_ progress: TripProgress, leg: Leg, trip: SavedTrip, now: Date, estimated: Bool,
                               metresToExit: Double?) async {
        let stops = leg.allStops
        // The Live Activity: next stop and stops still to go, from where you really are (or are counted to be).
        if let next = TripProgress.nextStopIndex(progress, count: stops.count) {
            let left = TripGuide.stopsLeft(progress, count: stops.count)
            let note = rideNoteText(next: stops[next].name, left: left, estimated: estimated)
            if lastRideNote[trip.id] != note {
                lastRideNote[trip.id] = note
                lastStopsLeft[trip.id] = left
                await LiveTripActivity.update(trip, now: now)
            }
        }

        let alert = GetOffAlert.current
        let due = estimated
            ? GetOffWatch.isDueEstimated(alert, progress: progress, stopCount: stops.count)
            : GetOffWatch.isDue(alert, progress: progress, stopCount: stops.count, metresToExit: metresToExit)
        guard !wasDelivered(leg), due else { return }
        // The clock-based reminder may already have fired: then this would be a second one.
        let id = GetOffReminder.identifier(for: leg)
        if estimated {
            // A counted stop may be one too early (a long stand at a signal): this alert goes out on
            // its own, once, and leaves the clock reminder and a later one by GPS in place.
            guard estimatedDelivered.insert(id).inserted else { return }
            let delivered = await UNUserNotificationCenter.current().deliveredNotifications()
            if delivered.contains(where: { $0.request.identifier == id }) { return }
            await post(leg, stopsLeft: TripGuide.stopsLeft(progress, count: stops.count), estimated: true)
            return
        }
        // Marked before waiting: the next fix arrives a second later and must not post the alert again.
        markDelivered(leg)
        let delivered = await UNUserNotificationCenter.current().deliveredNotifications()
        if delivered.contains(where: { $0.request.identifier == id }) { return }
        await post(leg, stopsLeft: TripGuide.stopsLeft(progress, count: stops.count), estimated: estimated)
    }

    /// "Next stop: Odeonsplatz · 2 stops to go"; "(estimated)" in front without GPS.
    static func rideNoteText(next: String, left: Int, estimated: Bool) -> String {
        let note = left <= 1 ? L10n.f("Next stop: %@. Get off there.", next)
            : L10n.f("Next stop: %@ · %lld stops to go", next, left)
        return estimated ? L10n.f("Estimated · %@", note) : note
    }

    /// Rides whose estimated alert (no GPS) has gone out, this session.
    private static var estimatedDelivered: Set<String> = []

    /// Goes out now. By GPS: under the same identifier as the time-based reminder, which it replaces.
    /// Estimated: under its own identifier, and the time-based reminder stays.
    private static func post(_ leg: Leg, stopsLeft: Int, estimated: Bool) async {
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        // What to do and where first (#300): VoiceOver reads the title before the rest.
        content.title = GetOffWatch.title(exit: leg.to.name)
        let message = GetOffWatch.message(exit: leg.to.name, stopsLeft: stopsLeft)
        // Without GPS the stop is counted, not seen: said so, so nobody gets off one stop early blindly.
        content.body = estimated ? L10n.f("%@ (Estimated position, no GPS.)", message) : message
        content.sound = .default
        content.interruptionLevel = .active
        let id = GetOffReminder.identifier(for: leg)
        if estimated {
            try? await center.add(UNNotificationRequest(identifier: id + ".estimated", content: content, trigger: nil))
            return
        }
        center.removePendingNotificationRequests(withIdentifiers: [id])
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    static func forget(_ tripId: String) { lastRideNote[tripId] = nil; lastStopsLeft[tripId] = nil }
}

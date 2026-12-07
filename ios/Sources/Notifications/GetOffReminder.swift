import Foundation
import UserNotifications

/// Local notification shortly before the vehicle reaches the stop where you get off.
/// Nothing leaves the device.
enum GetOffReminder {
    /// Lead time before the (real-time) arrival.
    static let leadTime: TimeInterval = 120

    static func identifier(for leg: Leg) -> String {
        "getoff|\(leg.tripId ?? leg.lineName)|\(leg.to.name)|\(Int64(leg.scheduledEndTime.timeIntervalSince1970))"
    }

    enum Result: Equatable { case scheduled(Date), tooLate, denied }

    /// A vehicle's whole trip (`TripView`) cut to end at `stop`, for "Remind me to get off here"
    /// without a planned route (wish #43). The live arrival there counts.
    static func ride(_ leg: Leg, endingAt stop: Place) -> Leg {
        var ride = leg
        ride.to = stop
        ride.endTime = stop.arrival ?? stop.departure ?? leg.endTime
        ride.scheduledEndTime = stop.scheduledArrival ?? stop.scheduledDeparture ?? ride.endTime
        ride.intermediateStops = nil
        return ride
    }

    static func schedule(for leg: Leg) async -> Result {
        // Already told by location (GetOffAlerts): one alert per ride.
        if await MainActor.run(body: { GetOffAlerts.wasDelivered(leg) }) { return .tooLate }
        let fireDate = max(leg.endTime.addingTimeInterval(-leadTime), leg.startTime)
        guard fireDate > Date().addingTimeInterval(5) else { return .tooLate }
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return .denied }

        let content = UNMutableNotificationContent()
        // What to do and where first (#300): VoiceOver reads the title before the rest.
        content.title = GetOffWatch.title(exit: leg.to.name)
        content.body = L10n.f("%@ reaches %@ at %@.", leg.lineName, leg.to.name, Fmt.time(leg.endTime, tz: leg.to.tz))
        content.sound = .default
        content.interruptionLevel = .active

        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireDate)
        let request = UNNotificationRequest(identifier: identifier(for: leg), content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        do {
            try await center.add(request)
            return .scheduled(fireDate)
        } catch {
            return .denied
        }
    }

    static func cancel(for leg: Leg) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier(for: leg)])
    }

    /// A started trip: a reminder for every ride, only when notifications are already allowed
    /// (starting a trip does not ask; "Remind me to get off" does).
    static func scheduleAll(_ it: Itinerary) async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional || status == .ephemeral else { return }
        for leg in it.transitLegs where leg.endTime > Date().addingTimeInterval(GetOffReminder.leadTime + 5) {
            _ = await schedule(for: leg)
        }
    }

    static func cancelAll(_ it: Itinerary) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: it.transitLegs.map(identifier(for:)))
    }

    /// A live refresh moved an arrival: a pending reminder moves with it.
    static func follow(from old: Itinerary, to new: Itinerary) async {
        guard old.legs.count == new.legs.count else { return }
        for (a, b) in zip(old.legs, new.legs) where b.isTransit && abs(b.endTime.timeIntervalSince(a.endTime)) >= 60 {
            if identifier(for: a) != identifier(for: b) { continue }
            if await isScheduled(a) { _ = await schedule(for: b) }
        }
    }

    static func isScheduled(_ leg: Leg) async -> Bool {
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return pending.contains { $0.identifier == identifier(for: leg) }
    }
}

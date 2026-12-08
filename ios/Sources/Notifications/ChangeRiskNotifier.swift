import Foundation
import UserNotifications

/// "Change at … : 2 min to change": a local notification when a change of a started or remembered trip
/// is missed, cancelled or tight, or its connection is cancelled (`ChangeWatch` decides, at most once per
/// change unless it gets clearly worse). Tapping it opens routes from the change stop – or from where
/// the user is, once off the feeder – to the destination, leaving now. Only when notifications are
/// already allowed and Settings → Smart routing → "Change alerts" is on; this never asks.
@MainActor
enum ChangeRiskNotifier {
    /// Recomputes the trip's changes (live data, and the user's position and pace while on foot) and warns.
    static func follow(_ trip: SavedTrip, here: LatLon? = nil, speed: Double? = nil, now: Date = .now) async {
        guard SmartRouting.isEnabled, ChangeWatch.isEnabled else { return }
        var changes = SmartRouting.changes(trip.itinerary, at: now)
        // On foot: the minutes left from where the rider is, against the walk still to do.
        var foot: [String: (left: Double, walk: Double)] = [:]
        if let here {
            let pace = speed ?? (UserDefaults.standard.object(forKey: SmartRouting.measuredSpeedKey) as? Double ?? 1.3)
            changes = changes.map { c in
                guard let walk = ChangeWatch.onFoot(c, here: here, now: now, speed: pace) else { return c }
                let left = c.outgoing.startTime.timeIntervalSince(now) / 60
                foot[ChangeWatch.key(c)] = (left, walk)
                return SmartRouting.Change(stopName: c.stopName, incoming: c.incoming, outgoing: c.outgoing, outgoingIndex: c.outgoingIndex,
                                           walkSeconds: c.walkSeconds, spareMinutes: min(c.spareMinutes, left - walk),
                                           source: c.source, walk: c.walk)
            }
        }
        for c in ChangeWatch.due(changes, warned: ChangeWatch.warned, now: now) {
            ChangeWatch.markWarned(c)
            await post(c, trip: trip, here: here, now: now, foot: foot[ChangeWatch.key(c)])
        }
    }

    private static func post(_ c: SmartRouting.Change, trip: SavedTrip, here: LatLon?, now: Date, foot: (left: Double, walk: Double)?) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = L10n.t("Change at risk")
        content.body = ChangeWatch.message(c, foot: foot)
        content.sound = .default
        content.interruptionLevel = .active
        // Still on the feeder: from the change stop. Already off it: from here.
        let fromHere = here != nil && now >= c.incoming.endTime.addingTimeInterval(-60)
        let stop = c.incoming.to
        let from: DeepLink.Spot? = fromHere ? nil
            : DeepLink.Spot(name: stop.name, lat: stop.lat, lon: stop.lon, stopId: stop.parentId ?? stop.stopId)
        let end = trip.itinerary.legs.last?.to
        if let end {
            let to = DeepLink.Spot(name: trip.toName, lat: end.lat, lon: end.lon, stopId: end.stopId)
            content.userInfo = ["url": DeepLink.alternatives(from: from, to: to).url.absoluteString]
        }
        try? await center.add(UNNotificationRequest(identifier: "changerisk|\(ChangeWatch.key(c))", content: content, trigger: nil))
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// When the first ride of a route leaves, for the facts line under a route in the list (wish #34
/// on publit.eu/wuensche): the card's times are door to door, so with a walk first the bus or
/// train itself leaves later ("🚶 6 min · Marienplatz · Pl. 2 · 10:58"). Only worth saying from a
/// walk of `minimumWalkSeconds` on; with less the route's start is the departure.
struct RideDeparture: Equatable, Sendable {
    /// Expected departure (live when the feed has it), in the boarding stop's zone.
    let time: String
    /// Timetable departure, in the boarding stop's zone.
    let scheduledTime: String
    /// Minutes late by live data; 0 when on time, early or without live data.
    let delayMinutes: Int
    let isLive: Bool
    let isCancelled: Bool

    /// From this walk on the line says "Walk to …" and shows the ride's own departure.
    static let minimumWalkSeconds = 120

    /// Walking (or other non-transit) time before the first ride.
    static func walkSeconds(before itinerary: Itinerary) -> Int {
        itinerary.legs.prefix { !$0.isTransit }.reduce(0) { $0 + $1.duration }
    }

    /// The stretch that gets you to the first ride: the longest one before it (the drive to the station,
    /// not the steps from the car park to the platform). Its sentence and symbol stand for the way there.
    static func accessLeg(before itinerary: Itinerary) -> Leg? {
        itinerary.legs.prefix { !$0.isTransit }.max { $0.duration < $1.duration }
    }

    /// The first ride's departure, or nil for a walk-only route or when the walk is too short to matter.
    /// `live` is false while offline: the last live time is then not shown as live.
    static func make(_ itinerary: Itinerary, live: Bool = true) -> RideDeparture? {
        guard let leg = itinerary.firstTransitLeg,
              walkSeconds(before: itinerary) >= minimumWalkSeconds else { return nil }
        let isLive = live && leg.realTime
        return RideDeparture(
            time: Fmt.time(leg.startTime, tz: leg.from.tz),
            scheduledTime: Fmt.time(leg.scheduledStartTime, tz: leg.from.tz),
            delayMinutes: isLive ? max(0, leg.delayMinutes) : 0,
            isLive: isLive,
            isCancelled: leg.cancelled == true)
    }

    /// The short delay mark after the time ("+3"), as in the live trip bar.
    var delayMark: String? { delayMinutes > 0 && !isCancelled ? "+\(delayMinutes)" : nil }

    /// "Departs at 11:01, live, 3 minutes late" for VoiceOver.
    var spoken: String {
        var parts = [L10n.f("Departs at %@", time)]
        if isCancelled { parts.append(L10n.t("cancelled")) }
        else if isLive {
            parts.append(delayMinutes > 0 ? L10n.f("live, %lld minutes late", delayMinutes) : L10n.t("live, on time"))
        }
        return parts.joined(separator: ", ")
    }

    /// The whole boarding fact read out: "Walk to Marienplatz, platform 2, 6 min, Departs at 10:58,
    /// live, on time"; without a walk worth saying "Board at Marienplatz, platform 2".
    static func boardingSpoken(_ itinerary: Itinerary, live: Bool = true) -> String? {
        guard let leg = itinerary.firstTransitLeg else { return nil }
        let walk = walkSeconds(before: itinerary)
        let walks = walk >= minimumWalkSeconds
        let way = accessLeg(before: itinerary)?.goTo(leg.from.name) ?? L10n.f("Walk to %@", leg.from.name)
        var parts = [walks ? way : L10n.f("Board at %@", leg.from.name)]
        if let track = TransitLabels.clean(leg.from.track) { parts.append(PlatformWord.fit(L10n.f("platform %@", track), mode: leg.mode)) }
        if walks { parts.append(Fmt.duration(seconds: walk)) }
        if let departure = make(itinerary, live: live) { parts.append(departure.spoken) }
        return parts.joined(separator: ", ")
    }
}

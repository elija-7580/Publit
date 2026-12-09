// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// Live times in a vehicle's whole trip (its stop list and its map), the same as on the departure
/// board and in routes (wish #58).
///
/// Two gaps closed here:
/// - MOTIS marks a trip's `realTime` only by its first departure and last arrival. A trip that
///   starts without live data (common in Germany: VRR, VBB …) read "no live data" in the trip
///   view though most of its stops had live times. Each stop says what its time is based on
///   (`departureTimestampReason`), so the trip is live when any stop is.
/// - The departure the trip was opened from carries over into the trip's stops and the map's vehicles.
enum TripLive {
    /// MOTIS timestamp reasons that are a real-time time (not `NO_RT_DATA` or `INCONSISTENT_RT`).
    static let liveReasons: Set<String> = ["OBSERVED", "PROPAGATED", "PREDICTED", "REALTIME"]

    /// The stop's arrival or departure is a live time.
    static func isLive(_ place: Place) -> Bool {
        [place.arrivalTimestampReason, place.departureTimestampReason].contains { $0.map(liveReasons.contains) ?? false }
    }

    /// The trip has live data somewhere, not only at its two ends.
    static func hasLive(_ leg: Leg) -> Bool {
        leg.realTime || leg.allStops.contains(where: isLive)
    }

    /// What is known about the trip at one of its stops from elsewhere (the board or a route).
    struct Known: Sendable, Hashable {
        var stopId: String?
        var stopName: String
        /// Timetable departure at that stop.
        var scheduled: Date
        /// Live departure; nil when only the platform or a cancellation is known.
        var expected: Date?
        var track: String?
        var cancelled = false

        var delay: TimeInterval? { expected.map { $0.timeIntervalSince(scheduled) } }
    }

    /// A departure from a board (or a route's ride) as `Known`; nil when it carries nothing live.
    static func known(_ st: StopTime) -> Known? {
        guard let scheduled = st.scheduledDepartureTime else { return nil }
        let track = TransitLabels.clean(st.place.track)
        let movedTrack = track != nil && track != TransitLabels.clean(st.place.scheduledTrack)
        guard st.realTime || st.isCancelled || movedTrack else { return nil }
        return Known(stopId: st.place.stopId, stopName: st.place.name, scheduled: scheduled,
                     expected: st.realTime ? st.departureTime : nil, track: track,
                     cancelled: st.place.cancelled == true || st.cancelled == true)
    }

    /// Index of the trip's stop that `known` is about: same stop (or same name) at the same
    /// timetable time; a line passing a stop twice (loops) is told apart by the time.
    static func index(of known: Known, in stops: [Place], tolerance: TimeInterval = 120) -> Int? {
        let name = TransitLabels.identity(known.stopName)
        func same(_ p: Place) -> Bool {
            if let id = known.stopId, id == p.stopId || id == p.parentId { return true }
            return !name.isEmpty && TransitLabels.identity(p.name) == name
        }
        let candidates = stops.indices.filter { same(stops[$0]) }
        let timed = candidates.compactMap { i -> (Int, TimeInterval)? in
            guard let s = stops[i].scheduledDeparture ?? stops[i].scheduledArrival else { return nil }
            let gap = abs(s.timeIntervalSince(known.scheduled))
            return gap <= tolerance ? (i, gap) : nil
        }
        if let hit = timed.min(by: { $0.1 < $1.1 }) { return hit.0 }
        // No timetable times in the trip (some feeds): only an unambiguous stop.
        if candidates.count == 1, stops[candidates[0]].scheduledDeparture == nil, stops[candidates[0]].scheduledArrival == nil {
            return candidates[0]
        }
        return nil
    }

    /// The trip with what is known about it from elsewhere. Live times the trip already has win;
    /// a known delay moves the stops from there on that have none (later ones only later, never
    /// earlier). `realTime` then says whether any stop is live.
    static func merge(_ leg: Leg, known: [Known]) -> Leg {
        var stops = leg.allStops
        guard stops.count >= 2 else { return leg }
        var out = leg
        var appliedLive = false
        for k in known {
            guard let i = index(of: k, in: stops) else { continue }
            let stopLive = isLive(stops[i])
            if let track = k.track, !stopLive || TransitLabels.clean(stops[i].track) == nil {
                stops[i].track = track
            }
            if k.cancelled { stops[i].cancelled = true }
            guard !stopLive, let delay = k.delay else { continue }
            for j in i..<stops.count where !isLive(stops[j]) {
                let shift = j == i ? delay : max(0, delay)
                if j == i {
                    stops[j].departure = (stops[j].scheduledDeparture ?? stops[j].departure).map { $0.addingTimeInterval(shift) }
                    // Arrival only later, never before it came in.
                    stops[j].arrival = (stops[j].scheduledArrival ?? stops[j].arrival).map { $0.addingTimeInterval(max(0, shift)) }
                } else {
                    stops[j].arrival = (stops[j].scheduledArrival ?? stops[j].arrival).map { $0.addingTimeInterval(shift) }
                    stops[j].departure = (stops[j].scheduledDeparture ?? stops[j].departure).map { $0.addingTimeInterval(shift) }
                }
            }
            appliedLive = true
        }
        out.from = stops[0]
        out.to = stops[stops.count - 1]
        out.intermediateStops = leg.intermediateStops == nil && stops.count == 2 ? nil : Array(stops[1..<(stops.count - 1)])
        if let start = out.from.departure, start != leg.from.departure { out.startTime = start }
        if let end = out.to.arrival, end != leg.to.arrival { out.endTime = max(end, out.startTime) }
        out.duration = Int(out.endTime.timeIntervalSince(out.startTime))
        out.realTime = appliedLive || hasLive(out)
        return out
    }

    /// The trip with the departure it was opened from.
    static func merge(_ leg: Leg, opened st: StopTime?) -> Leg {
        merge(leg, known: st.flatMap(known).map { [$0] } ?? [])
    }
}

extension StopTime {
    /// A ride of a trip as a departure at its boarding stop, to open the vehicle's whole trip.
    init?(leg: Leg) {
        guard leg.isTransit, let tripId = leg.tripId else { return nil }
        self.init(place: leg.from, mode: leg.mode, realTime: leg.realTime, headsign: leg.headsign ?? "",
                  agencyName: leg.agencyName, routeId: leg.routeId, tripId: tripId,
                  routeShortName: leg.routeShortName, displayName: leg.displayName, routeColor: leg.routeColor,
                  routeTextColor: leg.routeTextColor, cancelled: leg.cancelled, tripCancelled: nil)
    }
}

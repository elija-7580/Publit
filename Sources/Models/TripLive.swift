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
/// - Extra live sources (`LiveOverlay`, e.g. VRR's own EFA) correct the departure board and routes
///   only. The departure the trip was opened from, and what the overlay found for that trip
///   earlier (`LiveTripMemory`), now carry over into the trip's stops and the map's vehicles.
enum TripLive {
    /// MOTIS timestamp reasons that are a real-time time (not `NO_RT_DATA` or `INCONSISTENT_RT`).
    static let liveReasons: Set<String> = ["OBSERVED", "PROPAGATED", "PREDICTED", "REALTIME"]

    /// The stop's arrival or departure is a live time.
    static func isLive(_ place: Place) -> Bool {
        [place.arrivalTimestampReason, place.departureTimestampReason].contains { $0.map(liveReasons.contains) ?? false }
    }

    /// The trip has live data somewhere, not only at its two ends.
    static func hasLive(_ leg: Leg) -> Bool {
        leg.realTime || leg.liveSource != nil || leg.allStops.contains(where: isLive)
    }

    /// What is known about the trip at one of its stops from elsewhere (board, route, overlay).
    struct Known: Sendable, Hashable {
        var stopId: String?
        var stopName: String
        /// Timetable departure at that stop.
        var scheduled: Date
        /// Live departure; nil when only the platform or a cancellation is known.
        var expected: Date?
        var track: String?
        var scheduledTrack: String?
        var cancelled = false
        var tripCancelled = false
        /// Extra source that found it ("VRR"); nil for Transitous' own live time.
        var source: String?

        var delay: TimeInterval? { expected.map { $0.timeIntervalSince(scheduled) } }
    }

    /// A departure from a board (or a route's ride) as `Known`; nil when it carries nothing live.
    static func known(_ st: StopTime) -> Known? {
        guard let scheduled = st.scheduledDepartureTime else { return nil }
        let track = TransitLabels.clean(st.place.track)
        let movedTrack = track != nil && track != TransitLabels.clean(st.place.scheduledTrack)
        guard st.realTime || st.liveSource != nil || st.isCancelled || movedTrack else { return nil }
        return Known(stopId: st.place.stopId, stopName: st.place.name, scheduled: scheduled,
                     expected: st.realTime ? st.departureTime : nil, track: track,
                     scheduledTrack: st.place.scheduledTrack, cancelled: st.isCancelled, tripCancelled: st.tripCancelled == true,
                     source: st.liveSource.flatMap(TransitLabels.clean))
    }

    /// A vehicle lookup can report a cancellation or a missing platform without a time.
    static func known(_ ride: LiveRide, _ fix: LiveFix) -> Known? {
        guard fix.hasTimes || (ride.noTrack && fix.hasTrack) else { return nil }
        return Known(stopId: ride.stopId, stopName: ride.stopName, scheduled: ride.scheduled, expected: fix.departure,
                     track: fix.track, scheduledTrack: fix.plannedTrack, cancelled: fix.cancelled,
                     source: TransitLabels.clean(fix.source))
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
    /// earlier, as `LiveMerge` does for routes). `realTime` then says whether any stop is live.
    static func merge(_ leg: Leg, known: [Known]) -> Leg {
        var stops = leg.allStops
        guard stops.count >= 2 else { return leg }
        var out = leg
        // The memory is newest first. An estimate from an earlier stop must not
        // propagate past a more specific correction already applied downstream.
        var corrected = Set<Int>()
        for k in known {
            guard let i = index(of: k, in: stops) else { continue }
            let stopLive = isLive(stops[i])
            LiveMerge.applyPlatform(k.track, planned: k.scheduledTrack, to: &stops[i], replacing: !stopLive)
            if k.cancelled { stops[i].cancelled = true }
            if k.tripCancelled { out.cancelled = true }
            guard !stopLive, let delay = k.delay, out.liveSource == nil || out.liveSource == k.source else { continue }
            for j in i..<stops.count where !isLive(stops[j]) {
                if corrected.contains(j) { break }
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
            corrected.insert(i)
            if let source = k.source { out.liveSource = source }
        }
        out.from = stops[0]
        out.to = stops[stops.count - 1]
        out.intermediateStops = leg.intermediateStops == nil && stops.count == 2 ? nil : Array(stops[1..<(stops.count - 1)])
        if let start = out.from.departure, start != leg.from.departure { out.startTime = start }
        if let end = out.to.arrival, end != leg.to.arrival { out.endTime = max(end, out.startTime) }
        out.duration = Int(out.endTime.timeIntervalSince(out.startTime))
        out.realTime = !corrected.isEmpty || hasLive(out)
        return out
    }

    /// The trip with the departure it was opened from and what the overlay found for it before.
    static func merge(_ leg: Leg, opened st: StopTime?, memory: LiveTripMemory = .shared) -> Leg {
        var list: [Known] = []
        if let st, let k = known(st) { list.append(k) }
        if let id = leg.tripId { list += memory.known(for: id).filter { m in !list.contains { $0.scheduled == m.scheduled && $0.stopName == m.stopName } } }
        return merge(leg, known: list)
    }
}

extension TripLive {
    /// The vehicle's trip with live times also where Transitous has none (Austria): the extra sources
    /// are asked about the stop it last left; what they found lately counts when they do not answer.
    /// Opening a vehicle from "I'm already on board" (`Aboard`) and refreshing a ride planned from it
    /// both use it, so the ride counts from where the vehicle really is (late train, 09.12.2026).
    static func withExtraSources(_ trip: Itinerary, now: Date = Date(), memory: LiveTripMemory = .shared,
                                 lookup: (LiveRide, Date) async -> LiveFix? = { ride, at in
                                     await LiveOverlay.lookup([ride], now: at, budget: 3)[ride]
                                 }) async -> Itinerary {
        guard let i = trip.legs.firstIndex(where: \.isTransit) else { return trip }
        let leg = trip.legs[i]
        var out = trip
        guard !hasLive(leg), let tripId = leg.tripId else { return trip }
        var platform: Known?
        if LiveOverlay.enabled, let ride = lastLeft(leg, now: now), LiveOverlay.wanted(ride, now: now),
           let fix = await lookup(ride, now), let k = known(ride, fix) {
            // A platform alone must neither erase an existing delay nor extend its lifetime.
            if k.expected != nil || k.cancelled {
                memory.note(k, tripId: tripId, now: now)
            } else {
                platform = k
            }
        }
        var corrections = memory.known(for: tripId, now: now)
        if let platform { corrections.append(platform) }
        out.legs[i] = merge(leg, known: corrections)
        return out
    }

    /// The departure the trip made from the last stop it left by the timetable (the first stop
    /// before it starts), as a ride to look up.
    static func lastLeft(_ leg: Leg, now: Date) -> LiveRide? {
        let stops = leg.allStops
        let left = stops.indices.last(where: { (i: Int) -> Bool in
            guard i < stops.count - 1, let d = stops[i].scheduledDeparture ?? stops[i].departure else { return false }
            return d <= now
        }) ?? 0
        guard stops.indices.contains(left), let scheduled = stops[left].scheduledDeparture ?? stops[left].departure else { return nil }
        let stop = stops[left]
        return LiveRide(point: stop.coordinate, stopId: stop.stopId, stopName: stop.name,
                        lines: LiveRide.lines([leg.routeShortName, leg.displayName], tripShortName: leg.tripShortName, mode: leg.mode),
                        headsign: leg.headsign, scheduled: scheduled, mode: leg.mode, tz: stop.tz, live: false, tripId: leg.tripId,
                        noTrack: LiveRide.needsTrack(mode: leg.mode, track: stop.track))
    }
}

/// What extra live sources found for trips lately, by trip ID: the departure board and routes
/// fill it, the trip view and the map read it. Nothing is asked for it; it only remembers.
final class LiveTripMemory: @unchecked Sendable {
    static let shared = LiveTripMemory()

    private let lock = NSLock()
    private var store: [String: [(at: Date, known: TripLive.Known)]] = [:]
    private let limit: Int
    /// A fix older than this says nothing about the vehicle any more.
    let maxAge: TimeInterval

    init(limit: Int = 600, maxAge: TimeInterval = 20 * 60) {
        self.limit = limit
        self.maxAge = maxAge
    }

    func note(_ known: TripLive.Known, tripId: String, now: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        var list = (store[tripId] ?? []).filter { now.timeIntervalSince($0.at) < maxAge }
        let name = TransitLabels.identity(known.stopName)
        if let i = list.firstIndex(where: { $0.known.scheduled == known.scheduled && TransitLabels.identity($0.known.stopName) == name }) {
            guard list[i].at <= now else { return }
            list.remove(at: i)
        }
        list.append((now, known))
        list.sort { $0.at < $1.at }
        store[tripId] = Array(list.suffix(4))
        if store.count > limit {
            store = store.filter { $0.value.contains { now.timeIntervalSince($0.at) < maxAge } }
            if store.count > limit { store.removeAll() }
        }
    }

    /// Notes the departures an extra source corrected.
    func note(_ list: [StopTime], now: Date = Date()) {
        for st in list where st.liveSource.flatMap(TransitLabels.clean) != nil {
            if let k = TripLive.known(st) { note(k, tripId: st.tripId, now: now) }
        }
    }

    /// Notes the rides of routes an extra source corrected (at their boarding stop).
    func note(_ list: [Itinerary], now: Date = Date()) {
        for it in list {
            for leg in it.legs where leg.isTransit && leg.liveSource.flatMap(TransitLabels.clean) != nil {
                guard let id = leg.tripId, let st = StopTime(leg: leg), let k = TripLive.known(st) else { continue }
                note(k, tripId: id, now: now)
            }
        }
    }

    /// The newest first.
    func known(for tripId: String, now: Date = Date()) -> [TripLive.Known] {
        lock.lock(); defer { lock.unlock() }
        return (store[tripId] ?? []).filter { now.timeIntervalSince($0.at) < maxAge }.reversed().map(\.known)
    }

    /// Delays by trip, for the map (newest fix with a time per trip).
    func delays(now: Date = Date()) -> [String: TripLive.Known] {
        lock.lock(); defer { lock.unlock() }
        var out: [String: TripLive.Known] = [:]
        for (id, list) in store {
            if let k = list.last(where: { now.timeIntervalSince($0.at) < maxAge && $0.known.expected != nil })?.known { out[id] = k }
        }
        return out
    }

    func removeAll() {
        lock.lock(); defer { lock.unlock() }
        store.removeAll()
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
        // An extra source's correction stays with the ride when it opens as a trip (wish #58).
        liveSource = leg.liveSource
    }
}

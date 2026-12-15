// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// "I'm already on board" (Nearby): the trams, buses and trains you may be sitting in right now, most
/// likely first, so you can pick yours and plan on from it without first finding its stop and departure.
///
/// How it finds them (15.12.2026, "it never really worked"): not by where the live map draws the vehicles.
/// Without live times (all of Austria, most of Transitous) those spots are the timetable's, and a train
/// only a minute late is a kilometre behind its spot: before, it was then left out of a 400 m circle
/// (measured at Wien Handelskai: of 16 vehicles, 5 found at 30 s late, none at 1 min). Instead every
/// trip whose way passes where you are counts, ranked by when the timetable has it there: one due just
/// now first, one due a few minutes ago next (it is late), one not due yet only a little behind.
enum Aboard {
    /// At most this many rows, and at most `perLine` of one line in one direction (its runs before and after).
    static let maxShown = 10
    static let perLine = 2
    /// Zoom asked from `/map/trips`: close in, with buses and fine shapes.
    static let zoom = 16
    /// Due at your spot up to this long ago: a vehicle running that late (no live times) can still be yours.
    static let maxLate: TimeInterval = 30 * 60
    /// Not yet due at your spot by up to this much: early, or the timetable's straight run from stop to stop is off.
    static let maxEarly: TimeInterval = 4 * 60
    /// With live times from Transitous the time at your spot is close to the truth.
    static let maxLateLive: TimeInterval = 10 * 60
    static let maxEarlyLive: TimeInterval = 3 * 60
    /// At most this many late runs are looked up in the extra sources (one board request each, side by side).
    static let maxLookups = 6
    /// A hop without a shape longer than this is a straight line across the land, not the route.
    static let maxStraightHop = 3_000.0

    /// How far from your fix a vehicle's way may pass: GPS in a vehicle drifts, a station has several tracks.
    static func reach(accuracy: Double) -> Double { min(400, max(150, accuracy * 1.5)) }

    struct Candidate: Identifiable, Hashable, Sendable {
        /// Line, colour, next stop and a delay known from live data; `coordinate` is your spot on its way.
        let vehicle: LiveVehicle
        /// When the timetable has it where you are.
        let scheduledHere: Date
        /// How late it is if it is yours (it should have been here that long ago); 0 when not late.
        let late: TimeInterval
        /// Its departure from the stop before you: to look it up in the extra sources, and to hang an
        /// estimated delay on when you pick it.
        let ride: LiveRide
        /// Lower is likelier.
        let score: Double
        var id: String { vehicle.id }
    }

    /// A box of `meters` around `here`, for the map request.
    static func box(around here: LatLon, meters: Double) -> (min: LatLon, max: LatLon) {
        let dLat = meters / 111_000
        let dLon = meters / (111_000 * max(0.1, cos(here.lat * .pi / 180)))
        return (LatLon(lat: here.lat - dLat, lon: here.lon - dLon), LatLon(lat: here.lat + dLat, lon: here.lon + dLon))
    }

    /// The angle between two compass directions, 0…180.
    static func angle(_ a: Double, _ b: Double) -> Double {
        let d = abs((a - b).truncatingRemainder(dividingBy: 360))
        return d > 180 ? 360 - d : d
    }

    /// How unlikely a trip due at your spot `gap` seconds ago (negative: not yet) is to be yours; nil when it cannot be.
    static func score(gap: TimeInterval, live: Bool, offset: Double) -> Double? {
        guard gap >= -(live ? maxEarlyLive : maxEarly), gap <= (live ? maxLateLive : maxLate) else { return nil }
        // Late is common, early is not; with live times either is a sign it is another run.
        return (gap >= 0 ? gap : -2 * gap) * (live ? 2 : 1) + offset * 0.5
    }

    /// Every trip whose way passes within `reach` of `here` and that can be the one you sit in at `now`,
    /// likeliest first (not yet cut to `maxShown`). `course`: your direction of travel when moving, which
    /// leaves out the other direction. `known`: delays the extra sources found, by trip.
    static func candidates(_ segments: [TripSegment], here: LatLon, now: Date, reach: Double = 150, course: Double? = nil,
                           known: [String: TripLive.Known] = [:], precision: Int = 5) -> [Candidate] {
        var best: [String: Candidate] = [:]
        for s in segments where !LiveMap.excludedModes.contains(s.mode) && s.arrival >= s.departure {
            guard let trip = s.trips.first else { continue }
            let decoded = Polyline.decode(s.polyline, precision: precision).filter(\.isValidCoordinate)
            let path: [LatLon]
            if decoded.count >= 2 { path = decoded } else { path = [s.from.coordinate, s.to.coordinate] }
            if path.count <= 2, path[0].distance(to: path[path.count - 1]) > maxStraightHop { continue }
            guard let spot = PathGeometry.locate(here, on: path), spot.offset <= reach else { continue }
            let ruler = PolylineRuler(path)
            let point = ruler.point(at: spot.along)
            if let course, let heading = point?.1, angle(course, heading) > 100 { continue }
            let f = ruler.length > 0 ? min(1, max(0, spot.along / ruler.length)) : 0
            let k = s.realTime ? nil : known[trip.tripId]
            let shift = s.realTime ? 0 : LiveMap.knownShift(s, k)
            let span = s.arrival.timeIntervalSince(s.departure)
            let due = s.departure.addingTimeInterval(f * span + shift)
            let scheduled = s.scheduledDeparture.addingTimeInterval(
                f * s.scheduledArrival.timeIntervalSince(s.scheduledDeparture))
            let live = s.realTime || shift > 0
            let gap = now.timeIntervalSince(due)
            guard let score = score(gap: gap, live: live, offset: spot.offset) else { continue }
            if let had = best[trip.tripId], had.score <= score { continue }
            let line = TransitLabels.clean(trip.routeShortName) ?? TransitLabels.clean(trip.displayName)
            let delay = (due.timeIntervalSince(scheduled) / 60).rounded()
            let vehicle = LiveVehicle(
                id: trip.tripId, name: line ?? ModeStyle.label(s.mode), mode: s.mode,
                colorHex: LiveMap.colorHex(s.routeColor, mode: s.mode, tier: .detail, line: line, tripId: trip.tripId),
                coordinate: point?.0 ?? here, heading: point?.1, nextStop: s.to.name,
                delayMinutes: live && delay.isFinite ? Int(max(-1440, min(1440, delay))) : 0, realTime: live)
            let ride = LiveRide(point: s.from.coordinate, stopId: s.from.stopId, stopName: s.from.name,
                                lines: [trip.routeShortName, trip.displayName].compactMap { $0 }.filter { !$0.isEmpty },
                                headsign: nil, scheduled: s.scheduledDeparture, mode: s.mode, live: s.realTime, tripId: trip.tripId)
            best[trip.tripId] = Candidate(vehicle: vehicle, scheduledHere: scheduled, late: max(0, gap), ride: ride, score: score)
        }
        return best.values.sorted { $0.score != $1.score ? $0.score < $1.score : $0.id < $1.id }
    }

    /// The rows: likeliest first, at most `perLine` runs of one line towards one stop, at most `maxShown`.
    static func shown(_ list: [Candidate]) -> [Candidate] {
        var count: [String: Int] = [:]
        var out: [Candidate] = []
        for c in list {
            let key = c.vehicle.name + "|" + c.vehicle.nextStop
            guard count[key, default: 0] < perLine else { continue }
            count[key, default: 0] += 1
            out.append(c)
            if out.count >= maxShown { break }
        }
        return out
    }

    /// What an extra source found for a run, as a known delay for the map and the trip.
    static func known(_ c: Candidate, _ fix: LiveFix) -> TripLive.Known? {
        guard let expected = fix.departure else { return nil }
        return TripLive.Known(stopId: c.ride.stopId, stopName: c.ride.stopName, scheduled: c.ride.scheduled,
                              expected: expected, source: TransitLabels.clean(fix.source))
    }

    /// You picked a run that has no live times and should have been here a while ago: you sitting in it
    /// says it is that late. As a known delay at the stop before you, so the ride and the plan from it
    /// count from where you really are, not from where the timetable has it. Nil when not late.
    static func estimated(_ c: Candidate) -> TripLive.Known? {
        guard !c.vehicle.realTime, c.late >= 60 else { return nil }
        return TripLive.Known(stopId: c.ride.stopId, stopName: c.ride.stopName, scheduled: c.ride.scheduled,
                              expected: c.ride.scheduled.addingTimeInterval((c.late / 60).rounded() * 60), source: nil)
    }

    /// Asks the server for the runs passing `here` now. Late ones without live times are looked up in the
    /// extra sources first, so their delay is known and they rank where they really are.
    static func load(here: LatLon, accuracy: Double = 50, course: Double? = nil, now: Date = Date(),
                     memory: LiveTripMemory = .shared) async throws -> [Candidate] {
        let reach = reach(accuracy: accuracy)
        let (lo, hi) = box(around: here, meters: reach + 100)
        let segments = try await TransitousClient.shared.mapTrips(
            min: lo, max: hi, zoom: zoom, start: now.addingTimeInterval(-maxLate), end: now.addingTimeInterval(maxEarly + 60))
        func found() -> [Candidate] {
            shown(candidates(segments, here: here, now: now, reach: reach, course: course, known: memory.delays(now: now)))
        }
        let first = found()
        guard LiveOverlay.enabled else { return first }
        let late = first.filter { !$0.vehicle.realTime && $0.late >= 60 && LiveOverlay.wanted($0.ride, now: now) }
            .prefix(maxLookups)
        guard !late.isEmpty else { return first }
        let fixes = await LiveOverlay.lookup(late.map(\.ride), now: now, budget: 4)
        var noted = false
        for c in late {
            guard let fix = fixes[c.ride], let k = known(c, fix) else { continue }
            memory.note(k, tripId: c.id, now: now)
            noted = true
        }
        return noted ? found() : first
    }
}

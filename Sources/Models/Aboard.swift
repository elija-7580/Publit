// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// "I'm already on board" (Nearby): the trams, buses and trains around you right now, nearest
/// first, so you can pick the one you sit in and plan on from it without first finding its stop
/// and departure. Positions are the same estimates as on the live map (`/map/trips`).
enum Aboard {
    /// Vehicles farther away than this are not the one you sit in (GPS and estimated positions both drift).
    static let radius = 400.0
    static let maxShown = 8
    /// Zoom asked from `/map/trips`: close in, with buses and fine shapes.
    static let zoom = 16

    struct Candidate: Identifiable, Hashable, Sendable {
        let vehicle: LiveVehicle
        /// Straight-line distance from you.
        let meters: Double
        var id: String { vehicle.id }
    }

    /// A box of `meters` around `here`, for the map request.
    static func box(around here: LatLon, meters: Double) -> (min: LatLon, max: LatLon) {
        let dLat = meters / 111_000
        let dLon = meters / (111_000 * max(0.1, cos(here.lat * .pi / 180)))
        return (LatLon(lat: here.lat - dLat, lon: here.lon - dLon), LatLon(lat: here.lat + dLat, lon: here.lon + dLon))
    }

    /// The vehicles within `radius` of `here` at `t`, nearest first, at most `maxShown`.
    static func candidates(_ tracks: [VehicleTrack], here: LatLon, at t: Date, radius: Double = radius) -> [Candidate] {
        let list = tracks.compactMap { track -> Candidate? in
            guard let v = track.vehicle(at: t) else { return nil }
            let d = here.distance(to: v.coordinate)
            return d <= radius ? Candidate(vehicle: v, meters: d) : nil
        }
        return Array(list.sorted { $0.meters != $1.meters ? $0.meters < $1.meters : $0.id < $1.id }.prefix(maxShown))
    }

    /// A vehicle without live times from Transitous (Austria, where ÖBB and Wiener Linien times come
    /// from the extra sources) is drawn where the timetable puts it. Running late it is behind that
    /// spot, so you sitting in it were not offered it (feedback 09.12.2026, a late train near Vienna).
    /// Vehicles due at your spot up to this long ago are looked up.
    static let maxLate: TimeInterval = 30 * 60
    /// At most this many of them are asked about (one board request each, side by side).
    static let maxLookups = 8

    /// A vehicle without live times whose way passes you and that was due here a while ago.
    struct Suspect: Hashable, Sendable {
        let tripId: String
        /// Its departure from the stop before you, to ask the extra sources about.
        let ride: LiveRide
        /// When the timetable has it where you are.
        let due: Date
    }

    /// The vehicles without live times (and not in `excluding`) whose way passes within `radius` of
    /// `here` and that were due there between `maxLate` and a minute ago, least late first.
    static func lateSuspects(_ segments: [TripSegment], here: LatLon, now: Date, excluding: Set<String> = [],
                             radius: Double = radius, precision: Int = 5) -> [Suspect] {
        var best: [String: (suspect: Suspect, offset: Double)] = [:]
        for s in segments where !s.realTime && !LiveMap.excludedModes.contains(s.mode) && s.arrival >= s.departure {
            guard let trip = s.trips.first, !excluding.contains(trip.tripId) else { continue }
            let decoded = Polyline.decode(s.polyline, precision: precision).filter(\.isValidCoordinate)
            let path = decoded.count >= 2 ? decoded : [s.from.coordinate, s.to.coordinate]
            guard let spot = PathGeometry.locate(here, on: path), spot.offset <= radius else { continue }
            let length = PathGeometry.length(path)
            let f = length > 0 ? min(1, max(0, spot.along / length)) : 0
            let due = s.departure.addingTimeInterval(f * s.arrival.timeIntervalSince(s.departure))
            guard due < now.addingTimeInterval(-60), due >= now.addingTimeInterval(-maxLate) else { continue }
            let lines = [trip.routeShortName, trip.displayName].compactMap { $0 }.filter { !$0.isEmpty }
            let ride = LiveRide(point: s.from.coordinate, stopId: s.from.stopId, stopName: s.from.name, lines: lines,
                                headsign: nil, scheduled: s.scheduledDeparture, mode: s.mode, live: false, tripId: trip.tripId)
            let found = Suspect(tripId: trip.tripId, ride: ride, due: due)
            if let had = best[trip.tripId], had.offset <= spot.offset { continue }
            best[trip.tripId] = (found, spot.offset)
        }
        return Array(best.values.map(\.suspect).sorted { $0.due != $1.due ? $0.due > $1.due : $0.tripId < $1.tripId }.prefix(maxLookups))
    }

    /// What an extra source found for a suspect, as a known delay for the map and the trip.
    static func known(_ s: Suspect, _ fix: LiveFix) -> TripLive.Known? {
        guard let expected = fix.departure else { return nil }
        return TripLive.Known(stopId: s.ride.stopId, stopName: s.ride.stopName, scheduled: s.ride.scheduled,
                              expected: expected, source: TransitLabels.clean(fix.source))
    }

    /// Asks the server for the vehicles around `here` now. Late vehicles without live times from
    /// Transitous are looked up in the extra sources first, so they are where they really are.
    static func load(here: LatLon, now: Date = Date(), memory: LiveTripMemory = .shared) async throws -> [Candidate] {
        let (lo, hi) = box(around: here, meters: radius * 1.5)
        let segments = try await TransitousClient.shared.mapTrips(
            min: lo, max: hi, zoom: zoom, start: now.addingTimeInterval(-maxLate), end: now.addingTimeInterval(5 * 60))
        func found() -> [Candidate] {
            let snapshot = LiveMap.build(segments, filter: .all, precision: 5, tolerance: 2, tier: .detail, buses: true,
                                         known: memory.delays(now: now))
            return candidates(snapshot.tracks, here: here, at: now)
        }
        let first = found()
        guard LiveOverlay.enabled else { return first }
        let suspects = lateSuspects(segments, here: here, now: now,
                                    excluding: Set(first.map(\.id)).union(memory.delays(now: now).keys))
            .filter { LiveOverlay.wanted($0.ride, now: now) }
        guard !suspects.isEmpty else { return first }
        let fixes = await LiveOverlay.lookup(suspects.map(\.ride), now: now, budget: 4)
        var noted = false
        for s in suspects {
            guard let fix = fixes[s.ride], let k = known(s, fix) else { continue }
            memory.note(k, tripId: s.tripId, now: now)
            noted = true
        }
        return noted ? found() : first
    }
}

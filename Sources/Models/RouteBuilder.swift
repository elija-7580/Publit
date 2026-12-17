// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// Build your own connection, leg by leg (#91): keep the first legs of a route and plan the rest
/// again from where one leg starts. Pure logic; the search and the screens come on top of it.
enum RouteBuilder {
    /// Where and when the search for the rest starts when a route is cut at one of its legs.
    struct Restart: Equatable, Sendable {
        /// Where the leg to replace starts.
        let from: Place
        /// The route's destination.
        let to: Place
        /// Not before this: when the kept legs arrive there (the route's start when nothing is kept).
        let earliest: Date
    }

    /// A refresh came back with other rides than the route was built from.
    struct NoLongerTheSame: Error {}

    /// The rest of a built route must start where the kept legs end, within this many metres
    /// (the router may hand back the stop's other platform or the point on the street).
    static let joinRadius: Double = 400

    static func restart(_ route: Itinerary, at index: Int) -> Restart? {
        guard route.legs.indices.contains(index), let last = route.legs.last else { return nil }
        let earliest = index == 0 ? route.startTime : route.legs[index - 1].endTime
        return Restart(from: route.legs[index].from, to: last.to, earliest: earliest)
    }

    /// Whether `rest` can follow the kept legs: it starts where they end and not before they arrive.
    static func fits(_ rest: Itinerary, after kept: [Leg]) -> Bool {
        guard let first = rest.legs.first else { return false }
        guard let last = kept.last else { return true }
        return first.startTime >= last.endTime
            && last.to.coordinate.distance(to: first.from.coordinate) <= joinRadius
    }

    /// `route` up to (not including) leg `index`, continued with `rest`. Nil when `rest` does not
    /// fit: it leaves before the kept legs arrive, or starts somewhere else.
    static func splice(_ route: Itinerary, at index: Int, with rest: Itinerary) -> Itinerary? {
        guard route.legs.indices.contains(index) else { return nil }
        let kept = Array(route.legs[..<index])
        guard fits(rest, after: kept) else { return nil }
        return make(legs: kept + rest.legs, parts: prefix(parts(of: route), legs: index) + parts(of: rest))
    }

    /// Leave earlier (`CatchEarlier`): `way` to where leg `index` starts, then the route from that leg
    /// on as it is. Nil when `way` arrives after the leg leaves or ends somewhere else.
    static func lead(_ way: Itinerary, into route: Itinerary, at index: Int) -> Itinerary? {
        guard index > 0, route.legs.indices.contains(index), let end = way.legs.last else { return nil }
        let rest = Array(route.legs[index...])
        guard rest[0].startTime >= end.endTime, end.to.coordinate.distance(to: rest[0].from.coordinate) <= joinRadius else { return nil }
        return make(legs: way.legs + rest, parts: parts(of: way) + suffix(parts(of: route), from: index))
    }

    /// Another run of the same line than planned (`RunSwitch`): the legs before the walk to leg
    /// `index` as they are, that walk moved to end when `ride` leaves, `ride` (cut out of the run's
    /// trip, refreshed by `rideId`), then `rest`. Without `rest` the route's own legs after the ride
    /// stay; when only walking is left they move with the ride's arrival. The moved walks have no
    /// server route of their own (a part without ID, kept as it is on refresh). Nil when `rest` does
    /// not fit after the ride.
    static func otherRun(_ route: Itinerary, at index: Int, ride: Leg, rideId: String, rest: Itinerary?) -> Itinerary? {
        guard route.legs.indices.contains(index) else { return nil }
        var walkStart = index
        while walkStart > 0, !route.legs[walkStart - 1].isTransit { walkStart -= 1 }
        let kept = Array(route.legs[..<walkStart])
        var walks = Array(route.legs[walkStart..<index])
        if let lastWalk = walks.last {
            let shift = ride.startTime.timeIntervalSince(lastWalk.endTime)
            walks = walks.map { moved($0, by: shift, notBefore: kept.last?.endTime) }
        }
        var parts = prefix(parts(of: route), legs: walkStart)
        if !walks.isEmpty { parts.append(RoutePart(itineraryId: "", firstLeg: 0, legCount: walks.count)) }
        parts.append(RoutePart(itineraryId: rideId, firstLeg: 0, legCount: 1))
        var after: [Leg]
        if let rest {
            guard fits(rest, after: [ride]) else { return nil }
            after = rest.legs
            parts += Self.parts(of: rest)
        } else {
            after = Array(route.legs[(index + 1)...])
            if !after.isEmpty, !after.contains(where: \.isTransit) {
                let shift = ride.endTime.timeIntervalSince(route.legs[index].endTime)
                after = after.map { moved($0, by: shift, notBefore: nil) }
                parts.append(RoutePart(itineraryId: "", firstLeg: 0, legCount: after.count))
            } else {
                parts += suffix(Self.parts(of: route), from: index + 1)
            }
        }
        return make(legs: kept + walks + [ride] + after, parts: parts)
    }

    private static func moved(_ leg: Leg, by shift: TimeInterval, notBefore floor: Date?) -> Leg {
        var leg = leg
        let length = leg.endTime.timeIntervalSince(leg.startTime)
        leg.startTime = leg.startTime.addingTimeInterval(shift)
        if let floor, leg.startTime < floor { leg.startTime = floor }
        leg.endTime = leg.startTime.addingTimeInterval(max(0, length))
        return leg
    }

    /// The ways to go on from leg `index`, out of what a search from `restart(_:at:)` found: each
    /// one as the whole route, the kept legs first. What cannot be reached is left out, the same
    /// rides are listed once, earliest arrival first. The route as it is can be among them.
    static func choices(for route: Itinerary, at index: Int, from found: [Itinerary]) -> [Itinerary] {
        var seen = Set<String>()
        return found.compactMap { splice(route, at: index, with: $0) }
            .filter { seen.insert($0.routeKey).inserted }
            .sorted { ($0.endTime, $0.startTime) < ($1.endTime, $1.startTime) }
    }

    /// The IDs to ask the server about for fresh live times, each once.
    /// A part on foot, by bike or by car has no live times and is not asked about.
    static func refreshIds(of route: Itinerary) -> [String] {
        guard route.builtFrom != nil else { return [route.id] }
        var seen = Set<String>()
        return partLegs(of: route).filter { $0.legs.contains(where: \.isTransit) }
            .map(\.part.itineraryId).filter { seen.insert($0).inserted }
    }

    /// Each part with the legs it holds in the route as it is now.
    private static func partLegs(of route: Itinerary) -> [(part: RoutePart, legs: [Leg])] {
        var at = 0
        return parts(of: route).map { part in
            let end = min(route.legs.count, at + max(0, part.legCount))
            defer { at = end }
            return (part, Array(route.legs[min(at, end) ..< end]))
        }
    }

    /// Planned section by section (#144): the sections one after the other as one route. Nil when
    /// one of them leaves before the one in front of it arrives, or starts somewhere else.
    static func chain(_ sections: [Itinerary]) -> Itinerary? {
        var legs: [Leg] = []
        for section in sections {
            guard fits(section, after: legs) else { return nil }
            legs += section.legs
        }
        return make(legs: legs, parts: sections.flatMap(parts(of:)))
    }

    /// The planned routes a route is made of: its own parts when it was built, else itself.
    static func parts(of route: Itinerary) -> [RoutePart] {
        route.builtFrom ?? [RoutePart(itineraryId: route.id, firstLeg: 0, legCount: route.legs.count)]
    }

    /// A built route with fresh live times: every part is taken from the refreshed copy of its
    /// planned route (`fresh`, keyed by the ID the part holds). Nil when a part is missing or no
    /// longer the same rides; the caller then keeps the times it has.
    static func refreshed(_ route: Itinerary, with fresh: [String: Itinerary]) -> Itinerary? {
        guard let parts = route.builtFrom, !parts.isEmpty else { return nil }
        var legs: [Leg] = []
        var updated: [RoutePart] = []
        for (part, current) in partLegs(of: route) {
            // On foot, by bike or by car: nothing to refresh, the part stays as it is.
            if fresh[part.itineraryId] == nil, !current.isEmpty, !current.contains(where: \.isTransit) {
                legs += current
                updated.append(part)
                continue
            }
            guard let source = fresh[part.itineraryId], part.firstLeg >= 0, part.legCount > 0,
                  source.legs.count >= part.firstLeg + part.legCount else { return nil }
            legs += source.legs[part.firstLeg ..< part.firstLeg + part.legCount]
            // The server's ID changes with every delay update: the next refresh asks with the new one.
            updated.append(RoutePart(itineraryId: source.id, firstLeg: part.firstLeg, legCount: part.legCount))
        }
        guard legs.count == route.legs.count, zip(legs, route.legs).allSatisfy(sameRide) else { return nil }
        // The route keeps its ID, also when a timetable update renamed its trips (#437).
        return make(legs: legs, parts: updated, id: route.id)
    }

    /// The same leg as before the refresh. The exact identity first; else the same ride under a new
    /// trip ID: after a timetable update the server finds every ride again (same line, stops and
    /// times) but its feed gave the trips new IDs, and a route built from sections then showed
    /// "No connection" for good (#437). A walk may come back renamed ("START") or a minute off.
    static func sameRide(_ fresh: Leg, _ old: Leg) -> Bool {
        if identity(fresh) == identity(old) { return true }
        guard fresh.mode == old.mode else { return false }
        let moved = abs(fresh.scheduledStartTime.timeIntervalSince(old.scheduledStartTime))
        guard fresh.isTransit else { return moved <= 90 }
        func samePlace(_ a: Place, _ b: Place) -> Bool { a.stationId == b.stationId || a.name == b.name }
        return moved <= 60 && fresh.lineName == old.lineName
            && samePlace(fresh.from, old.from) && samePlace(fresh.to, old.to)
    }

    /// A built route from a link (#145): its parts, each cut out of the planned route fetched by
    /// the part's ID. Nil when one is missing, too short, or the parts no longer meet.
    static func assemble(_ parts: [RoutePart], from fetched: [String: Itinerary]) -> Itinerary? {
        var legs: [Leg] = []
        var updated: [RoutePart] = []
        for part in parts {
            guard let source = fetched[part.itineraryId], part.firstLeg >= 0, part.legCount > 0,
                  source.legs.count >= part.firstLeg + part.legCount else { return nil }
            let cut = Array(source.legs[part.firstLeg ..< part.firstLeg + part.legCount])
            if let last = legs.last, let first = cut.first,
               last.to.coordinate.distance(to: first.from.coordinate) > joinRadius { return nil }
            legs += cut
            updated.append(RoutePart(itineraryId: source.id, firstLeg: part.firstLeg, legCount: part.legCount))
        }
        return make(legs: legs, parts: updated)
    }

    /// The first leg that can no longer be reached, after live times moved: it leaves before the
    /// leg in front of it arrives. Nil while the whole route holds.
    static func firstBrokenLeg(in route: Itinerary) -> Int? {
        route.legs.indices.dropFirst().first { route.legs[$0].startTime < route.legs[$0 - 1].endTime }
    }

    // MARK: Choose where to change (#143)

    /// Where the ride of a leg can be left: every stop after the one it is boarded at. From the
    /// vehicle's whole trip when it is known, so also stops after the planned one; else the leg's
    /// own stops. Cancelled stops are left out.
    static func exitStops(of leg: Leg, trip: Leg?) -> [Place] {
        var stops = (leg.intermediateStops ?? []) + [leg.to]
        if let trip, let at = trip.allStops.firstIndex(where: { samePlace($0, leg.from) }) {
            let after = Array(trip.allStops.dropFirst(at + 1))
            if !after.isEmpty { stops = after }
        }
        return stops.filter { $0.cancelled != true }
    }

    /// The same stop: by ID, else by name within a few hundred metres.
    static func samePlace(_ a: Place, _ b: Place) -> Bool {
        if let x = a.stopId, let y = b.stopId, x == y { return true }
        return a.name == b.name && a.coordinate.distance(to: b.coordinate) <= joinRadius
    }

    /// Out of a search from where leg `index` starts to the new change point: the way there that
    /// can follow the kept legs. The same vehicle (`tripId`) comes first, so moving the change to a
    /// stop of the ride keeps the ride; any other way only when the vehicle is not among them.
    static func wayToChange(_ route: Itinerary, at index: Int, tripId: String?, from found: [Itinerary]) -> Itinerary? {
        guard route.legs.indices.contains(index) else { return nil }
        let kept = Array(route.legs[..<index])
        let usable = found.filter { fits($0, after: kept) }
        if let tripId, let same = usable.first(where: { way in
            let rides = way.legs.filter(\.isTransit)
            return rides.count == 1 && rides[0].tripId == tripId
        }) { return same }
        return usable.min { ($0.endTime, $0.startTime) < ($1.endTime, $1.startTime) }
    }

    /// The route with its change moved (#143): the legs before `index`, then `way` to the new
    /// change point, then `rest` on to the destination. Nil when the pieces do not meet in time.
    static func changeAt(_ route: Itinerary, at index: Int, way: Itinerary, rest: Itinerary) -> Itinerary? {
        guard let first = splice(route, at: index, with: way), fits(rest, after: first.legs) else { return nil }
        return make(legs: first.legs + rest.legs, parts: parts(of: first) + parts(of: rest))
    }

    /// The ways on from the new change point, each as the whole route; as `choices(for:at:from:)`.
    static func choices(for route: Itinerary, at index: Int, way: Itinerary, from found: [Itinerary]) -> [Itinerary] {
        var seen = Set<String>()
        return found.compactMap { changeAt(route, at: index, way: way, rest: $0) }
            .filter { seen.insert($0.routeKey).inserted }
            .sorted { ($0.endTime, $0.startTime) < ($1.endTime, $1.startTime) }
    }

    // MARK: Internals

    private static func identity(_ leg: Leg) -> String {
        "\(leg.mode)~\(leg.tripId ?? leg.from.name)~\(Int64(leg.scheduledStartTime.timeIntervalSince1970))"
    }

    private static func prefix(_ parts: [RoutePart], legs count: Int) -> [RoutePart] {
        var left = count
        var out: [RoutePart] = []
        for part in parts where left > 0 {
            let take = min(part.legCount, left)
            out.append(RoutePart(itineraryId: part.itineraryId, firstLeg: part.firstLeg, legCount: take))
            left -= take
        }
        return out
    }

    /// The parts from leg `index` on: the ones before are dropped, the one it falls in is cut.
    private static func suffix(_ parts: [RoutePart], from index: Int) -> [RoutePart] {
        var skip = index
        var out: [RoutePart] = []
        for part in parts {
            let count = max(0, part.legCount)
            if skip >= count { skip -= count; continue }
            out.append(RoutePart(itineraryId: part.itineraryId, firstLeg: part.firstLeg + skip, legCount: count - skip))
            skip = 0
        }
        return out
    }

    private static func make(legs: [Leg], parts: [RoutePart], id: String? = nil) -> Itinerary? {
        guard let first = legs.first, let last = legs.last else { return nil }
        let rides = legs.filter(\.isTransit)
        // The same vehicle running on under another line is no change.
        let changes = rides.count - 1 - rides.dropFirst().filter { $0.interlineWithPreviousLeg == true }.count
        var route = Itinerary(id: id ?? "built|" + legs.map(identity).joined(separator: "|"),
                              duration: Int(last.endTime.timeIntervalSince(first.startTime)),
                              startTime: first.startTime, endTime: last.endTime,
                              transfers: max(0, changes), legs: legs)
        route.builtFrom = parts
        return route
    }
}

/// Skip a ride, take the next one (wish #47, #324): the legs before the ride stay as they are, and the
/// rest is planned again from the ride's stop, leaving after the ride you skip. Of the ways found, the one
/// that arrives first (then the one that leaves first); never the skipped vehicle itself.
enum SkipRide {
    /// Where the search for the rest starts: the ride's stop, one minute after the ride leaves.
    static func restart(_ route: Itinerary, at index: Int) -> RouteBuilder.Restart? {
        guard route.legs.indices.contains(index), route.legs[index].isTransit, let last = route.legs.last else { return nil }
        let ride = route.legs[index]
        return RouteBuilder.Restart(from: ride.from, to: last.to, earliest: ride.startTime.addingTimeInterval(60))
    }

    /// The route with the ride at `index` skipped, from the routes `found` from its stop; nil when none fits.
    static func next(_ route: Itinerary, at index: Int, from found: [Itinerary]) -> Itinerary? {
        guard route.legs.indices.contains(index), route.legs[index].isTransit else { return nil }
        let skipped = route.legs[index]
        let candidates: [(route: Itinerary, ride: Leg)] = RouteBuilder.choices(for: route, at: index, from: found).compactMap { c in
            guard let ride = c.legs.dropFirst(index).first(where: \.isTransit), ride.startTime > skipped.startTime else { return nil }
            if let id = ride.tripId, id == skipped.tripId { return nil }
            return (c, ride)
        }
        return candidates.min { a, b in
            (a.route.endTime, a.ride.startTime) < (b.route.endTime, b.ride.startTime)
        }?.route
    }
}

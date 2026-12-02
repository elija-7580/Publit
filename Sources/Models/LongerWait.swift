// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// Earlier departures the router leaves out because they only wait longer at a change for the same
/// connection. The router lists a route only when no other one leaves later and arrives as early, so
/// with a tram every 10 min to a train every 20 min every other tram is missing. Someone leaving the
/// house still wants to know that one goes (beta feedback 2 Dec 2026: "show them anyway, labelled
/// longer waiting time"). For a route with a change, the ways to that change arriving no later than
/// the route does are planned (one search per change) and joined to the rest of the route.
enum LongerWait {
    /// How far before the route an earlier way may leave.
    static let lookback: TimeInterval = 30 * 60
    /// Searches per list, side by side.
    static let maxSearches = 4
    /// Earlier departures per connection, the latest first: a line every 5 min must not fill the list.
    static let perConnection = 2
    /// A longer wait than this at the change is no way to go.
    static let maxWait: TimeInterval = 20 * 60

    /// What the row says: how long the wait is and where.
    struct Mark: Hashable, Sendable {
        let minutes: Int
        let stopName: String
        var text: String { L10n.f("Longer wait: %lld min at %@", minutes, stopName) }
    }

    /// A route with a change to search for: the ride after the first change, and when the route
    /// itself gets to its platform.
    struct Anchor: Sendable {
        let route: Itinerary
        let outgoingIndex: Int
        var outgoing: Leg { route.legs[outgoingIndex] }
        /// The route's own arrival at the platform of the connection.
        var readyAt: Date { route.legs[outgoingIndex - 1].endTime }
        var key: String {
            "\(outgoing.tripId ?? outgoing.lineName)|\(outgoing.from.stopId ?? outgoing.from.name)|\(Int64(outgoing.scheduledStartTime.timeIntervalSince1970))"
        }
    }

    /// The routes worth a search: with at least one change, leaving after `earliest`, one per connection.
    static func anchors(_ list: [Itinerary], earliest: Date) -> [Anchor] {
        var seen = Set<String>()
        return list.compactMap { it -> Anchor? in
            guard !it.isDirect, !it.isCancelled, it.startTime > earliest else { return nil }
            let rides = it.legs.indices.filter { it.legs[$0].isTransit }
            guard rides.count >= 2, rides[1] > 0 else { return nil }
            let a = Anchor(route: it, outgoingIndex: rides[1])
            return seen.insert(a.key).inserted ? a : nil
        }
    }

    /// Out of the ways found to the connection: the routes that take one and go on as `anchor.route`
    /// does. Only an earlier run of the route's own first line from the same stop (the tram you would
    /// walk to anyway), leaving earlier than the route (but not before `earliest` and not more than
    /// `lookback` earlier), waiting at most `maxWait`, and that no listed route beats (leaves no
    /// earlier and arrives sooner). The latest `perConnection` of them, in time order.
    static func routes(from ways: [Itinerary], anchor: Anchor, listed: [Itinerary], earliest: Date) -> [Itinerary] {
        let route = anchor.route
        guard let first = route.firstTransitLeg else { return [] }
        var known = Set(listed.map(\.rideKey))
        var starts = Set<Date>()
        let found = ways.compactMap { way -> Itinerary? in
            guard !way.isDirect, way.endTime <= anchor.readyAt, way.transitLegs.count == 1,
                  let ride = way.firstTransitLeg, ride.tripId != first.tripId || first.tripId == nil,
                  sameLine(ride, first),
                  anchor.outgoing.startTime.timeIntervalSince(way.endTime) <= maxWait,
                  let joined = RouteBuilder.lead(way, into: route, at: anchor.outgoingIndex) else { return nil }
            guard joined.startTime < route.startTime, joined.startTime >= earliest,
                  joined.startTime >= route.startTime.addingTimeInterval(-lookback),
                  !listed.contains(where: { $0.rideKey != route.rideKey && !$0.isDirect && !$0.isCancelled
                      && $0.startTime >= joined.startTime && $0.endTime < joined.endTime }),
                  known.insert(joined.rideKey).inserted, starts.insert(joined.startTime).inserted else { return nil }
            return joined
        }
        return Array(found.sorted { $0.startTime < $1.startTime }.suffix(perConnection))
    }

    /// The same line from the same stop: by route id (or name without one) and stop id (or name).
    static func sameLine(_ a: Leg, _ b: Leg) -> Bool {
        let line: Bool
        if let x = a.routeId, let y = b.routeId { line = x == y }
        else { line = a.lineName == b.lineName }
        let stop = a.from.stopId != nil && b.from.stopId != nil ? a.from.stopId == b.from.stopId : a.from.name == b.from.name
        return line && stop
    }

    /// The wait at the change the route was joined at: from arriving there to the connection.
    static func mark(_ joined: Itinerary, outgoing: Leg) -> Mark? {
        guard let i = joined.legs.firstIndex(where: { $0.isTransit && $0.tripId == outgoing.tripId
            && $0.scheduledStartTime == outgoing.scheduledStartTime }), i > 0 else { return nil }
        let wait = joined.legs[i].startTime.timeIntervalSince(joined.legs[i - 1].endTime)
        guard wait >= 60 else { return nil }
        return Mark(minutes: Int((wait / 60).rounded()), stopName: outgoing.from.name)
    }

    /// Searches the ways for up to `maxSearches` changes side by side. `plan` plans from the start to a
    /// stop, arriving by a time. Each found route comes with its mark.
    static func search(_ list: [Itinerary], earliest: Date,
                       plan: @escaping @Sendable (Leg, Date) async -> [Itinerary]) async -> [(Itinerary, Mark)] {
        let targets = Array(anchors(list, earliest: earliest).prefix(maxSearches))
        guard !targets.isEmpty else { return [] }
        let found: [(Itinerary, Mark)] = await withTaskGroup(of: [(Itinerary, Mark)].self) { group in
            for anchor in targets {
                group.addTask {
                    let ways = await plan(anchor.outgoing, anchor.readyAt)
                    return routes(from: ways, anchor: anchor, listed: list, earliest: earliest).compactMap { r in
                        mark(r, outgoing: anchor.outgoing).map { (r, $0) }
                    }
                }
            }
            var out: [(Itinerary, Mark)] = []
            for await part in group { out += part }
            return out
        }
        var seen = Set<String>()
        return found.filter { seen.insert($0.0.rideKey).inserted }.sorted { $0.0.startTime < $1.0.startTime }
    }
}

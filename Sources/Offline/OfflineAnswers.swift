// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// Answers the routing API's requests from a downloaded timetable, in the API's own models: route search, departures,
/// stop search, stops on the map and a vehicle's trip. `TransitousClient` asks here when the server cannot be reached,
/// so every screen works the same way without a network. Scheduled times only.
struct OfflineAnswers: Sendable {
    let pack: OfflinePack

    /// IDs and page cursors made here start with this; the server does not know them.
    static let prefix = "offline:"
    static func isOffline(_ id: String?) -> Bool { id?.hasPrefix(prefix) == true }

    private var router: OfflineRouter { OfflineRouter(pack: pack) }
    /// Names the file the trip numbers in an ID belong to: after an update they mean other trips.
    private let stamp: String

    init(pack: OfflinePack) {
        self.pack = pack
        stamp = Self.prefix + pack.info.id + ":" + pack.info.built.filter(\.isNumber) + ":"
    }

    // MARK: Requests

    /// A request of the client, read from its URL.
    struct Request: Sendable {
        enum Kind: String, Sendable { case plan, stoptimes, geocode, stops, trip, refresh = "refresh-itinerary" }
        let kind: Kind
        let values: [String: String]

        init?(_ url: URL) {
            guard let kind = Kind(rawValue: url.lastPathComponent),
                  let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
            self.kind = kind
            values = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        }

        subscript(_ name: String) -> String? { values[name].flatMap { $0.isEmpty ? nil : $0 } }
        func int(_ name: String) -> Int? { self[name].flatMap(Int.init) }
        func point(_ name: String) -> LatLon? { self[name].flatMap(LatLon.init(apiValue:)) }

        /// The ID or page cursor of an earlier offline answer the request goes on from.
        var offlineID: String? {
            [self["pageCursor"], self["tripId"], self["itineraryId"]].compactMap { $0 }.first(where: OfflineAnswers.isOffline)
        }

        /// What a timetable alone can answer. Not: step-free ways, bikes on board, driving or shared bikes to the stop,
        /// stops in between, and going on from a page of the server.
        var isAnswerable: Bool {
            switch kind {
            case .plan:
                if let cursor = self["pageCursor"], !OfflineAnswers.isOffline(cursor) { return false }
                return self["pedestrianProfile"] != "WHEELCHAIR" && self["requireBikeTransport"] != "true" && self["via"] == nil
                    && (self["preTransitModes"] ?? "WALK") == "WALK" && (self["postTransitModes"] ?? "WALK") == "WALK"
                    && values["transitModes"] != ""
            case .geocode: return self["text"] != nil && (self["type"] ?? "STOP") == "STOP"
            case .stoptimes, .stops: return true
            case .trip, .refresh: return offlineID != nil
            }
        }
    }

    /// The answer as the model the client decodes (`PlanResponse`, `StopTimesResponse`, `[GeocodeMatch]`, `[MapStop]`,
    /// `Itinerary`), or nil when the place, the day or the vehicle is not in this timetable.
    func answer(_ r: Request, now: Date = Date()) -> Any? {
        guard r.isAnswerable, r.offlineID.map({ $0.hasPrefix(stamp) }) ?? true else { return nil }
        switch r.kind {
        case .plan: return plan(r, now: now)
        case .stoptimes: return departures(r, now: now)
        case .geocode: return search(r)
        case .stops: return mapStops(r)
        case .trip: return r["tripId"].flatMap(trip)
        case .refresh: return r["itineraryId"].flatMap(itinerary)
        }
    }

    // MARK: Plan

    /// Start or destination: a point, or a stop with its platforms.
    private struct End {
        let point: LatLon
        let name: String
        let stopId: String?
        let access: [OfflineRouter.Access]
        /// Boarding here needs no walk.
        let own: Set<Int>
        /// All itineraries on a page use the same formatted coordinates in their IDs.
        let apiValue: String

        init(point: LatLon, name: String, stopId: String? = nil, access: [OfflineRouter.Access], own: Set<Int> = []) {
            self.point = point
            self.name = name
            self.stopId = stopId
            self.access = access
            self.own = own
            apiValue = point.apiValue
        }
    }

    /// At most this many stops around a point: enough for the middle of a big city.
    private static let maxAccess = 250

    private func end(_ value: String?, name: String, walk: Int, pace: Double) -> End? {
        guard let value else { return nil }
        if let point = LatLon(apiValue: value) {
            let near = pack.stops(near: point, metres: Double(walk) / pace).prefix(Self.maxAccess)
            return End(point: point, name: name, access: near.map { .init(stop: $0.stop, seconds: Int($0.metres * pace), metres: $0.metres) })
        }
        let own = pack.stops(id: value)
        guard let first = own.max(by: { calls($0) < calls($1) }) else { return nil }
        let point = pack.coordinate(first)
        var access = own.map { OfflineRouter.Access(stop: $0, seconds: 0, metres: 0) }
        let known = Set(own)
        // The same place in another operator's timetable, and stops around the corner.
        for s in pack.stops(near: point, metres: Double(walk) / pace).prefix(Self.maxAccess) where !known.contains(s.stop) {
            access.append(.init(stop: s.stop, seconds: Int(s.metres * pace), metres: s.metres))
        }
        return End(point: point, name: pack.string(pack.stopName[first]), stopId: value, access: access, own: known)
    }

    private func calls(_ stop: Int) -> Int { Int(pack.stopCalls[stop + 1] - pack.stopCalls[stop]) }

    private func plan(_ r: Request, now: Date) -> PlanResponse? {
        let pace = OfflineRouter.pace(speed: r["pedestrianSpeed"].flatMap(Double.init))
        guard let from = end(r["fromPlace"], name: "START", walk: r.int("maxPreTransitTime") ?? 900, pace: pace),
              let to = end(r["toPlace"], name: "END", walk: r.int("maxPostTransitTime") ?? 900, pace: pace),
              !from.access.isEmpty, !to.access.isEmpty else { return nil }
        var q = OfflineRouter.Query(from: from.access, to: to.access, time: Int((r["time"].flatMap(DateParsing.parse) ?? now).timeIntervalSince1970))
        q.arriveBy = r["arriveBy"] == "true"
        q.pace = pace
        q.modes = modes(r["transitModes"])
        q.minTransfer = ((r.int("minTransferTime") ?? 0) + (r.int("additionalTransferTime") ?? 0)) * 60
        if let n = r.int("maxTransfers") { q.maxTransfers = min(n, 8) }
        let asked = q.arriveBy
        var isFirstPage = true
        if let cursor = r["pageCursor"] {
            // "…:F:<time>" goes on later, "…:L:<time>" earlier.
            let parts = cursor.dropFirst(stamp.count).split(separator: ":")
            guard parts.count == 2, let time = Int(parts[1]) else { return nil }
            (q.arriveBy, q.time, isFirstPage) = (parts[0] == "L", time, false)
        }
        let day = pack.day(of: date(q.time))
        let spill = !pack.covers(day: day)
        let page = router.list(q, count: r.int("numItineraries") ?? 5)
        let journeys = spill ? page.journeys.filter { pack.day(of: date($0.arrival - $0.egress.seconds)) >= day } : page.journeys
        if spill && journeys.isEmpty { return nil }
        let later = q.arriveBy ? page.edge.map { $0 + 1 } : page.frontier
        let earlier = q.arriveBy ? page.frontier : page.edge.map { $0 - 1 }
        var direct: [Itinerary] = []
        if !spill, isFirstPage, (r["directModes"] ?? "WALK").split(separator: ",").contains("WALK"), from.stopId == nil || to.stopId == nil || from.stopId != to.stopId {
            let metres = from.point.distance(to: to.point), seconds = Int(metres * pace)
            if metres > 0, seconds <= r.int("maxDirectTime") ?? 1800 {
                let start = asked ? q.time - seconds : q.time
                direct = [Itinerary(id: "", duration: seconds, startTime: date(start), endTime: date(start + seconds), transfers: 0,
                                    legs: [walk(from: place(from), to: place(to), start: start, seconds: seconds, metres: metres)])]
            }
        }
        return PlanResponse(direct: direct, itineraries: journeys.map { itinerary($0, from: from, to: to, pace: pace) },
                            previousPageCursor: earlier.map { stamp + "L:\($0)" }, nextPageCursor: later.map { stamp + "F:\($0)" })
    }

    private static let trains: Set<String> = ["HIGHSPEED_RAIL", "LONG_DISTANCE", "NIGHT_RAIL", "REGIONAL_RAIL"]

    /// The API's list of modes as the numbers in the file; nil for all.
    private func modes(_ value: String?) -> Set<UInt8>? {
        guard let value else { return nil }
        var names = Set(value.split(separator: ",").map(String.init))
        if names.contains("TRANSIT") { return nil }
        if names.contains("RAIL") { names.formUnion(Self.trains) }
        // Feeds that only say "train" (GTFS type 2): with any train asked for they stay, the client looks again by name.
        if !names.isDisjoint(with: Self.trains) { names.insert("RAIL") }
        return Set(OfflinePack.modes.indices.filter { names.contains(OfflinePack.modes[$0]) }.map(UInt8.init))
    }

    // MARK: Models

    private func date(_ seconds: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(seconds)) }

    private func place(_ end: End) -> Place {
        Place(name: end.name, stopId: end.stopId, parentId: nil, lat: end.point.lat, lon: end.point.lon, tz: pack.info.timezone,
              scheduledArrival: nil, scheduledDeparture: nil)
    }

    private func place(_ stop: Int, arrival: Int? = nil, departure: Int? = nil) -> Place {
        let p = pack.coordinate(stop), track = pack.optional(pack.stopPlatform[stop])
        return Place(name: pack.string(pack.stopName[stop]), stopId: pack.string(pack.stopId[stop]), parentId: pack.optional(pack.stopParent[stop]),
                     lat: p.lat, lon: p.lon, tz: pack.info.timezone, arrival: arrival.map(date), departure: departure.map(date),
                     scheduledArrival: arrival.map(date), scheduledDeparture: departure.map(date), track: track, scheduledTrack: track)
    }

    private func end(_ stop: Int) -> SegmentStop {
        let p = pack.coordinate(stop)
        return SegmentStop(name: pack.string(pack.stopName[stop]), stopId: pack.string(pack.stopId[stop]), lat: p.lat, lon: p.lon)
    }

    private func stop(_ pattern: Int, _ position: Int) -> Int { Int(pack.callStop[Int(pack.patternStops[pattern]) + position]) }
    private func length(_ pattern: Int) -> Int { Int(pack.patternStops[pattern + 1] - pack.patternStops[pattern]) }

    private func hex(_ color: UInt32) -> String? { color == OfflinePack.none ? nil : String(format: "%06X", Int(color)) }

    private func tripId(_ trip: Int, _ day: Int) -> String { stamp + "\(trip).\(day)" }

    private func headsign(_ pattern: Int) -> String {
        pack.optional(pack.patternHeadsign[pattern]) ?? pack.string(pack.stopName[stop(pattern, length(pattern) - 1)])
    }

    private func walk(from: Place, to: Place, start: Int, seconds: Int, metres: Double) -> Leg {
        var a = from, b = to
        a.departure = date(start)
        b.arrival = date(start + seconds)
        return Leg(mode: "WALK", from: a, to: b, duration: seconds, startTime: date(start), endTime: date(start + seconds),
                   scheduledStartTime: date(start), scheduledEndTime: date(start + seconds), realTime: false,
                   distance: (metres * OfflineRouter.detour).rounded(), headsign: nil, routeColor: nil, routeTextColor: nil, routeShortName: nil,
                   displayName: nil, agencyName: nil, agencyUrl: nil, agencyFareUrl: nil, routeUrl: nil, ticketUrls: nil, routeId: nil, tripId: nil,
                   legGeometry: EncodedPolyline(coordinates: [from.coordinate, to.coordinate]))
    }

    private func ride(_ r: OfflineRouter.Ride) -> Leg {
        let stops = (r.board...r.alight).map { i in
            place(stop(r.pattern, i), arrival: i > r.board ? router.arrival(OfflineRouter.Ride(pattern: r.pattern, trip: r.trip, day: r.day, board: i, alight: i)) : nil,
                  departure: i < r.alight ? router.departure(OfflineRouter.Ride(pattern: r.pattern, trip: r.trip, day: r.day, board: i, alight: i)) : nil)
        }
        let start = router.departure(r), arrival = router.arrival(r), route = Int(pack.patternRoute[r.pattern])
        let short = pack.optional(pack.routeShort[route])
        var leg = Leg(mode: OfflinePack.modes[min(Int(pack.routeMode[route]), OfflinePack.modes.count - 1)], from: stops[0], to: stops[stops.count - 1],
                      duration: arrival - start, startTime: date(start), endTime: date(arrival), scheduledStartTime: date(start),
                      scheduledEndTime: date(arrival), realTime: false, distance: nil, headsign: headsign(r.pattern),
                      routeColor: hex(pack.routeColor[route]), routeTextColor: hex(pack.routeTextColor[route]), routeShortName: short,
                      displayName: short ?? pack.optional(pack.tripName[r.trip]), agencyName: pack.optional(pack.routeAgency[route]),
                      agencyUrl: nil, agencyFareUrl: nil, routeUrl: nil, ticketUrls: nil, routeId: nil, tripId: tripId(r.trip, r.day),
                      intermediateStops: Array(stops.dropFirst().dropLast()), legGeometry: EncodedPolyline(coordinates: stops.map(\.coordinate)))
        leg.tripShortName = pack.optional(pack.tripName[r.trip])
        leg.routeLongName = pack.optional(pack.routeLong[route])
        leg.tripFrom = end(stop(r.pattern, 0))
        leg.tripTo = end(stop(r.pattern, length(r.pattern) - 1))
        return leg
    }

    private func itinerary(_ j: OfflineRouter.Journey, from: End, to: End, pace: Double) -> Itinerary {
        var legs: [Leg] = []
        if !from.own.contains(j.access.stop) {
            legs.append(walk(from: place(from), to: place(j.access.stop), start: j.departure, seconds: j.access.seconds, metres: j.access.metres))
        }
        for (index, r) in j.rides.enumerated() {
            var leg = ride(r)
            if let last = legs.last, last.isTransit {
                if last.to.stopId != leg.from.stopId {
                    let metres = last.to.coordinate.distance(to: leg.from.coordinate)
                    let previous = j.rides[index - 1]
                    let seconds = router.transfer(from: stop(previous.pattern, previous.alight), to: stop(r.pattern, r.board), pace: pace)
                        ?? max(60, Int(metres * pace))
                    legs.append(walk(from: last.to, to: leg.from, start: Int(last.endTime.timeIntervalSince1970), seconds: seconds, metres: metres))
                } else if let n = leg.tripShortName, n == last.tripShortName, n.contains(where: \.isNumber) {
                    // The same train, cut in two in the timetable: stay seated.
                    leg.interlineWithPreviousLeg = true
                }
            }
            legs.append(leg)
        }
        if !to.own.contains(j.egress.stop) {
            legs.append(walk(from: place(j.egress.stop), to: place(to), start: j.arrival - j.egress.seconds, seconds: j.egress.seconds, metres: j.egress.metres))
        }
        let rides = j.rides.map { "\($0.pattern).\($0.trip).\($0.day).\($0.board).\($0.alight)" }.joined(separator: "_")
        func text(_ e: End, _ a: OfflineRouter.Access) -> String { "\(e.apiValue),\(a.stop),\(e.own.contains(a.stop) ? 1 : 0)" }
        return Itinerary(id: stamp + [text(from, j.access), rides, text(to, j.egress), String(Int(pace * 1000))].joined(separator: ";"),
                         duration: j.arrival - j.departure, startTime: date(j.departure), endTime: date(j.arrival),
                         transfers: legs.filter { $0.isTransit && $0.interlineWithPreviousLeg != true }.count - 1, legs: legs)
    }

    /// The route an ID stands for, built again (a saved trip asks for its live times every minute or two).
    private func itinerary(_ id: String) -> Itinerary? {
        let parts = id.dropFirst(stamp.count).split(separator: ";", omittingEmptySubsequences: false)
        guard id.hasPrefix(stamp), parts.count == 4, let p = Int(parts[3]), p > 0, p <= Int(OfflineRouter.detour / 0.3 * 1000) else { return nil }
        let pace = Double(p) / 1000
        func end(_ s: Substring, _ name: String) -> (End, OfflineRouter.Access)? {
            let v = s.split(separator: ",")
            guard v.count == 4, let point = LatLon(apiValue: v[0] + "," + v[1]), let stop = Int(v[2]), stop >= 0, stop < pack.stopCount else { return nil }
            let own = v[3] == "1", metres = own ? 0 : pack.coordinate(stop).distance(to: point)
            return (End(point: point, name: own ? pack.string(pack.stopName[stop]) : name, stopId: own ? pack.string(pack.stopId[stop]) : nil,
                        access: [], own: own ? [stop] : []), .init(stop: stop, seconds: Int(metres * pace), metres: metres))
        }
        var rides: [OfflineRouter.Ride] = []
        for ride in parts[1].split(separator: "_", omittingEmptySubsequences: false) {
            let fields = ride.split(separator: ".", omittingEmptySubsequences: false)
            let v = fields.compactMap { Int($0) }
            guard fields.count == 5, v.count == 5, v[0] >= 0, v[0] < pack.patternCount,
                  v[1] >= Int(pack.patternTrips[v[0]]), v[1] < Int(pack.patternTrips[v[0] + 1]),
                  pack.runs(service: pack.tripService[v[1]], day: v[2]), v[3] >= 0, v[3] < v[4], v[4] < length(v[0]),
                  pack.callFlags[Int(pack.patternStops[v[0]]) + v[3]] & 1 == 0,
                  pack.callFlags[Int(pack.patternStops[v[0]]) + v[4]] & 2 == 0 else { return nil }
            let next = OfflineRouter.Ride(pattern: v[0], trip: v[1], day: v[2], board: v[3], alight: v[4])
            if let last = rides.last {
                guard let walk = router.transfer(from: stop(last.pattern, last.alight), to: stop(next.pattern, next.board), pace: pace),
                      router.arrival(last) + walk <= router.departure(next) else { return nil }
            }
            rides.append(next)
        }
        guard let from = end(parts[0], "START"), let to = end(parts[2], "END"), let first = rides.first, let last = rides.last,
              from.1.stop == stop(first.pattern, first.board), to.1.stop == stop(last.pattern, last.alight) else { return nil }
        let j = OfflineRouter.Journey(access: from.1, rides: rides, egress: to.1, departure: router.departure(first) - from.1.seconds,
                                      arrival: router.arrival(last) + to.1.seconds)
        return itinerary(j, from: from.0, to: to.0, pace: pace)
    }

    /// The whole trip of a vehicle.
    private func trip(_ id: String) -> Itinerary? {
        let fields = id.dropFirst(stamp.count).split(separator: ".", omittingEmptySubsequences: false)
        let v = fields.compactMap { Int($0) }
        guard id.hasPrefix(stamp), fields.count == 2, v.count == 2, v[0] >= 0, v[0] < pack.tripStart.count,
              pack.runs(service: pack.tripService[v[0]], day: v[1]) else { return nil }
        let pattern = pack.pattern(ofTrip: v[0])
        let leg = ride(.init(pattern: pattern, trip: v[0], day: v[1], board: 0, alight: length(pattern) - 1))
        return Itinerary(id: id, duration: leg.duration, startTime: leg.startTime, endTime: leg.endTime, transfers: 0, legs: [leg])
    }

    // MARK: Departures

    private func departures(_ r: Request, now: Date) -> StopTimesResponse? {
        var stops: [Int]
        let radius = r.int("radius")
        if let id = r["stopId"] {
            stops = pack.stops(id: id)
            guard let first = stops.first else { return nil }
            let name = pack.stopName[first], known = Set(stops)
            // The platforms around it, and the same station in another operator's timetable.
            stops += pack.stops(near: pack.coordinate(first), metres: Double(max(radius ?? 0, 300))).filter {
                !known.contains($0.stop) && ($0.metres <= Double(radius ?? 0) || pack.stopName[$0.stop] == name)
            }.map(\.stop)
        } else if let center = r.point("center"), pack.info.covers(center) {
            stops = pack.stops(near: center, metres: Double(radius ?? 500)).map(\.stop)
        } else { return nil }
        let time = Int((r["time"].flatMap(DateParsing.parse) ?? now).timeIntervalSince1970)
        guard router.covers(time, day: pack.day(of: date(time))) else { return nil }
        let modes = modes(r["mode"])
        let window = r.int("window"), count = max(1, min(r.int("n") ?? 20, 1000))
        let found = calls(at: stops, from: time, window: window, count: count, modes: modes)
        return StopTimesResponse(stopTimes: found.map { stopTime($0.ride, at: $0.time) }, place: nil, nextPageCursor: nil)
    }

    /// Departures at the stops from a time on, in order: all within `window` seconds, else the next `count`.
    private func calls(at stops: [Int], from time: Int, window: Int?, count: Int, modes: Set<UInt8>?) -> [(ride: OfflineRouter.Ride, time: Int)] {
        let day = pack.day(of: date(time))
        let end = time + (window ?? 24 * 3600)
        let last = min(pack.info.days - 1, pack.day(of: date(max(time, end))) + 1)
        let days = (max(0, day - pack.previousServiceDays)...last).map { ($0, pack.start(ofDay: $0)) }
        var found: [(ride: OfflineRouter.Ride, time: Int)] = []
        for s in stops {
            for c in Int(pack.stopCalls[s])..<Int(pack.stopCalls[s + 1]) {
                let p = Int(pack.atPattern[c]), position = Int(pack.atPosition[c])
                guard position < length(p) - 1, pack.callFlags[Int(pack.patternStops[p]) + position] & 1 == 0 else { continue }
                if let modes, !modes.contains(pack.routeMode[Int(pack.patternRoute[p])]) { continue }
                for (d, start) in days {
                    var taken = 0
                    for (trip, t) in router.trips(of: p, at: position, day: d, dayStart: start, from: time) {
                        guard t <= end, window != nil || taken < count else { break }
                        found.append((.init(pattern: p, trip: trip, day: d, board: position, alight: length(p) - 1), t))
                        taken += 1
                    }
                }
            }
        }
        found.sort { $0.time < $1.time }
        return window == nil ? Array(found.prefix(count)) : found
    }

    private func stopTime(_ r: OfflineRouter.Ride, at time: Int) -> StopTime {
        let route = Int(pack.patternRoute[r.pattern]), short = pack.optional(pack.routeShort[route])
        let arrival = r.board > 0 ? router.arrival(.init(pattern: r.pattern, trip: r.trip, day: r.day, board: r.board, alight: r.board)) : nil
        var s = StopTime(place: place(stop(r.pattern, r.board), arrival: arrival, departure: time),
                         mode: OfflinePack.modes[min(Int(pack.routeMode[route]), OfflinePack.modes.count - 1)], realTime: false, headsign: headsign(r.pattern),
                         agencyName: pack.optional(pack.routeAgency[route]), routeId: nil, tripId: tripId(r.trip, r.day), routeShortName: short,
                         displayName: short ?? pack.optional(pack.tripName[r.trip]), routeColor: hex(pack.routeColor[route]),
                         routeTextColor: hex(pack.routeTextColor[route]), tripCancelled: nil)
        s.tripFrom = end(stop(r.pattern, 0))
        s.tripTo = end(stop(r.pattern, length(r.pattern) - 1))
        s.tripShortName = pack.optional(pack.tripName[r.trip])
        s.routeLongName = pack.optional(pack.routeLong[route])
        s.nextStops = UpcomingStops(names: ((r.board + 1)..<min(length(r.pattern), r.board + 1 + UpcomingStops.kept)).map { pack.string(pack.stopName[stop(r.pattern, $0)]) })
        return s
    }

    // MARK: Stops

    private func search(_ r: Request) -> [GeocodeMatch]? {
        guard let text = r["text"] else { return nil }
        return pack.places(named: text, near: r.point("place"), limit: r.int("numResults") ?? 10).map { hit in
            let s = Int(pack.placeStop[hit.place]), p = pack.coordinate(s)
            return GeocodeMatch(type: "STOP", name: pack.string(pack.stopName[s]), id: pack.optional(pack.stopParent[s]) ?? pack.string(pack.stopId[s]),
                                lat: p.lat, lon: p.lon, street: nil, houseNumber: nil, country: pack.info.country, areas: [], category: nil)
        }
    }

    /// The most stops drawn at once; the busiest win when the map shows more.
    private static let maxMapStops = 400

    private func mapStops(_ r: Request) -> [MapStop]? {
        guard let low = r.point("min"), let high = r.point("max") else { return nil }
        let lat = min(low.lat, high.lat)...max(low.lat, high.lat), lon = min(low.lon, high.lon)...max(low.lon, high.lon)
        guard pack.info.covers(LatLon(lat: (lat.lowerBound + lat.upperBound) / 2, lon: (lon.lowerBound + lon.upperBound) / 2)) else { return nil }
        var inside = (0..<pack.stopCount).filter { lat.contains(Double(pack.stopLat[$0]) / 1e6) && lon.contains(Double(pack.stopLon[$0]) / 1e6) }
        if inside.count > Self.maxMapStops {
            inside = Array(inside.map { ($0, calls($0)) }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }.prefix(Self.maxMapStops).map(\.0))
        }
        return inside.map { s in
            let p = pack.coordinate(s)
            let here = Set((Int(pack.stopCalls[s])..<Int(pack.stopCalls[s + 1])).prefix(200).map { pack.routeMode[Int(pack.patternRoute[Int(pack.atPattern[$0])])] })
            return MapStop(name: pack.string(pack.stopName[s]), stopId: pack.string(pack.stopId[s]), parentId: pack.optional(pack.stopParent[s]),
                           lat: p.lat, lon: p.lon, importance: nil, modes: here.sorted().map { OfflinePack.modes[min(Int($0), OfflinePack.modes.count - 1)] })
        }
    }
}

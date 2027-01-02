// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Wishes from the wish board (build 132): the same connection at another time (#45), train
/// colours by kind (#40), hidden stops (#38) and kinds of transport shown less (#39).
final class WishBoardTests: XCTestCase {
    private let t0 = 1_791_360_000.0   // Wednesday 7 Oct 2026, 10:00 in Vienna

    private func time(_ minutes: Int) -> Date { Date(timeIntervalSince1970: t0 + Double(minutes) * 60) }

    /// Stops lie on a line, 0.01° of latitude apart, by the number in their name.
    private func leg(_ mode: String, _ from: Int, _ to: Int, start: Int, end: Int, line: String? = nil) throws -> Leg {
        func iso(_ m: Int) -> String { DateParsing.format(time(m)) }
        func place(_ n: Int) -> String { "{\"name\":\"S\(n)\",\"stopId\":\"s\(n)\",\"lat\":\(48 + Double(n) * 0.01),\"lon\":16}" }
        let ride = mode == "WALK" ? "" : ",\"tripId\":\"\(line ?? mode)-\(start)\",\"routeShortName\":\"\(line ?? mode)\""
        let json = """
        {"mode":"\(mode)","from":\(place(from)),"to":\(place(to)),"duration":\((end - start) * 60),
         "startTime":"\(iso(start))","endTime":"\(iso(end))",
         "scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))","realTime":false\(ride),
         "legGeometry":{"points":"","precision":6,"length":0}}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    private func route(_ id: String, _ legs: [Leg]) -> Itinerary {
        let rides = legs.filter(\.isTransit).count
        return Itinerary(id: id, duration: Int(legs[legs.count - 1].endTime.timeIntervalSince(legs[0].startTime)),
                         startTime: legs[0].startTime, endTime: legs[legs.count - 1].endTime,
                         transfers: max(0, rides - 1), legs: legs)
    }

    /// Walk to S1, bus 7 to S2, tram 2 to S3, walk to S4.
    private func built() throws -> Itinerary {
        route("A", [try leg("WALK", 0, 1, start: 0, end: 5), try leg("BUS", 1, 2, start: 6, end: 16, line: "7"),
                    try leg("TRAM", 2, 3, start: 20, end: 30, line: "2"), try leg("WALK", 3, 4, start: 30, end: 34)])
    }

    /// Bus 7 leaves S1 every 10 minutes (…, -4, 6, 16, 26 …), tram 2 leaves S2 every 15 (5, 20, 35 …).
    /// Each answer also holds a faster other line, which must never be taken.
    private func timetable() -> RouteShift.Search {
        let make: @Sendable (Int, Int, Int, String, String) throws -> Itinerary = { from, to, start, mode, line in
            func l(_ m: String, _ a: Int, _ b: Int, _ s: Int, _ e: Int, _ n: String?) throws -> Leg {
                func iso(_ m: Int) -> String { DateParsing.format(Date(timeIntervalSince1970: 1_791_360_000.0 + Double(m) * 60)) }
                func place(_ n: Int) -> String { "{\"name\":\"S\(n)\",\"stopId\":\"s\(n)\",\"lat\":\(48 + Double(n) * 0.01),\"lon\":16}" }
                let ride = m == "WALK" ? "" : ",\"tripId\":\"\(n ?? m)-\(s)\",\"routeShortName\":\"\(n ?? m)\""
                let json = """
                {"mode":"\(m)","from":\(place(a)),"to":\(place(b)),"duration":\((e - s) * 60),"startTime":"\(iso(s))","endTime":"\(iso(e))",
                 "scheduledStartTime":"\(iso(s))","scheduledEndTime":"\(iso(e))","realTime":false\(ride),"legGeometry":{"points":"","precision":6,"length":0}}
                """
                return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
            }
            var legs: [Leg] = []
            if from == 0 { legs.append(try l("WALK", 0, 1, start - 6, start - 1, nil)) }
            let rideFrom = from == 0 ? 1 : from
            let rideTo = to == 4 ? 3 : to
            legs.append(try l(mode, rideFrom, rideTo, start, start + 10, line))
            if to == 4 { legs.append(try l("WALK", 3, 4, start + 10, start + 14, nil)) }
            return Itinerary(id: "\(line)@\(start)", duration: 0, startTime: legs[0].startTime, endTime: legs[legs.count - 1].endTime,
                             transfers: 0, legs: legs)
        }
        return { from, to, time, arriveBy in
            let minute = Int((time.timeIntervalSince1970 - 1_791_360_000.0) / 60)
            let bus = from.name == "S0"
            let starts = bus ? stride(from: -44, through: 96, by: 10).map { $0 } : stride(from: -40, through: 95, by: 15).map { $0 }
            let a = bus ? 0 : 2, b = bus ? 2 : 4
            let usable = arriveBy
                ? Array(starts.filter { $0 + 10 + (b == 4 ? 4 : 0) <= minute }.suffix(3))
                : Array(starts.filter { $0 - (a == 0 ? 6 : 0) >= minute }.prefix(3))
            var list = try usable.map { try make(a, b, $0, bus ? "BUS" : "TRAM", bus ? "7" : "2") }
            if let s = usable.first { list.insert(try make(a, b, s + 1, "BUS", "X"), at: 0) }
            return list
        }
    }

    func testSameConnectionOneDepartureLaterKeepsTheLines() async throws {
        let moved = try await XCTUnwrapAsync(try await RouteShift.shift(try built(), .later, search: timetable()))
        let rides = moved.transitLegs
        XCTAssertEqual(rides.map(\.lineName), ["7", "2"])
        XCTAssertEqual(rides[0].startTime, time(16))
        // The bus arrives at 26: the tram at 35 is the first one it still reaches.
        XCTAssertEqual(rides[1].startTime, time(35))
        XCTAssertEqual(moved.endTime, time(49))
        XCTAssertNotNil(moved.builtFrom)
    }

    func testSameConnectionOneDepartureEarlier() async throws {
        let moved = try await XCTUnwrapAsync(try await RouteShift.shift(try built(), .earlier, search: timetable()))
        let rides = moved.transitLegs
        XCTAssertEqual(rides.map(\.lineName), ["7", "2"])
        XCTAssertEqual(rides[0].startTime, time(-4))
        XCTAssertEqual(rides[1].startTime, time(20))
    }

    func testOnlyRidesAndWalksCanMove() throws {
        XCTAssertTrue(RouteShift.canShift(try built()))
        let bike = route("B", [try leg("BIKE", 0, 1, start: 0, end: 5), try leg("BUS", 1, 2, start: 6, end: 16, line: "7")])
        XCTAssertFalse(RouteShift.canShift(bike))
        XCTAssertFalse(RouteShift.canShift(route("C", [try leg("WALK", 0, 1, start: 0, end: 5)])))
    }

    func testNoSuchLineGivesNothing() async throws {
        let none: RouteShift.Search = { _, _, _, _ in [] }
        let moved = try await RouteShift.shift(try built(), .later, search: none)
        XCTAssertNil(moved)
    }

    // MARK: Train colours (#40)

    private struct Train: RouteStyled {
        var mode = "REGIONAL_RAIL"
        var routeColor: String? = nil
        var routeTextColor: String? = nil
        var routeShortName: String?
        var displayName: String?
    }

    func testDutchSprinterAndIntercityGetDifferentColours() {
        let sprinter = Train(routeShortName: "Sprinter", displayName: "Sprinter")
        let intercity = Train(routeShortName: "Intercity", displayName: "Intercity")
        XCTAssertEqual(ModeStyle.railTier(sprinter), .regional)
        XCTAssertEqual(ModeStyle.railTier(intercity), .intercity)
        XCTAssertNotEqual(sprinter.lineColors.background, intercity.lineColors.background)
        XCTAssertEqual(ModeStyle.railTier(Train(mode: "LONG_DISTANCE", routeShortName: "ICE 615")), .highSpeed)
        XCTAssertEqual(ModeStyle.railTier(Train(routeShortName: "IC 3037")), .intercity)
        XCTAssertEqual(ModeStyle.railTier(Train(mode: "NIGHT_RAIL", routeShortName: "NJ 40466")), .night)
        XCTAssertNil(ModeStyle.railTier(Train(mode: "SUBURBAN", routeShortName: "S3")))
        XCTAssertNil(ModeStyle.railTier(Train(mode: "BUS", routeShortName: "IC")))
    }

    func testNoTrainIsTheOrangeOfADelay() {
        for train in [Train(routeShortName: "Sprinter"), Train(routeShortName: "Intercity"), Train(routeShortName: "RE 5"),
                      Train(mode: "LONG_DISTANCE", routeShortName: "123")] {
            let hex = train.lineColors.background
            XCTAssertNotEqual(hex, "D0571B")
            XCTAssertNotEqual(hex.uppercased(), Palette.delay.light.uppercased())
            XCTAssertGreaterThanOrEqual(LineColors.contrast(LineColors.RGB(hex: hex)!, LineColors.white), 4.5)
        }
    }

    func testAnOperatorColourStillWins() {
        XCTAssertEqual(Train(routeColor: "FFC917", routeShortName: "Intercity").lineColors.background, "FFC917")
    }

    // MARK: Nearby: hidden stops (#38) and kinds shown less (#39)

    private func group(_ id: String, _ name: String, lat: Double, modes: [String]) throws -> StopGroup {
        let times = try modes.enumerated().map { i, mode -> StopTime in
            let json = """
            {"place":{"name":"\(name)","stopId":"\(id)","lat":\(lat),"lon":16,"departure":"\(DateParsing.format(time(i + 1)))",
             "scheduledDeparture":"\(DateParsing.format(time(i + 1)))"},"mode":"\(mode)","realTime":false,"headsign":"X",
             "tripId":"t\(i)","routeShortName":"\(i)","agencyName":"A","source":"s","cancelled":false,"tripCancelled":false}
            """
            return try TransitousClient.makeDecoder().decode(StopTime.self, from: Data(json.utf8))
        }
        return StopGroup(id: id, name: name, coordinate: LatLon(lat: lat, lon: 16), stopIds: [id], departures: times, distance: nil)
    }

    func testHiddenStopsLeaveNearbyAndComeBack() throws {
        let a = try group("a", "Hauptplatz", lat: 48.0, modes: ["BUS"])
        let b = try group("b", "Bahnhof", lat: 48.01, modes: ["REGIONAL_RAIL"])
        var raw = NearbyPrefs.adding(a, to: "")
        raw = NearbyPrefs.adding(a, to: raw)   // twice is once
        XCTAssertEqual(NearbyPrefs.hidden(raw).count, 1)
        XCTAssertEqual(NearbyPrefs.visible([a, b], hidden: NearbyPrefs.hidden(raw)).map(\.id), ["b"])
        // The same stop in another load: other group ID, same stop ID.
        let again = StopGroup(id: "parent", name: "Hauptplatz", coordinate: a.coordinate, stopIds: ["a"], departures: a.departures)
        XCTAssertTrue(NearbyPrefs.visible([again], hidden: NearbyPrefs.hidden(raw)).isEmpty)
        raw = NearbyPrefs.removing("a", from: raw)
        XCTAssertEqual(NearbyPrefs.visible([a, b], hidden: NearbyPrefs.hidden(raw)).count, 2)
    }

    /// Tester feedback 12.12.2026: a citizens' bus fills the board at home.
    func testHiddenLineLeavesNearbyOnlyAroundWhereItWasHidden() throws {
        let stop = try group("a", "Hauptplatz", lat: 48.0, modes: ["BUS", "BUS", "REGIONAL_RAIL"])   // lines "0", "1" (bus), "2" (train)
        let bus1 = stop.departures[1]
        var raw = NearbyPrefs.addingLine(bus1, to: "")
        raw = NearbyPrefs.addingLine(bus1, to: raw)   // twice is once
        // Only a place rounded to about 1 km is kept (the list can sync with iCloud).
        XCTAssertEqual(NearbyPrefs.hiddenLines(raw).first?.lat, NearbyPrefs.coarse(bus1.place.lat))
        XCTAssertEqual(NearbyPrefs.coarse(51.96234), 51.96)
        let lines = NearbyPrefs.hiddenLines(raw)
        XCTAssertEqual(lines.map(\.id), ["bus|1"])
        XCTAssertEqual(NearbyPrefs.visible(stop.departures, lines: lines).compactMap(\.routeShortName), ["0", "2"])
        // A train "1" is another line; so is the bus "1" of a city 100 km away.
        let train1 = try group("t", "Bahnhof", lat: 48.0, modes: ["BUS", "REGIONAL_RAIL"]).departures[1]
        XCTAssertFalse(NearbyPrefs.isHidden(train1, lines: lines))
        let far = try group("f", "Markt", lat: 49.0, modes: ["BUS", "BUS"]).departures[1]
        XCTAssertFalse(NearbyPrefs.isHidden(far, lines: lines))
        raw = NearbyPrefs.removingLine(lines[0], from: raw)
        XCTAssertEqual(NearbyPrefs.visible(stop.departures, lines: NearbyPrefs.hiddenLines(raw)).count, 3)
    }

    /// #430: late in the evening the stop where something still leaves comes first, not the closest one.
    func testNextDepartureFirstOrdersByWhatYouCanStillCatch() throws {
        var far = try group("a", "Kirche", lat: 48.0, modes: ["BUS"])                        // leaves at +1, 1.2 km away
        far.distance = 1200
        var here = try group("b", "Hauptplatz", lat: 48.01, modes: ["BUS", "BUS"])            // +1, +2, you are at it
        here.distance = 30
        var close = try group("c", "Schule", lat: 48.02, modes: ["BUS", "BUS", "TRAM"])       // +1, +2, +3, 2 min walk
        close.distance = 100
        var closer = try group("d", "Post", lat: 48.03, modes: ["BUS"])                       // +1, also at the stop, closer
        closer.distance = 10
        XCTAssertEqual(NearbyPrefs.nextCatchable(close, now: time(0)), time(2))
        XCTAssertNil(NearbyPrefs.nextCatchable(far, now: time(0)))   // a 20 min walk to a bus in 1 min
        let ordered = NearbyPrefs.bySoonest([far, here, close, closer], now: time(0))
        XCTAssertEqual(ordered.map(\.id), ["d", "b", "c", "a"])
    }

    // MARK: Nearby: only stops with a departure soon

    /// A stop with one bus each: minutes from now by the timetable, the delay, and whether it is cancelled.
    private func stop(_ id: String, _ buses: (at: Int, delay: Int, cancelled: Bool)...) throws -> StopGroup {
        let times = try buses.enumerated().map { i, bus -> StopTime in
            let json = """
            {"place":{"name":"\(id)","stopId":"\(id)","lat":48,"lon":16,"departure":"\(DateParsing.format(time(bus.at + bus.delay)))",
             "scheduledDeparture":"\(DateParsing.format(time(bus.at)))"},"mode":"BUS","realTime":\(bus.delay != 0),"headsign":"X",
             "tripId":"\(id)\(i)","routeShortName":"\(i)","agencyName":"A","source":"s","cancelled":\(bus.cancelled),"tripCancelled":false}
            """
            return try TransitousClient.makeDecoder().decode(StopTime.self, from: Data(json.utf8))
        }
        return StopGroup(id: id, name: id, coordinate: LatLon(lat: 48, lon: 16), stopIds: [id], departures: times, distance: nil)
    }

    func testOnlyStopsWithADepartureWithinTheChosenTimeStay() throws {
        let stops = [try stop("a", (5, 0, false)), try stop("b", (30, 0, false)), try stop("c", (31, 0, false)), try stop("d", (61, 0, false))]
        XCTAssertEqual(NearbyPrefs.within(stops, minutes: 30, now: time(0)).map(\.id), ["a", "b"])
        XCTAssertEqual(NearbyPrefs.within(stops, minutes: 60, now: time(0)).map(\.id), ["a", "b", "c"])
        // Off, and a stored value that is no choice: today's board.
        XCTAssertEqual(NearbyPrefs.within(stops, minutes: 0, now: time(0)).count, 4)
        XCTAssertEqual(NearbyPrefs.within(stops, minutes: 7, now: time(0)).count, 4)
    }

    func testLiveTimeCountsAndCancelledDeparturesDoNot() throws {
        let late = try stop("late", (25, 10, false))       // 25 by the timetable, leaves in 35
        let early = try stop("early", (33, -5, false))     // 33 by the timetable, leaves in 28
        let cancelled = try stop("cancelled", (10, 0, true), (45, 0, false))
        let replaced = try stop("replaced", (10, 0, true), (20, 0, false))
        let all = [late, early, cancelled, replaced]
        XCTAssertEqual(NearbyPrefs.within(all, minutes: 30, now: time(0)).map(\.id), ["early", "replaced"])
        XCTAssertEqual(NearbyPrefs.within(all, minutes: 60, now: time(0)).count, 4)
    }

    /// Nothing known is not "nothing leaves": no departures loaded, or an old board whose departures have all left.
    func testStopsWithoutKnownDeparturesStay() throws {
        let unknown = try stop("unknown"), old = try stop("old", (-20, 0, false)), later = try stop("later", (-20, 0, false), (90, 0, false))
        XCTAssertEqual(NearbyPrefs.within([unknown, old, later], minutes: 30, now: time(0)).map(\.id), ["unknown", "old"])
    }

    func testAHiddenLineDoesNotKeepAStopOnTheBoard() throws {
        let both = try stop("a", (5, 0, false), (50, 0, false))   // lines "0" and "1"
        let lines = NearbyPrefs.hiddenLines(NearbyPrefs.addingLine(both.departures[0], to: ""))
        var shown = both
        shown.departures = NearbyPrefs.visible(both.departures, lines: lines)
        XCTAssertTrue(NearbyPrefs.within([shown], minutes: 30, now: time(0)).isEmpty)
        XCTAssertEqual(NearbyPrefs.within([shown], minutes: 60, now: time(0)).count, 1)
    }

    func testBusStopsFoldBelowButMixedStopsStay() throws {
        let bus = try group("a", "Hauptplatz", lat: 48.0, modes: ["BUS", "BUS"])
        let rail = try group("b", "Stadtbahn", lat: 48.01, modes: ["TRAM"])
        let mixed = try group("c", "Bahnhof", lat: 48.02, modes: ["BUS", "REGIONAL_RAIL"])
        let less = NearbyPrefs.less(NearbyPrefs.encode([.bus]))
        let split = NearbyPrefs.split([bus, rail, mixed], less: less)
        XCTAssertEqual(split.main.map(\.id), ["b", "c"])
        XCTAssertEqual(split.folded.map(\.id), ["a"])
        // Only buses around: nothing folded, the board is not empty.
        XCTAssertEqual(NearbyPrefs.split([bus], less: less).main.map(\.id), ["a"])
        XCTAssertEqual(NearbyPrefs.split([bus, rail], less: []).folded.count, 0)
    }
}

/// `XCTUnwrap` for an optional that comes out of an `await`.
private func XCTUnwrapAsync<T>(_ value: T?, file: StaticString = #filePath, line: UInt = #line) throws -> T {
    try XCTUnwrap(value, file: file, line: line)
}

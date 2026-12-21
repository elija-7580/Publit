import XCTest
@testable import Publit

final class TripGuideTests: XCTestCase {
    private let t0 = 1_791_360_000.0

    private func leg(_ mode: String, _ from: (String, Double), _ to: (String, Double), start: Int, end: Int,
                     stops: [(String, Double, Int)] = []) throws -> Leg {
        func iso(_ m: Int) -> String { DateParsing.format(Date(timeIntervalSince1970: t0 + Double(m) * 60)) }
        let mid = stops.map { s in
            "{\"name\":\"\(s.0)\",\"lat\":48,\"lon\":\(s.1),\"arrival\":\"\(iso(s.2))\",\"departure\":\"\(iso(s.2))\"}"
        }.joined(separator: ",")
        let json = """
        {"mode":"\(mode)","from":{"name":"\(from.0)","lat":48,"lon":\(from.1),"departure":"\(iso(start))"},
         "to":{"name":"\(to.0)","lat":48,"lon":\(to.1),"arrival":"\(iso(end))"},
         "duration":\((end - start) * 60),"startTime":"\(iso(start))","endTime":"\(iso(end))",
         "scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))",
         "realTime":true,"intermediateStops":[\(mid)],"legGeometry":{"points":"","precision":6,"length":0}}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    private func at(_ minute: Double) -> Date { Date(timeIntervalSince1970: t0 + minute * 60) }

    private func trip() throws -> Itinerary {
        let legs = [try leg("WALK", ("Home", 11.000), ("A", 11.004), start: 0, end: 5),
                    try leg("SUBWAY", ("A", 11.004), ("D", 11.040), start: 8, end: 20,
                            stops: [("B", 11.016, 12), ("C", 11.028, 16)]),
                    try leg("WALK", ("D", 11.040), ("D", 11.040), start: 20, end: 20),
                    try leg("BUS", ("D", 11.040), ("E", 11.060), start: 24, end: 30),
                    try leg("WALK", ("E", 11.060), ("Office", 11.063), start: 30, end: 34)]
        return Itinerary(id: "g", duration: 34 * 60, startTime: legs[0].startTime, endTime: legs[4].endTime,
                         transfers: 1, legs: legs)
    }

    /// Tester feedback 12.12.2026: the train stood outside the station (no live times), and the guide
    /// went on to the walk while he was still in it.
    func testRideStaysTheStageWhileYouAreStillOnBoardAfterItsArrivalTime() throws {
        let it = try trip()
        let steps = TripGuide.steps(it)
        let ride = try XCTUnwrap(steps.firstIndex { $0.kind == .ride && $0.legIndex == 1 })
        let onTheLine = LatLon(lat: 48, lon: 11.022)
        XCTAssertEqual(TripGuide.timeIndex(steps, it, at: at(21)), ride + 1, "by the clock the ride is over")
        XCTAssertEqual(TripGuide.current(steps, it, at: at(21), location: onTheLine), ride, "between B and C: still riding")
        XCTAssertTrue(TripGuide.ridePosition(it.legs[1], at: at(21), location: onTheLine).fromGPS)
        XCTAssertEqual(TripGuide.current(steps, it, at: at(21), location: LatLon(lat: 48, lon: 11.040)), ride + 1, "at the stop: got off")
        XCTAssertEqual(TripGuide.current(steps, it, at: at(21), location: LatLon(lat: 48.01, lon: 11.022)), ride + 1, "away from the line")
        XCTAssertEqual(TripGuide.current(steps, it, at: at(21), location: nil), ride + 1, "no fix: the clock")
        XCTAssertEqual(TripGuide.current(steps, it, at: at(55), location: onTheLine), TripGuide.timeIndex(steps, it, at: at(55)),
                       "half an hour later the fix no longer holds the ride")
        XCTAssertFalse(TripGuide.stillAboard(it.legs[1], at: at(15), location: onTheLine), "during the ride the clock is right anyway")
    }

    /// #431: no fix (tunnel, location off) and the clock has moved on: "Still on board" keeps the ride by hand.
    func testStillOnBoardByHandKeepsTheRideUntilYouGetOffOrItRunsOut() throws {
        let it = try trip()
        let steps = TripGuide.steps(it)
        let ride = try XCTUnwrap(steps.firstIndex { $0.kind == .ride && $0.legIndex == 1 })
        XCTAssertNil(TripGuide.holdable(steps, it, live: ride, at: at(15)), "during the ride there is nothing to hold")
        XCTAssertNil(TripGuide.holdable(steps, it, live: ride - 1, at: at(5)), "before the ride either")
        let after = TripGuide.current(steps, it, at: at(21), location: nil)
        XCTAssertEqual(TripGuide.holdable(steps, it, live: after, at: at(21)), ride)
        XCTAssertNil(TripGuide.holdable(steps, it, live: TripGuide.current(steps, it, at: at(61), location: nil), at: at(61)),
                     "more than half an hour after the last arrival")
        XCTAssertEqual(TripGuide.current(steps, it, at: at(21), location: nil, heldLeg: 1), ride)
        XCTAssertEqual(TripGuide.current(steps, it, at: at(27), location: nil, heldLeg: 1), ride, "even with the next bus due")
        XCTAssertEqual(TripGuide.current(steps, it, at: at(21), location: LatLon(lat: 48, lon: 11.040), heldLeg: 1), after,
                       "at the stop you get off at: the hold lets go")
        XCTAssertTrue(TripGuide.holdOver(steps, live: after, heldLeg: 1), "past the held ride: the screen drops the hold")
        XCTAssertFalse(TripGuide.holdOver(steps, live: ride, heldLeg: 1), "still on the held ride")
        XCTAssertFalse(TripGuide.holdOver(steps, live: after, heldLeg: nil))
        XCTAssertEqual(TripGuide.current(steps, it, at: at(51), location: nil, heldLeg: 1),
                       TripGuide.current(steps, it, at: at(51), location: nil), "runs out after half an hour")
        XCTAssertEqual(TripGuide.current(steps, it, at: at(10), location: nil, heldLeg: 1),
                       TripGuide.current(steps, it, at: at(10), location: nil), "a hold never jumps ahead")

        let defaults = try XCTUnwrap(UserDefaults(suiteName: "AboardHoldTests"))
        defaults.removePersistentDomain(forName: "AboardHoldTests")
        AboardHold.hold("t", legIndex: 1, defaults: defaults)
        XCTAssertEqual(AboardHold.leg(for: "t", defaults: defaults), 1)
        AboardHold.release("t", defaults: defaults)
        XCTAssertNil(AboardHold.leg(for: "t", defaults: defaults))
    }

    /// Tester feedback 12.12.2026: a section by car showed 1 min for a drive of 15 min.
    func testStreetRouteFasterThanAnyCarIsNotShown() throws {
        let from = LatLon(lat: 51.9607, lon: 7.6261), to = LatLon(lat: 51.906, lon: 7.659)   // 6.5 km apart
        func route(_ seconds: Int) throws -> Itinerary {
            let l = try leg("CAR", ("A", 7.6261), ("B", 7.659), start: 0, end: seconds / 60)
            return Itinerary(id: "c", duration: seconds, startTime: l.startTime, endTime: l.endTime, transfers: 0, legs: [l])
        }
        XCTAssertFalse(TransitousClient.plausibleStreetRoute(try route(60), from: from, to: to, mode: "CAR"))
        XCTAssertTrue(TransitousClient.plausibleStreetRoute(try route(683), from: from, to: to, mode: "CAR"))
        XCTAssertFalse(TransitousClient.plausibleStreetRoute(try route(300), from: from, to: to, mode: "BIKE"))
        XCTAssertTrue(TransitousClient.plausibleStreetRoute(try route(1500), from: from, to: to, mode: "BIKE"))
        XCTAssertTrue(TransitousClient.plausibleStreetRoute(try route(30), from: from, to: LatLon(lat: 51.9612, lon: 7.63), mode: "CAR"),
                      "a short hop may take half a minute")
    }

    /// Treporti: 81 min on foot to the pier at the destination, then the ferry to Burano and back.
    func testRouteThatPassesTheDestinationIsADetour() throws {
        let legs = [try leg("WALK", ("Cavallino", 11.000), ("Treporti", 11.068), start: 0, end: 81),
                    try leg("FERRY", ("Treporti", 11.068), ("Burano", 11.040), start: 81, end: 96),
                    try leg("WALK", ("Burano", 11.040), ("Burano", 11.040), start: 96, end: 98),
                    try leg("FERRY", ("Burano", 11.040), ("Treporti", 11.068), start: 105, end: 120),
                    try leg("WALK", ("Treporti", 11.068), ("Treporti centro", 11.069), start: 120, end: 121)]
        let detour = Itinerary(id: "d", duration: 121 * 60, startTime: legs[0].startTime, endTime: legs[4].endTime,
                               transfers: 1, legs: legs)
        XCTAssertTrue(detour.isDetour)
        XCTAssertFalse(try trip().isDetour, "an ordinary route with a short walk at the end")
        XCTAssertEqual([detour, try trip()].withoutDetours.map(\.id), ["g"])
    }

    /// Punta Sabbioni → Cannaregio: the server liked a 30 min walk to arrive one minute earlier.
    func testLongWalkStaysOnlyWhenItSavesTime() throws {
        func route(_ id: String, _ start: Int, _ end: Int, walk: Int) throws -> Itinerary {
            let legs = [try leg("FERRY", ("Punta Sabbioni", 12.42), ("Lido", 12.36), start: start, end: end - walk),
                        try leg("WALK", ("Lido", 12.36), ("Cannaregio", 12.33), start: end - walk, end: end)]
            return Itinerary(id: id, duration: (end - start) * 60, startTime: legs[0].startTime, endTime: legs[1].endTime,
                             transfers: 0, legs: legs)
        }
        let boat = try route("boat", 0, 86, walk: 7)
        let walkOneMinute = try route("walk1", 0, 85, walk: 30)
        let walkMuchFaster = try route("walk20", 0, 60, walk: 28)
        XCTAssertEqual(Reach.preferShortWalks(short: [boat], long: [walkOneMinute]).map(\.id), ["boat"])
        XCTAssertEqual(Set(Reach.preferShortWalks(short: [boat], long: [walkMuchFaster]).map(\.id)), ["boat", "walk20"])
        XCTAssertEqual(Reach.preferShortWalks(short: [], long: [walkOneMinute]).map(\.id), ["walk1"])
    }

    /// Brig → Visp: the short- and long-walk searches both found the R91, each walking to Steig 1
    /// a little differently; every connection showed twice.
    func testSameRideWalkedToDifferentlyIsListedOnce() throws {
        func route(_ id: String, walkStart: Int, train: (Int, Int), line: String = "TRAIN") throws -> Itinerary {
            let legs = [try leg("WALK", ("Here", 7.990), ("Brig", 7.988), start: walkStart, end: train.0),
                        try leg(line, ("Brig", 7.988), ("Visp", 7.882), start: train.0, end: train.1)]
            return Itinerary(id: id, duration: (train.1 - walkStart) * 60, startTime: legs[0].startTime,
                             endTime: legs[1].endTime, transfers: 0, legs: legs)
        }
        let short = try route("s", walkStart: 27, train: (29, 35))
        let long = try route("l", walkStart: 25, train: (29, 35))
        let later = try route("later", walkStart: 34, train: (36, 43))
        XCTAssertEqual(Reach.preferShortWalks(short: [short, later], long: [long]).map(\.id), ["s", "later"])
        // Copies left over (a server page, "board here" making them equal): the one with less walking stays.
        XCTAssertEqual([long, short, later].uniqueRides.map(\.id), ["s", "later"])
        // Another vehicle at the same minute is another connection.
        let bus = try route("bus", walkStart: 27, train: (29, 35), line: "BUS")
        XCTAssertEqual([short, bus].uniqueRides.map(\.id), ["s", "bus"])
    }

    func testStagesSkipTheShortChangeWalk() throws {
        let kinds = TripGuide.steps(try trip()).map { "\($0.kind.rawValue)\($0.legIndex)" }
        XCTAssertEqual(kinds, ["walk0", "wait1", "ride1", "wait3", "ride3", "walk4", "arrive4"])
    }

    func testStageFollowsTheClock() throws {
        let it = try trip(), steps = TripGuide.steps(it)
        func kind(_ m: Double) -> String { let s = steps[TripGuide.timeIndex(steps, it, at: at(m))]; return "\(s.kind.rawValue)\(s.legIndex)" }
        XCTAssertEqual(kind(-10), "walk0")
        XCTAssertEqual(kind(6), "wait1")
        XCTAssertEqual(kind(10), "ride1")
        XCTAssertEqual(kind(21), "wait3")
        XCTAssertEqual(kind(26), "ride3")
        XCTAssertEqual(kind(31), "walk4")
        XCTAssertEqual(kind(40), "arrive4")
    }

    func testTripEndsAtTheDestinationOrLaterByItself() throws {
        let it = try trip()
        let office = LatLon(lat: 48, lon: 11.063)
        XCTAssertFalse(TripGuide.isFinished(it, at: at(25), location: office), "still riding: not over at the door")
        XCTAssertTrue(TripGuide.isFinished(it, at: at(31), location: office))
        XCTAssertFalse(TripGuide.isFinished(it, at: at(31), location: LatLon(lat: 48, lon: 11.060)))
        XCTAssertFalse(TripGuide.isFinished(it, at: at(40), location: nil))
        XCTAssertTrue(TripGuide.isFinished(it, at: at(45), location: nil))
    }

    func testOnlyCurrentNearbyWalkUsesGPSProgress() throws {
        let route = WalkRoute(leg: try trip().legs[0])
        let halfway = LatLon(lat: 48, lon: 11.002)
        let active = try XCTUnwrap(route.livePosition(of: halfway, isActive: true))
        XCTAssertGreaterThan(active.remaining, 0)
        XCTAssertLessThan(active.remaining, route.length * route.scale)
        XCTAssertNil(route.livePosition(of: halfway, isActive: false), "preview retains its full distance")
        XCTAssertNil(route.livePosition(of: LatLon(lat: 48.1, lon: 11.002), isActive: true), "far-away GPS must not shorten a route")
        XCTAssertNil(route.livePosition(of: nil, isActive: true))
    }

    func testPositionMovesTheStage() throws {
        let it = try trip(), steps = TripGuide.steps(it)
        // Already at the stop while the clock still says walking.
        XCTAssertEqual(steps[TripGuide.current(steps, it, at: at(2), location: LatLon(lat: 48, lon: 11.0042))].kind, .wait)
        // Still far from the stop when the walk should be over.
        XCTAssertEqual(steps[TripGuide.current(steps, it, at: at(6), location: LatLon(lat: 48, lon: 11.0))].kind, .walk)
        XCTAssertEqual(steps[TripGuide.current(steps, it, at: at(6), location: nil)].kind, .wait)
    }

    func testRidePositionFromGPSAndStopsLeft() throws {
        let ride = try trip().legs[1]
        let between = TripGuide.ridePosition(ride, at: at(13), location: LatLon(lat: 48, lon: 11.022))
        XCTAssertTrue(between.fromGPS)
        guard case .between(let i, let f) = between.progress else { return XCTFail("\(between.progress)") }
        XCTAssertEqual(i, 1)
        XCTAssertEqual(f, 0.5, accuracy: 0.1)
        XCTAssertEqual(TripGuide.stopsLeft(between.progress, count: 4), 2)
        let atC = TripGuide.ridePosition(ride, at: at(15), location: LatLon(lat: 48, lon: 11.0281))
        XCTAssertEqual(atC.progress, .atStop(index: 2))
        XCTAssertEqual(TripGuide.stopsLeft(atC.progress, count: 4), 1)
        // Far from the line: the timetable estimate.
        let off = TripGuide.ridePosition(ride, at: at(13), location: LatLon(lat: 48.05, lon: 11.022))
        XCTAssertFalse(off.fromGPS)
    }

    func testMissedWhenStillAtTheStopAfterDeparture() throws {
        let it = try trip(), steps = TripGuide.steps(it)
        let ride = steps[2]
        XCTAssertEqual(TripGuide.check(ride, it, at: at(14), location: LatLon(lat: 48, lon: 11.004), accuracy: 10, walk: nil), .missed)
        XCTAssertEqual(TripGuide.check(ride, it, at: at(14), location: LatLon(lat: 48, lon: 11.028), accuracy: 10, walk: nil), .fine)
    }

    /// 16.12.2026: a trip started an hour and a half before its first bus said "You seem to be off the route".
    func testNotOffTheRouteBeforeTheWalkIsDue() throws {
        let it = try trip(), steps = TripGuide.steps(it)
        XCTAssertEqual(steps[0].kind, .walk)
        let walk = WalkRoute(leg: it.legs[0])
        let elsewhere = LatLon(lat: 48.01, lon: 11.002)
        XCTAssertEqual(TripGuide.timeIndex(steps, it, at: at(-90)), 0, "the first walk is the stage long before the trip")
        XCTAssertEqual(TripGuide.check(steps[0], it, at: at(-90), location: elsewhere, accuracy: 10, walk: walk), .fine)
        XCTAssertEqual(TripGuide.check(steps[0], it, at: at(-1), location: elsewhere, accuracy: 10, walk: walk), .fine)
        XCTAssertEqual(TripGuide.check(steps[0], it, at: at(1), location: elsewhere, accuracy: 10, walk: walk), .offRoute,
                       "once the walk is due, being away from it counts")
        XCTAssertEqual(TripGuide.check(steps[0], it, at: at(1), location: LatLon(lat: 48, lon: 11.002), accuracy: 10, walk: walk), .fine)
    }

    func testTurnKinds() {
        XCTAssertEqual(WalkRoute.turnKind(90), .right)
        XCTAssertEqual(WalkRoute.turnKind(-90), .left)
        XCTAssertEqual(WalkRoute.turnKind(-45), .slightLeft)
        XCTAssertEqual(WalkRoute.turnKind(150), .sharpRight)
        XCTAssertEqual(WalkRoute.turnKind(175), .uTurn)
        XCTAssertNil(WalkRoute.turnKind(20))
    }

    private func walkLeg() throws -> Leg {
        let res = try TransitousClient.makeDecoder().decode(PlanResponse.self, from: Fixtures.data("plan_walk_steps"))
        return try XCTUnwrap(res.itineraries.first?.legs.first)
    }

    func testStairsFollowTheWalkingDirection() throws {
        let leg = try walkLeg()
        XCTAssertEqual(leg.steps?.count, 13)
        let route = WalkRoute(leg: leg)
        let stairs = route.maneuvers.filter { $0.kind == .stairsDown }
        XCTAssertEqual(stairs.map(\.level), [-1, -2])
        XCTAssertFalse(route.maneuvers.contains { $0.kind == .stairsUp })
        XCTAssertEqual(route.maneuvers.first?.kind, .start)
        XCTAssertEqual(route.maneuvers.last?.kind, .arrive)
        // Entrance codes are not street names.
        XCTAssertFalse(route.maneuvers.contains { $0.street == "HO06" })
        XCTAssertEqual(stairs.first?.instruction(destination: "x"), "Take the stairs down (level −1)")
        // Shown distances follow the router's total, not the flat map line.
        XCTAssertEqual(route.maneuvers.reduce(0) { $0 + $1.distance }, leg.distance ?? 0, accuracy: 1)
    }

    func testPositionOnTheWalk() throws {
        let route = WalkRoute(leg: try walkLeg())
        let p = try XCTUnwrap(PathGeometry.point(at: 60, on: route.path))
        let pos = try XCTUnwrap(route.position(of: p))
        XCTAssertEqual(pos.along, 60, accuracy: 2)
        XCTAssertLessThan(pos.offset, 1)
        XCTAssertEqual(route.maneuvers[pos.index].kind, .stairsDown)
        XCTAssertFalse(WalkRoute.isOffRoute(pos, accuracy: 10))
        let away = try XCTUnwrap(route.position(of: LatLon(lat: p.lat + 0.002, lon: p.lon)))
        XCTAssertTrue(WalkRoute.isOffRoute(away, accuracy: 10))
    }

    func testStepsSurviveSavingATrip() throws {
        let res = try TransitousClient.makeDecoder().decode(PlanResponse.self, from: Fixtures.data("plan_walk_steps"))
        let it = try XCTUnwrap(res.itineraries.first)
        let data = try JSONFile<Itinerary>.encoder.encode(it)
        let back = try TransitousClient.makeDecoder().decode(Itinerary.self, from: data)
        XCTAssertEqual(back.legs.first?.steps?.count, 13)
        XCTAssertEqual(WalkRoute(leg: back.legs[0]).maneuvers, WalkRoute(leg: it.legs[0]).maneuvers)
    }
}

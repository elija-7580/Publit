// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// Where a route changes, named on the map, and stepping through its legs (#221).
final class RouteChangePointsTests: XCTestCase {
    private let t0 = 1_791_360_000.0

    private func leg(_ mode: String, _ from: (String, Double, Double), _ to: (String, Double, Double),
                     start: Double, end: Double, line: String = "", interline: Bool = false) throws -> Leg {
        func iso(_ m: Double) -> String { DateParsing.format(Date(timeIntervalSince1970: t0 + m * 60)) }
        let name = mode == "WALK" ? "" : ",\"routeShortName\":\"\(line)\""
        let seated = interline ? ",\"interlineWithPreviousLeg\":true" : ""
        let json = """
        {"mode":"\(mode)","from":{"name":"\(from.0)","lat":\(from.1),"lon":\(from.2)},
         "to":{"name":"\(to.0)","lat":\(to.1),"lon":\(to.2)},
         "duration":\(Int((end - start) * 60)),"startTime":"\(iso(start))","endTime":"\(iso(end))",
         "scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))",
         "realTime":false\(name)\(seated),"legGeometry":{"points":"","precision":6,"length":0}}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    private func route(_ legs: [Leg]) -> Itinerary {
        Itinerary(id: "r", duration: 3600, startTime: legs[0].startTime, endTime: legs[legs.count - 1].endTime,
                  transfers: max(0, legs.filter(\.isTransit).count - 1), legs: legs)
    }

    private let home = ("Home", 48.1300, 11.5500)
    private let stopA = ("Harras", 48.1180, 11.5370)
    private let stopB = ("Sendlinger Tor", 48.1335, 11.5670)
    /// Across the road from `stopB` (about 250 m): a short walk between the two rides.
    private let stopC = ("Sendlinger Tor (Tram)", 48.1355, 11.5690)
    private let goal = ("Office", 48.1450, 11.5900)

    /// Walk, bus, walk, bus, walk (the Reddit report): both boardings and the stop you leave the
    /// first bus at are on the map, named.
    func testWalkBusWalkBusWalkNamesEveryPlaceYouGetOnAndOff() throws {
        let it = route([
            try leg("WALK", home, stopA, start: 0, end: 5),
            try leg("BUS", stopA, stopB, start: 6, end: 18, line: "62"),
            try leg("WALK", stopB, stopC, start: 18, end: 22),
            try leg("BUS", stopC, ("Ostbahnhof", 48.1270, 11.6050), start: 25, end: 35, line: "100"),
            try leg("WALK", ("Ostbahnhof", 48.1270, 11.6050), goal, start: 35, end: 45),
        ])
        let points = RouteChangePoints.of(it)
        XCTAssertEqual(points.map(\.role), [.board, .alight, .board, .alight])
        XCTAssertEqual(points.map(\.name), ["Harras", "Sendlinger Tor", "Sendlinger Tor (Tram)", "Ostbahnhof"])
        XCTAssertEqual(points.map(\.legIndex), [1, 1, 3, 3])
    }

    /// Off one train and onto the next at the same platform: one mark, the boarding one.
    func testChangeAtTheSameStopIsOneMark() throws {
        let it = route([
            try leg("SUBWAY", stopA, stopB, start: 0, end: 10, line: "U6"),
            try leg("SUBWAY", (stopB.0, stopB.1 + 0.0001, stopB.2), goal, start: 12, end: 20, line: "U1"),
        ])
        let points = RouteChangePoints.of(it)
        XCTAssertEqual(points.map(\.role), [.board, .board])
        XCTAssertEqual(points.map(\.legIndex), [0, 1])
    }

    /// The vehicle goes on as another line: you stay seated, so there is no change to mark.
    func testStayingSeatedIsNoChange() throws {
        let it = route([
            try leg("BUS", stopA, stopB, start: 0, end: 10, line: "52"),
            try leg("BUS", stopB, goal, start: 10, end: 20, line: "62", interline: true),
        ])
        XCTAssertEqual(RouteChangePoints.of(it).map(\.legIndex), [0])
    }

    /// The last ride's stop is the destination's mark, not a change.
    func testRideToTheDestinationHasNoGetOffMark() throws {
        let it = route([try leg("WALK", home, stopA, start: 0, end: 5),
                        try leg("BUS", stopA, goal, start: 6, end: 20, line: "62")])
        XCTAssertEqual(RouteChangePoints.of(it).map(\.role), [.board])
    }

    /// Showing the walk between two buses keeps the stop you leave and the one you board strong.
    func testAWalkTouchesTheStopsAtBothItsEnds() throws {
        let it = route([
            try leg("WALK", home, stopA, start: 0, end: 5),
            try leg("BUS", stopA, stopB, start: 6, end: 18, line: "62"),
            try leg("WALK", stopB, stopC, start: 18, end: 22),
            try leg("BUS", stopC, goal, start: 25, end: 35, line: "100"),
        ])
        let points = RouteChangePoints.of(it)
        XCTAssertEqual(points.filter { RouteChangePoints.touches($0, leg: 2, in: it) }.map(\.name),
                       ["Sendlinger Tor", "Sendlinger Tor (Tram)"])
        XCTAssertEqual(points.filter { RouteChangePoints.touches($0, leg: 0, in: it) }.map(\.name), ["Harras"])
        XCTAssertFalse(points.contains { RouteChangePoints.touches($0, leg: 9, in: it) })
    }

    func testFramePointsCoverBothEndsOfAWalk() throws {
        let it = route([try leg("WALK", home, stopA, start: 0, end: 5),
                        try leg("BUS", stopA, goal, start: 6, end: 20, line: "62")])
        let points = RouteChangePoints.framePoints(it, leg: 0)
        XCTAssertTrue(points.contains(LatLon(lat: home.1, lon: home.2)))
        XCTAssertTrue(points.contains(LatLon(lat: stopA.1, lon: stopA.2)))
        XCTAssertTrue(RouteChangePoints.framePoints(it, leg: 7).isEmpty)
    }

    func testSteppingThroughTheLegsStopsAtTheEnds() throws {
        let it = route([try leg("WALK", home, stopA, start: 0, end: 5),
                        try leg("BUS", stopA, goal, start: 6, end: 20, line: "62")])
        XCTAssertEqual(RouteChangePoints.step(from: nil, by: 1, in: it), 0)
        XCTAssertEqual(RouteChangePoints.step(from: nil, by: -1, in: it), 1)
        XCTAssertEqual(RouteChangePoints.step(from: 0, by: 1, in: it), 1)
        XCTAssertNil(RouteChangePoints.step(from: 1, by: 1, in: it))
        XCTAssertNil(RouteChangePoints.step(from: 0, by: -1, in: it))
    }

    /// The decoded Munich fixture: every ride's boarding is marked once, in route order.
    func testFixtureMarksEveryBoarding() throws {
        let res = try TransitousClient.makeDecoder().decode(PlanResponse.self, from: Fixtures.data("plan_muc"))
        for it in res.itineraries {
            let boardings = RouteChangePoints.of(it).filter { $0.role == .board }.map(\.legIndex)
            let rides = it.legs.indices.filter { it.legs[$0].isTransit && it.legs[$0].interlineWithPreviousLeg != true }
            XCTAssertEqual(boardings, rides)
        }
    }
}

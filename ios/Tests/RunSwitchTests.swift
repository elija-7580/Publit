// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Caught an earlier (or later) run of the same line than planned: the live trip follows it.
final class RunSwitchTests: XCTestCase {
    private let t0 = 1_791_360_000.0   // Wednesday 7 Oct 2026, 10:00 in Vienna
    private let metresPerDegree = 6_371_000.0 * .pi / 180
    /// Stops S0 … S5 due north, 0.01° apart; two minutes between stops.
    private var stopMetres: Double { 0.01 * metresPerDegree }
    private var speed: Double { stopMetres / 120 }

    private func time(_ minutes: Double) -> Date { Date(timeIntervalSince1970: t0 + minutes * 60) }
    private func iso(_ m: Double) -> String { DateParsing.format(time(m)) }

    private func place(_ n: Int, arr: Double? = nil, dep: Double? = nil) -> String {
        var s = "{\"name\":\"S\(n)\",\"stopId\":\"s\(n)\",\"lat\":\(48 + Double(n) * 0.01),\"lon\":16"
        if let arr { s += ",\"arrival\":\"\(iso(arr))\",\"scheduledArrival\":\"\(iso(arr))\"" }
        if let dep { s += ",\"departure\":\"\(iso(dep))\",\"scheduledDeparture\":\"\(iso(dep))\"" }
        return s + "}"
    }

    private func decodeLeg(_ json: String) throws -> Leg {
        try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    /// U1 from S0 at minute `start` to S5, two minutes between stops.
    private func u1(start: Double, trip: String) throws -> Leg {
        let shape = EncodedPolyline(coordinates: (0...50).map { LatLon(lat: 48 + Double($0) * 0.001, lon: 16) })
        let middle = (1...4).map { place($0, arr: start + Double($0) * 2, dep: start + Double($0) * 2) }.joined(separator: ",")
        return try decodeLeg("""
        {"mode":"SUBWAY","from":\(place(0, dep: start)),"to":\(place(5, arr: start + 10)),"duration":600,
         "startTime":"\(iso(start))","endTime":"\(iso(start + 10))","scheduledStartTime":"\(iso(start))",
         "scheduledEndTime":"\(iso(start + 10))","realTime":true,"tripId":"\(trip)","routeId":"U1","routeShortName":"U1",
         "headsign":"Leopoldau","intermediateStops":[\(middle)],
         "legGeometry":{"points":"\(shape.points.replacingOccurrences(of: "\\", with: "\\\\"))","precision":6,"length":51}}
        """)
    }

    private func walk(_ from: Int, _ to: Int, start: Double, end: Double) throws -> Leg {
        try decodeLeg("""
        {"mode":"WALK","from":\(place(from)),"to":\(place(to)),"duration":\(Int((end - start) * 60)),
         "startTime":"\(iso(start))","endTime":"\(iso(end))","scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))",
         "realTime":false,"legGeometry":{"points":"","precision":6,"length":0}}
        """)
    }

    private func route(_ id: String, _ legs: [Leg]) -> Itinerary {
        Itinerary(id: id, duration: Int(legs[legs.count - 1].endTime.timeIntervalSince(legs[0].startTime)),
                  startTime: legs[0].startTime, endTime: legs[legs.count - 1].endTime,
                  transfers: max(0, legs.filter(\.isTransit).count - 1), legs: legs)
    }

    /// Walk to S0, the U1 planned at minute 10, a short walk at the end.
    private func planned() throws -> Itinerary {
        route("plan-1", [try walk(-1, 0, start: 5, end: 10), try u1(start: 10, trip: "U1-10"), try walk(5, 6, start: 20, end: 25)])
    }

    private func fix(_ minute: Double, along metres: Double, accuracy: Double = 20) -> RideCheck.Fix {
        RideCheck.Fix(at: time(minute), point: LatLon(lat: 48 + metres / metresPerDegree, lon: 16), accuracy: accuracy)
    }

    private func departure(_ m: Double, trip: String, headsign: String = "Leopoldau") throws -> StopTime {
        let json = """
        {"place":{"name":"S0","stopId":"s0","lat":48,"lon":16,"departure":"\(iso(m))"},
         "mode":"SUBWAY","realTime":true,"headsign":"\(headsign)","tripId":"\(trip)","routeId":"U1","routeShortName":"U1"}
        """
        return try TransitousClient.makeDecoder().decode(StopTime.self, from: Data(json.utf8))
    }

    private func board() throws -> [StopTime] {
        try [4, 7, 10, 13, 16].map { try departure(Double($0), trip: "U1-\($0)") }
    }

    // MARK: Seen on another run

    func testEarlierUBahnSeenWhenBackAboveGround() throws {
        let it = try planned()
        // At S0 at 10:03:30, underground, up again at 10:09 between S2 and S3: the U1 of 10:04.
        let track = [fix(3.5, along: 0), fix(9, along: 5 * 60 * speed)]
        XCTAssertEqual(RunSwitch.ridesToCheck(it, at: time(9)), [1])
        let s = try XCTUnwrap(RunSwitch.sighting(track, leg: it.legs[1], legIndex: 1, now: time(9.2)))
        XCTAssertEqual(s.kind, .earlier)
        XCTAssertEqual(s.leftBoarding.timeIntervalSince(time(4)), 0, accuracy: 20)
        XCTAssertEqual(RunSwitch.pick(try board(), for: it.legs[1], sighting: s)?.tripId, "U1-4")
    }

    func testLaterRunSeenAlongTheLine() throws {
        let it = try planned()
        // Missed the 10:10, took the 10:13: on board along the line every 20 s.
        let track = stride(from: 13.5, through: 17, by: 1.0 / 3).map { fix($0, along: ($0 - 13) * 60 * speed) }
        let s = try XCTUnwrap(RunSwitch.sighting(track, leg: it.legs[1], legIndex: 1, now: time(17)))
        XCTAssertEqual(s.kind, .later)
        XCTAssertEqual(RunSwitch.pick(try board(), for: it.legs[1], sighting: s)?.tripId, "U1-13")
        // Still looked at well after its planned arrival (a run half an hour later).
        XCTAssertEqual(RunSwitch.ridesToCheck(it, at: time(40)), [1])
        XCTAssertEqual(RunSwitch.ridesToCheck(it, at: time(55)), [])
    }

    func testThePlannedRunIsNoSighting() throws {
        let it = try planned()
        let track = stride(from: 10.5, through: 14, by: 1.0 / 3).map { fix($0, along: ($0 - 10) * 60 * speed) }
        XCTAssertNil(RunSwitch.sighting(track, leg: it.legs[1], legIndex: 1, now: time(14)))
    }

    func testWalkingAlongTheLineIsNoSighting() throws {
        let it = try planned()
        let track = stride(from: 0, through: 8, by: 0.5).map { fix($0, along: $0 * 60 * 1.4) }
        XCTAssertNil(RunSwitch.sighting(track, leg: it.legs[1], legIndex: 1, now: time(8)))
    }

    func testAwayFromTheLineIsNoSighting() throws {
        let it = try planned()
        let track = [RideCheck.Fix(at: time(3), point: LatLon(lat: 48, lon: 16.05), accuracy: 20),
                     RideCheck.Fix(at: time(8), point: LatLon(lat: 48.03, lon: 16.05), accuracy: 20)]
        XCTAssertNil(RunSwitch.sighting(track, leg: it.legs[1], legIndex: 1, now: time(8)))
    }

    func testAPlannedRunRunningLateStaysYours() throws {
        let it = try planned()
        // Seen as if it left at 10:11:45 (late without live times): the 10:13 is not clearly closer.
        let s = RunSwitch.Sighting(legIndex: 1, kind: .later, leftBoarding: time(11.75), at: time(15), point: LatLon(lat: 48.01, lon: 16))
        XCTAssertNil(RunSwitch.pick(try board(), for: it.legs[1], sighting: s))
    }

    func testOtherDirectionIsNotYourRun() throws {
        let it = try planned()
        let s = RunSwitch.Sighting(legIndex: 1, kind: .earlier, leftBoarding: time(4), at: time(9), point: LatLon(lat: 48.03, lon: 16))
        let deps = [try departure(4, trip: "U1-back", headsign: "Oberlaa")]
        XCTAssertNil(RunSwitch.pick(deps, for: it.legs[1], sighting: s))
    }

    // MARK: Following it

    func testTripFollowsTheEarlierRun() throws {
        let it = try planned()
        let run = try u1(start: 4, trip: "U1-4")
        let cut = try XCTUnwrap(RunSwitch.ride(in: run, like: it.legs[1]))
        XCTAssertEqual(cut.from, 0)
        XCTAssertEqual(cut.to, 5)
        let s = RunSwitch.Sighting(legIndex: 1, kind: .earlier, leftBoarding: time(4), at: time(9),
                                   point: LatLon(lat: 48 + 5 * 60 * speed / metresPerDegree, lon: 16))
        XCTAssertTrue(RunSwitch.confirms(cut.leg, sighting: s))
        XCTAssertFalse(RunSwitch.confirms(try u1(start: 13, trip: "U1-13"), sighting: s), "not left yet")

        let rideId = OnBoardPlan.rideId(tripId: "U1-4", from: cut.from, to: cut.to)
        let new = try XCTUnwrap(RouteBuilder.otherRun(it, at: 1, ride: cut.leg, rideId: rideId, rest: nil))
        XCTAssertEqual(new.legs.map(\.mode), ["WALK", "SUBWAY", "WALK"])
        XCTAssertEqual(new.legs[0].endTime, time(4), "the walk ended when the U1 left")
        XCTAssertEqual(new.legs[1].tripId, "U1-4")
        XCTAssertEqual(new.legs[2].startTime, time(14), "the last walk moves with the arrival")
        XCTAssertEqual(new.endTime, time(19))
        XCTAssertEqual(RouteBuilder.refreshIds(of: new), [rideId], "the walks are not asked for")

        // A refresh of the ride keeps the moved walks as they are.
        let fresh = Itinerary(id: "trip", duration: 600, startTime: time(4), endTime: time(14), transfers: 0, legs: [run])
        let refreshed = try XCTUnwrap(OnBoardPlan.refreshed(rideId, trip: fresh))
        let again = try XCTUnwrap(RouteBuilder.refreshed(new, with: [rideId: refreshed]))
        XCTAssertEqual(again.legs.map(\.startTime), new.legs.map(\.startTime))
    }

    func testRestKeepsThePlannedChangeUnlessClearlyFaster() throws {
        let base = try planned()
        let bus = try decodeLeg("""
        {"mode":"BUS","from":\(place(5)),"to":\(place(9)),"duration":600,"startTime":"\(iso(22))","endTime":"\(iso(32))",
         "scheduledStartTime":"\(iso(22))","scheduledEndTime":"\(iso(32))","realTime":false,"tripId":"B-22",
         "legGeometry":{"points":"","precision":6,"length":0}}
        """)
        let it = route("plan-2", [base.legs[0], base.legs[1], bus])
        let ride = try XCTUnwrap(RunSwitch.ride(in: try u1(start: 4, trip: "U1-4"), like: it.legs[1])).leg
        func way(_ id: String, start: Double, end: Double, trip: String) throws -> Itinerary {
            let leg = try decodeLeg("""
            {"mode":"BUS","from":\(place(5)),"to":\(place(9)),"duration":600,"startTime":"\(iso(start))","endTime":"\(iso(end))",
             "scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))","realTime":false,"tripId":"\(trip)",
             "legGeometry":{"points":"","precision":6,"length":0}}
            """)
            return route(id, [leg])
        }
        let same = try way("a", start: 22, end: 32, trip: "B-22")
        let slightlySooner = try way("b", start: 16, end: 31, trip: "B-16")
        let tooEarly = try way("c", start: 12, end: 20, trip: "B-12")
        XCTAssertEqual(RunSwitch.rest([same, slightlySooner, tooEarly], after: ride, original: it, index: 1)?.id, "a")
        let muchSooner = try way("d", start: 16, end: 26, trip: "B-16b")
        XCTAssertEqual(RunSwitch.rest([same, muchSooner], after: ride, original: it, index: 1)?.id, "d")
        let new = try XCTUnwrap(RouteBuilder.otherRun(it, at: 1, ride: ride, rideId: "ride:0:5:U1-4", rest: muchSooner))
        XCTAssertEqual(new.legs.last?.tripId, "B-16b")
        XCTAssertEqual(new.endTime, time(26))
    }
}

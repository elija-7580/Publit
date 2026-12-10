// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// At least two minutes per change for the router, the real walk for the live verdict (U1 → 26A at Kagran, Dec 2026).
final class TransferTimeTests: XCTestCase {
    private let t0 = 1_791_360_000.0

    private func leg(_ mode: String, start: Int, end: Int, seconds: Int? = nil, distance: Double? = nil,
                     realTime: Bool = false) throws -> Leg {
        func iso(_ s: Int) -> String { DateParsing.format(Date(timeIntervalSince1970: t0 + Double(s))) }
        let (a, b) = (start * 60, seconds.map { start * 60 + $0 } ?? end * 60)
        let json = """
        {"mode":"\(mode)","from":{"name":"Kagran","lat":48.24,"lon":16.43},"to":{"name":"Kagran","lat":48.24,"lon":16.43},
         "duration":\(b - a),"startTime":"\(iso(a))","endTime":"\(iso(b))",
         "scheduledStartTime":"\(iso(a))","scheduledEndTime":"\(iso(b))",
         \(distance.map { "\"distance\":\($0)," } ?? "")
         "realTime":\(realTime),"legGeometry":{"points":"","precision":6,"length":0}}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    private func route(_ legs: [Leg]) -> Itinerary {
        Itinerary(id: "t", duration: 0, startTime: legs.first!.startTime, endTime: legs.last!.endTime,
                  transfers: legs.filter(\.isTransit).count - 1, legs: legs)
    }

    func testPlanAsksForTwoMinutesPerChange() {
        let q = TransitousClient.planQuery(from: LatLon(lat: 48.21, lon: 16.37), to: LatLon(lat: 48.22, lon: 16.52),
                                           time: nil, arriveBy: false)
        XCTAssertEqual(q.first { $0.name == "minTransferTime" }?.value, "2")
    }

    func testPaddedChangeWalkGetsItsRealLength() throws {
        // U1 arrives 07:46, the router keeps 2 min for 56 m, the 26A leaves 07:48.
        let it = route([try leg("WALK", start: 0, end: 5, distance: 332),
                        try leg("SUBWAY", start: 5, end: 16),
                        try leg("WALK", start: 16, end: 18, distance: 56),
                        try leg("BUS", start: 18, end: 40),
                        try leg("WALK", start: 40, end: 42, distance: 60)])
        let n = TransferTime.natural(it)
        XCTAssertEqual(n.legs[2].duration, 60)
        XCTAssertEqual(n.legs[2].endTime, it.legs[2].startTime.addingTimeInterval(60))
        XCTAssertEqual(n.legs[0].duration, 300, "the walk to the first stop stays")
        XCTAssertEqual(n.legs[4].duration, 120, "the walk to the destination stays")
        XCTAssertEqual(n.legs[3].startTime, it.legs[3].startTime, "the bus does not move")
    }

    func testLongerOrUnknownWalksStay() throws {
        let long = route([try leg("SUBWAY", start: 0, end: 10), try leg("WALK", start: 10, end: 12, distance: 150),
                          try leg("BUS", start: 12, end: 20)])
        XCTAssertEqual(TransferTime.natural(long).legs[1].duration, 120, "150 m at 1.2 m/s is already 2+ min")
        let unknown = route([try leg("SUBWAY", start: 0, end: 10), try leg("WALK", start: 10, end: 12),
                             try leg("BUS", start: 12, end: 20)])
        XCTAssertEqual(TransferTime.natural(unknown).legs[1].duration, 120)
        let slow = route([try leg("SUBWAY", start: 0, end: 10), try leg("WALK", start: 10, end: 12, distance: 56),
                          try leg("BUS", start: 12, end: 20)])
        XCTAssertEqual(TransferTime.natural(slow, speed: 0.8).legs[1].duration, 120, "56 m at 0.8 m/s takes over a minute")
    }

    func testHalfAMinuteLateUBahnNoLongerBreaksTheChange() throws {
        // The U-Bahn arrives 30 s late (16:30), the bus leaves at 18:00 as planned.
        let it = route([try leg("SUBWAY", start: 0, end: 16, seconds: 16 * 60 + 30, realTime: true),
                        try leg("WALK", start: 16, end: 18, distance: 56),
                        try leg("BUS", start: 18, end: 40)])
        XCTAssertEqual(TransferRisk.warnings(for: it).first?.level, .missed, "the router's 2 min walk would break it")
        let real = TransferTime.natural(it)
        XCTAssertEqual(real.legs[1].duration, 60)
        XCTAssertFalse(TransferRisk.warnings(for: real).contains { $0.level == .missed })
    }
}

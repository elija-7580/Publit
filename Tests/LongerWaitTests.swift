// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// A tram every 10 min to a train every 20 min: the router lists every other tram, the others only
/// wait longer for the same train. They come back, marked (beta feedback 2 Dec 2026).
final class LongerWaitTests: XCTestCase {
    private let t0 = 1_791_360_000.0   // Wednesday 7 Oct 2026, 10:00 in Vienna

    private func time(_ minutes: Int) -> Date { Date(timeIntervalSince1970: t0 + Double(minutes) * 60) }

    /// Stops lie on a line, 0.01° of latitude (about 1.1 km) apart, by the number in their name.
    private func leg(_ mode: String, _ from: Int, _ to: Int, start: Int, end: Int) throws -> Leg {
        func iso(_ m: Int) -> String { DateParsing.format(time(m)) }
        func place(_ n: Int) -> String { "{\"name\":\"S\(n)\",\"stopId\":\"s\(n)\",\"lat\":\(48 + Double(n) * 0.01),\"lon\":16}" }
        let ride = mode == "WALK" ? "" : ",\"tripId\":\"\(mode)-\(from)-\(start)\""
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

    /// Walk to S1, tram leaving at `tram` to S2 (10 min), train from S2 at `train` to S3.
    private func trip(_ id: String, tram: Int, train: Int) throws -> Itinerary {
        route(id, [try leg("WALK", 0, 1, start: tram - 3, end: tram), try leg("TRAM", 1, 2, start: tram, end: tram + 10),
                   try leg("REGIONAL_RAIL", 2, 3, start: train, end: train + 20)])
    }

    /// The way to S2 by the tram leaving at `tram`.
    private func way(_ id: String, tram: Int) throws -> Itinerary {
        route(id, [try leg("WALK", 0, 1, start: tram - 3, end: tram), try leg("TRAM", 1, 2, start: tram, end: tram + 10)])
    }

    func testAnEarlierTramForTheSameTrainComesBackWithItsWait() throws {
        // Listed: tram 8 → train 25, tram 28 → train 45. Tram 18 only waits longer for the train at 45.
        let first = try trip("A", tram: 8, train: 25), second = try trip("B", tram: 28, train: 45)
        let listed = [first, second]
        let anchor = try XCTUnwrap(LongerWait.anchors(listed, earliest: time(0)).first { $0.route.id == "B" })
        XCTAssertEqual(anchor.outgoingIndex, 2)
        XCTAssertEqual(anchor.readyAt, time(38))
        let ways = [try way("W8", tram: 8), try way("W18", tram: 18), try way("W28", tram: 28)]
        let found = LongerWait.routes(from: ways, anchor: anchor, listed: listed, earliest: time(0))
        // Tram 28 is the route itself; tram 8 already makes the train at 25.
        XCTAssertEqual(found.map(\.startTime), [time(15)])
        let mark = try XCTUnwrap(LongerWait.mark(found[0], outgoing: anchor.outgoing))
        XCTAssertEqual(mark.minutes, 17)
        XCTAssertEqual(mark.stopName, "S2")
    }

    func testOnlyTheLatestTwoNotBeforeTheSearchedTimeAndNotTooLongAWait() throws {
        // Tram 58 → train 75. Tram 40 would wait 25 min; of 45, 50 and 53 the latest two stay.
        let b = try trip("B", tram: 58, train: 75)
        let anchor = try XCTUnwrap(LongerWait.anchors([b], earliest: time(0)).first)
        let ways = try [40, 45, 50, 53].map { try way("W\($0)", tram: $0) }
        XCTAssertEqual(LongerWait.routes(from: ways, anchor: anchor, listed: [b], earliest: time(0)).map(\.startTime),
                       [time(47), time(50)])
        // Searched from 48: tram 50 (walk from 47) is too early.
        XCTAssertEqual(LongerWait.routes(from: ways, anchor: anchor, listed: [b], earliest: time(48)).map(\.startTime),
                       [time(50)])
    }

    func testARouteWithoutAChangeHasNothingToAdd() throws {
        let direct = route("D", [try leg("WALK", 0, 1, start: 0, end: 3), try leg("TRAM", 1, 2, start: 3, end: 13)])
        XCTAssertTrue(LongerWait.anchors([direct], earliest: time(-10)).isEmpty)
    }
}

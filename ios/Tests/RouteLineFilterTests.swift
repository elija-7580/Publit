// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// "Only routes with this line" (wish #48, #323): which rides count as the line the rider typed.
final class RouteLineFilterTests: XCTestCase {
    private func plan(_ name: String) throws -> PlanResponse {
        try TransitousClient.makeDecoder().decode(PlanResponse.self, from: Fixtures.data(name))
    }

    private func match(_ line: String, short: String? = nil, display: String? = nil, tripShort: String? = nil,
                       mode: String = "BUS", routeId: String? = nil) -> Bool {
        RouteLineFilter.matches(names: RouteLineFilter.names(short: short, display: display, tripShort: tripShort,
                                                             mode: mode, routeId: routeId), line: line)
    }

    func testNormalisedIgnoresCaseSpacesAndDashes() {
        XCTAssertEqual(RouteLineFilter.normalized("u3"), "U3")
        XCTAssertEqual(RouteLineFilter.normalized(" U 3 "), "U3")
        XCTAssertEqual(RouteLineFilter.normalized("U-3"), "U3")
        XCTAssertEqual(RouteLineFilter.normalized("S45"), "S45")
        XCTAssertNil(RouteLineFilter.normalized("  "))
        XCTAssertNil(RouteLineFilter.normalized("-"))
        XCTAssertNil(RouteLineFilter.normalized(nil))
    }

    func testGenericWordBeforeANumberIsDropped() {
        XCTAssertEqual(RouteLineFilter.normalized("Bus 4"), "4")
        XCTAssertEqual(RouteLineFilter.normalized("Tram 2"), "2")
        XCTAssertEqual(RouteLineFilter.normalized("STR 11"), "11")
        XCTAssertEqual(RouteLineFilter.normalized("Linie 13A"), "13A")
        // Not before a letter: a name stays a name.
        XCTAssertEqual(RouteLineFilter.normalized("Strand"), "STRAND")
        XCTAssertEqual(RouteLineFilter.normalized("BUSX"), "BUSX")
    }

    func testSameLineMatchesWhateverTheFeedCallsIt() {
        XCTAssertTrue(match("4", short: "4"))
        XCTAssertTrue(match("4", display: "Bus 4"))
        XCTAssertTrue(match("bus 4", short: "4"))
        XCTAssertTrue(match("u3", short: "U3", mode: "SUBWAY"))
        XCTAssertTrue(match("S45", short: "S 45", mode: "SUBURBAN"))
        XCTAssertTrue(match("ICE 1006", short: "29", display: "ICE 1006", mode: "HIGHSPEED_RAIL"))
        // Paris writes "3B" for the line known as "3bis".
        XCTAssertTrue(match("3bis", short: "3B", mode: "SUBWAY"))
        // Austrian trains carry the train number; the line is in the route ID.
        XCTAssertTrue(match("REX 3", short: "REX 2248", mode: "REGIONAL_RAIL",
                            routeId: "at-Railway-Current-Reference-Data-2026_2-RX3-W-j26-1"))
    }

    func testOtherLinesDoNotMatch() {
        XCTAssertFalse(match("4", short: "14"))
        XCTAssertFalse(match("4", short: "N4"))
        XCTAssertFalse(match("3", short: "U3", mode: "SUBWAY"))
        XCTAssertFalse(match("S4", short: "S45", mode: "SUBURBAN"))
        XCTAssertFalse(match("U3"))
    }

    func testRoutesAreFilteredByAnyRideOnTheWay() throws {
        let res = try plan("plan")
        // Vienna: one route ends on the U1, the other on the U4.
        let u4 = RouteLineFilter.filter(res.itineraries, line: "u4")
        XCTAssertEqual(u4.count, 1)
        XCTAssertTrue(u4[0].legs.contains { $0.routeShortName == "U4" })
        XCTAssertEqual(RouteLineFilter.filter(res.itineraries, line: "U1").count, 1)
        XCTAssertTrue(RouteLineFilter.filter(res.itineraries, line: "U6").isEmpty)
        // No line, or an empty one: every route.
        XCTAssertEqual(RouteLineFilter.filter(res.itineraries, line: nil).count, res.itineraries.count)
        XCTAssertEqual(RouteLineFilter.filter(res.itineraries, line: " ").count, res.itineraries.count)
    }

    func testWalksNeverRideALine() throws {
        let walks = try plan("plan").itineraries.flatMap(\.legs).filter { !$0.isTransit }
        XCTAssertFalse(walks.isEmpty)
        for leg in walks { XCTAssertFalse(RouteLineFilter.matches(leg, line: "U4")) }
    }

    func testPagingIsBounded() {
        XCTAssertTrue(RouteLineFilter.needsMore(found: 0, pagesAsked: 0, hasCursor: true))
        XCTAssertTrue(RouteLineFilter.needsMore(found: 2, pagesAsked: 2, hasCursor: true))
        XCTAssertFalse(RouteLineFilter.needsMore(found: 0, pagesAsked: RouteLineFilter.extraPages, hasCursor: true))
        XCTAssertFalse(RouteLineFilter.needsMore(found: RouteLineFilter.wanted, pagesAsked: 0, hasCursor: true))
        XCTAssertFalse(RouteLineFilter.needsMore(found: 0, pagesAsked: 0, hasCursor: false))
    }

    func testCleanedTextAndQueryKey() {
        XCTAssertEqual(RouteLineFilter.cleaned("  U3 "), "U3")
        XCTAssertNil(RouteLineFilter.cleaned("   "))
        XCTAssertEqual(RouteLineFilter.cleaned(String(repeating: "9", count: 40))?.count, RouteLineFilter.maxLength)
        XCTAssertEqual(RouteLineFilter.key("u 3"), "|lineU3")
        XCTAssertEqual(RouteLineFilter.key(nil), "")
    }
}

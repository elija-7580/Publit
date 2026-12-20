// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// Ink & Dot 2.0: the colour of a change or a departure comes only from numbers the app already has.
final class TripPhaseTests: XCTestCase {
    private func itinerary() throws -> Itinerary {
        let response = try TransitousClient.makeDecoder().decode(PlanResponse.self, from: Fixtures.data("plan_walk_steps"))
        return try XCTUnwrap(response.itineraries.first)
    }

    /// The fixture's change at Odeonsplatz has one minute to spare: tight, so orange whatever the chance says.
    func testTightChangeIsAtRisk() throws {
        let info = try XCTUnwrap(TransferInfo(before: 3, in: try itinerary()))
        XCTAssertTrue(info.isTight)
        XCTAssertEqual(PhaseTone.change(info, chance: nil), .atRisk)
        XCTAssertEqual(PhaseTone.change(info, chance: .safe), .atRisk)
        XCTAssertTrue(PhaseTone.atRisk.warns)
    }

    /// Missed or cancelled is red; a risky chance is only orange (red is for what no longer works).
    func testMissedIsBrokenAndRiskyIsOrange() throws {
        var it = try itinerary()
        it.legs[1].endTime = it.legs[1].endTime.addingTimeInterval(120)
        XCTAssertEqual(PhaseTone.change(try XCTUnwrap(TransferInfo(before: 3, in: it)), chance: nil), .broken)

        it = try itinerary()
        it.legs[3].startTime = it.legs[3].startTime.addingTimeInterval(600)
        let roomy = try XCTUnwrap(TransferInfo(before: 3, in: it))
        XCTAssertFalse(roomy.isTight)
        XCTAssertEqual(PhaseTone.change(roomy, chance: .risky), .atRisk)
        XCTAssertEqual(PhaseTone.change(roomy, chance: .likely), .atRisk)
        XCTAssertEqual(PhaseTone.change(roomy, chance: nil), .neutral, "no chance known: ink, not green")
    }

    /// Green only when the change is safe and both ends are live times.
    func testSafeChangeIsGreenOnlyOnLiveTimes() throws {
        var it = try itinerary()
        it.legs[3].startTime = it.legs[3].startTime.addingTimeInterval(600)
        it.legs[1].realTime = false
        it.legs[3].realTime = false
        XCTAssertEqual(PhaseTone.change(try XCTUnwrap(TransferInfo(before: 3, in: it)), chance: .safe), .neutral)
        it.legs[1].realTime = true
        it.legs[3].realTime = true
        it.legs[1].to.arrivalTimestampReason = "PREDICTED"
        it.legs[3].from.departureTimestampReason = "PREDICTED"
        XCTAssertEqual(PhaseTone.change(try XCTUnwrap(TransferInfo(before: 3, in: it)), chance: .safe), .onTime)
    }

    /// A departure: timetable neutral, live on time green, live late orange, cancelled red.
    func testDepartureTone() throws {
        var leg = try itinerary().legs[3]
        leg.realTime = false
        XCTAssertEqual(PhaseTone.departure(leg), .neutral)
        leg.realTime = true
        leg.startTime = leg.scheduledStartTime
        XCTAssertEqual(PhaseTone.departure(leg), .onTime)
        leg.startTime = leg.scheduledStartTime.addingTimeInterval(180)
        XCTAssertEqual(PhaseTone.departure(leg), .atRisk)
        leg.cancelled = true
        XCTAssertEqual(PhaseTone.departure(leg), .broken)
        XCTAssertFalse(PhaseTone.onTime.warns)
    }
}

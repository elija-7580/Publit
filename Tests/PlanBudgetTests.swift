// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// Transitous' allowance for route searches (20 a minute, 10 at once, 3 at the same time) kept in the app.
final class PlanBudgetTests: XCTestCase {
    func testOnlyRouteSearchesAndMapVehiclesCount() {
        XCTAssertTrue(PlanBudget.isLimited(URL(string: "https://api.transitous.org/api/v6/plan?x=1")))
        XCTAssertTrue(PlanBudget.isLimited(URL(string: "https://api.transitous.org/api/v6/map/trips?x=1")))
        XCTAssertFalse(PlanBudget.isLimited(URL(string: "https://api.transitous.org/api/v6/stoptimes?x=1")))
        XCTAssertFalse(PlanBudget.isLimited(URL(string: "https://api.transitous.org/api/v6/refresh-itinerary?x=1")))
    }

    func testAFourthSearchAtTheSameTimeWaits() async throws {
        let budget = PlanBudget()
        for _ in 0..<3 { try await budget.enter(extra: false) }
        let fourth = Task { try await budget.enter(extra: false) }
        try await Task.sleep(nanoseconds: 400_000_000)
        let waiting = await budget.inFlight
        XCTAssertEqual(waiting, 3, "the fourth must wait for a free connection")
        await budget.leave(status: 200)
        try await fourth.value
        let now = await budget.inFlight
        XCTAssertEqual(now, 3)
    }

    func testExtrasLeaveTheRestForThePerson() async throws {
        let budget = PlanBudget()
        // The person's searches use up the allowance down to the reserve.
        for _ in 0..<7 { try await budget.enter(extra: false); await budget.leave(status: 200) }
        let left = await budget.available()
        XCTAssertLessThan(left, PlanBudget.reserve + 1)
        let extra = Task { try await PlanBudget.$extra.withValue(true) { try await budget.enter(extra: PlanBudget.extra) } }
        try await Task.sleep(nanoseconds: 400_000_000)
        let running = await budget.inFlight
        XCTAssertEqual(running, 0, "an extra must not start while only the reserve is left")
        extra.cancel()
        // The person's own search still starts at once.
        try await budget.enter(extra: false)
        let mine = await budget.inFlight
        XCTAssertEqual(mine, 1)
    }

    func testRefusedByServerEmptiesTheCount() async throws {
        let budget = PlanBudget()
        try await budget.enter(extra: false)
        await budget.leave(status: 429)
        let left = await budget.available()
        XCTAssertLessThanOrEqual(left, 0.1)
    }

    func testTooManyVehiclesIsRecognised() {
        XCTAssertTrue(TransitousClient.isTooManyTrips(APIError(message: "too many trips")))
        XCTAssertFalse(TransitousClient.isTooManyTrips(APIError(message: "Server error (HTTP 500).")))
    }
}

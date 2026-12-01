// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// The bigger Plan (Dec 2026): one-tap filters, bike on board, return trip.
final class PlanUpgradeTests: XCTestCase {
    private func ride(start: Date, end: Date) throws -> Itinerary {
        let json = """
        {"mode":"BUS","from":{"name":"A","lat":48,"lon":16},"to":{"name":"B","lat":48.1,"lon":16.1},
         "duration":\(Int(end.timeIntervalSince(start))),"startTime":"\(DateParsing.format(start))","endTime":"\(DateParsing.format(end))",
         "scheduledStartTime":"\(DateParsing.format(start))","scheduledEndTime":"\(DateParsing.format(end))",
         "realTime":false,"cancelled":false,"tripId":"t","legGeometry":{"points":"","precision":6,"length":0}}
        """
        let leg = try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
        return Itinerary(id: "r", duration: leg.duration, startTime: start, endTime: end, transfers: 0, legs: [leg])
    }

    // MARK: One-tap filters

    func testEveryQuickFilterTogglesItsOptionAndBack() {
        let plain = RouteOptions()
        for f in PlanQuickFilter.allCases {
            XCTAssertFalse(f.isOn(plain), f.rawValue)
            let on = f.toggled(plain)
            XCTAssertTrue(f.isOn(on), f.rawValue)
            XCTAssertEqual(on.activeCount, 1, f.rawValue)
            XCTAssertNotEqual(on.key, plain.key, f.rawValue)
            // Off again is the default, so the filter key reads "no filters".
            XCTAssertTrue(f.toggled(on).isDefault, f.rawValue)
        }
    }

    func testOffGoesBackToTheDefaultNotACustomValue() {
        var o = RouteOptions()
        o.maxTransfers = 1
        XCTAssertFalse(PlanQuickFilter.direct.isOn(o))
        o = PlanQuickFilter.direct.toggled(o)
        XCTAssertEqual(o.maxTransfers, 0)
        XCTAssertNil(PlanQuickFilter.direct.toggled(o).maxTransfers)
        o.maxWalkMinutes = 5
        XCTAssertTrue(PlanQuickFilter.lessWalking.isOn(o))
        XCTAssertEqual(PlanQuickFilter.lessWalking.toggled(o).maxWalkMinutes, RouteOptions.defaultWalkMinutes)
    }

    func testSwitchedOnFiltersComeFirst() {
        var o = RouteOptions()
        o.bikeAlong = true
        XCTAssertEqual(PlanQuickFilter.ordered(for: o).first, .bikeAlong)
        XCTAssertEqual(PlanQuickFilter.ordered(for: o).count, PlanQuickFilter.allCases.count)
        XCTAssertEqual(PlanQuickFilter.ordered(for: RouteOptions()), PlanQuickFilter.allCases)
    }

    // MARK: Bike on board

    func testBikeOnBoardAsksForBikeCarriage() throws {
        var o = RouteOptions()
        let a = LatLon(lat: 48.2, lon: 16.37), b = LatLon(lat: 48.3, lon: 16.4)
        XCTAssertFalse(TransitousClient.planQuery(from: a, to: b, time: nil, arriveBy: false, options: o)
            .contains { $0.name == "requireBikeTransport" })
        o.bikeAlong = true
        XCTAssertTrue(TransitousClient.planQuery(from: a, to: b, time: nil, arriveBy: false, options: o)
            .contains { $0.name == "requireBikeTransport" && $0.value == "true" })
        XCTAssertTrue(o.summary!.contains("Bike on board"))
        let back = try JSONDecoder().decode(RouteOptions.self, from: JSONEncoder().encode(o))
        XCTAssertTrue(back.bikeAlong)
        let old = try JSONDecoder().decode(RouteOptions.self, from: Data(#"{"wheelchair":true}"#.utf8))
        XCTAssertFalse(old.bikeAlong)
    }

    // MARK: Return trip

    @MainActor
    func testReturnTripSwapsAndLeavesFromTheArrival() async throws {
        let plan = PlanModel()
        let home = SavedPlace(id: "h", name: "Home", subtitle: nil, lat: 48.2, lon: 16.37, stopId: nil)
        let office = SavedPlace(id: "o", name: "Office", subtitle: nil, lat: 48.3, lon: 16.4, stopId: nil)
        plan.from = .place(home)
        plan.to = .place(office)
        plan.timeMode = .arriveBy
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let outbound = try ride(start: start, end: start.addingTimeInterval(1800))
        plan.planReturn(after: outbound)
        XCTAssertEqual(plan.from, .place(office))
        XCTAssertEqual(plan.to, .place(home))
        XCTAssertEqual(plan.timeMode, .departAt)
        XCTAssertEqual(plan.date, outbound.endTime)
        XCTAssertTrue(plan.searchStarted)
    }

    @MainActor
    func testReturnTripNeedsADestination() async throws {
        let plan = PlanModel()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        plan.planReturn(after: try ride(start: start, end: start.addingTimeInterval(600)))
        XCTAssertNil(plan.to)
        XCTAssertFalse(plan.searchStarted)
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// The bigger Plan (Dec 2026): one-tap filters, bike on board, return trip.
final class PlanUpgradeTests: XCTestCase {
    private func ride(start: Date, end: Date, trip: String = "t") throws -> Itinerary {
        let json = """
        {"mode":"BUS","from":{"name":"A","lat":48,"lon":16},"to":{"name":"B","lat":48.1,"lon":16.1},
         "duration":\(Int(end.timeIntervalSince(start))),"startTime":"\(DateParsing.format(start))","endTime":"\(DateParsing.format(end))",
         "scheduledStartTime":"\(DateParsing.format(start))","scheduledEndTime":"\(DateParsing.format(end))",
         "realTime":false,"cancelled":false,"tripId":"\(trip)","legGeometry":{"points":"","precision":6,"length":0}}
        """
        let leg = try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
        return Itinerary(id: "r-\(trip)", duration: leg.duration, startTime: start, endTime: end, transfers: 0, legs: [leg])
    }

    // MARK: One-tap filters

    func testBikeOnBoardRoutesBothEndsOnlyWithOwnBike() {
        var parked = RouteOptions()
        parked.firstMile = .bike
        let carried = PlanQuickFilter.bikeAlong.toggled(parked)
        for arriveBy in [false, true] {
            let query = TransitousClient.planQuery(from: LatLon(lat: 48.2, lon: 16.37),
                                                   to: LatLon(lat: 48.3, lon: 14.28),
                                                   time: nil, arriveBy: arriveBy, options: carried)
            func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
            XCTAssertEqual(value("preTransitModes"), "WALK,BIKE")
            XCTAssertEqual(value("postTransitModes"), "WALK,BIKE")
            XCTAssertEqual(value("requireBikeTransport"), "true")
        }
        XCTAssertEqual(PlanQuickFilter.bikeAlong.toggled(carried).postTransitModes, ["WALK"])
        XCTAssertEqual(PlanQuickFilter.bikeAlong.toggled(RouteOptions()).postTransitModes, ["WALK"])
        parked.sharing = true
        XCTAssertEqual(parked.postTransitModes, ["WALK", "RENTAL"])
        let ownBike = PlanQuickFilter.bikeAlong.toggled(parked)
        XCTAssertFalse(ownBike.usesSharing)
        XCTAssertEqual(ownBike.activeCount, carried.activeCount)
        XCTAssertFalse(ownBike.isSlowSearch)
        XCTAssertTrue(PlanQuickFilter.bikeAlong.toggled(ownBike).usesSharing)
        XCTAssertEqual(ownBike.preTransitModes, ["WALK", "BIKE"])
        XCTAssertEqual(ownBike.postTransitModes, ["WALK", "BIKE"])
    }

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

    // MARK: Whole day

    func testDayWindowStartsNowTodayAndAtMidnightLater() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Vienna")!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 9, minute: 30))!
        let today = DayOverview.window(day: now, now: now, calendar: cal)
        XCTAssertEqual(today.start, now)
        XCTAssertEqual(today.end, cal.date(from: DateComponents(year: 2026, month: 12, day: 3))!)
        let tomorrow = DayOverview.window(day: now.addingTimeInterval(86_400), now: now, calendar: cal)
        XCTAssertEqual(tomorrow.start, cal.date(from: DateComponents(year: 2026, month: 12, day: 3))!)
    }

    func testDayCollectsPagesUntilTheEndOfTheDayOnceEach() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let end = start.addingTimeInterval(4 * 3600)
        func page(_ hours: [Double], next: String?) throws -> PlanResponse {
            let its = try hours.map { h in try ride(start: start.addingTimeInterval(h * 3600), end: start.addingTimeInterval(h * 3600 + 1800), trip: "t\(h)") }
            return PlanResponse(direct: [], itineraries: its, previousPageCursor: nil, nextPageCursor: next)
        }
        var calls: [String?] = []
        let list = try await DayOverview.collect(start: start, end: end) { cursor in
            calls.append(cursor)
            switch cursor {
            case nil: return try page([0, 1], next: "p2")
            case "p2": return try page([1, 2.5], next: "p3")
            default: return try page([3.5, 5], next: "p4")
            }
        }
        XCTAssertEqual(calls, [nil, "p2", "p3"])
        // 1 h is listed once, 5 h is after the day.
        XCTAssertEqual(list.map { $0.startTime.timeIntervalSince(start) / 3600 }, [0, 1, 2.5, 3.5])
        XCTAssertEqual(DayOverview.perHour(list).reduce(0, +), 4)
        XCTAssertEqual(DayOverview.byHour(list).map(\.routes.count).reduce(0, +), 4)
    }

    func testDayStopsAfterTheLastPage() async throws {
        var calls = 0
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let list = try await DayOverview.collect(start: start, end: start.addingTimeInterval(86_400)) { _ in
            calls += 1
            return PlanResponse(direct: [], itineraries: [try self.ride(start: start, end: start.addingTimeInterval(600))],
                                previousPageCursor: nil, nextPageCursor: nil)
        }
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(list.count, 1)
    }
}

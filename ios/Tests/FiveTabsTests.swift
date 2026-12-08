// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import XCTest
@testable import Publit

/// The five tabs (Home, Trips, Map, Tickets, Profile): Plan opens over them, and the rules behind Home and Trips.
final class FiveTabsTests: XCTestCase {
    @MainActor func testAPlannedRouteOpensPlanOverTheTabs() {
        let app = AppState()
        app.route(to: SavedPlace(id: "dest", name: "Ziel", subtitle: nil, lat: 48.1, lon: 11.5, stopId: nil))
        XCTAssertTrue(app.showPlan)
        XCTAssertEqual(app.tab, .home, "Plan is not a tab: the tab stays where it was")
    }

    @MainActor func testTheTripLinkOpensPlan() {
        let app = AppState()
        app.open(DeepLink.trip("saved").url)
        XCTAssertTrue(app.showPlan)
        XCTAssertEqual(app.deepLink, .trip("saved"))
    }

    @MainActor func testWhereToNowLandsOnHome() {
        let app = AppState()
        app.tab = .map
        app.goNow(to: SavedPlace(id: "dest", name: "Ziel", subtitle: nil, lat: 48.1, lon: 11.5, stopId: nil))
        XCTAssertEqual(app.tab, .home)
        XCTAssertTrue(app.showGoNow)
    }

    func testHomeIsAlertsSavedStopsAndNearbyOnly() {
        XCTAssertEqual(HomeRules.visible(HomeInput()), [.nearby], "nearby always shows: it holds the location prompt")
        XCTAssertTrue(HomeRules.isEmpty(HomeInput()))
        let full = HomeInput(savedStopCount: 2, nearbyCount: 3, stopAlertCount: 1)
        XCTAssertEqual(HomeRules.visible(full), [.stopAlerts, .savedStops, .nearby])
        XCTAssertFalse(HomeRules.isEmpty(full))
        XCTAssertEqual(HomeRules.visible(HomeInput(savedStopCount: 1)), [.savedStops, .nearby])
    }

    func testNextTripPrefersTheFollowedOne() {
        let upcoming = ["a", "b", "c"]
        XCTAssertEqual(TripsRules.nextTrip(upcoming, followedId: "b") { $0 }, "b")
        XCTAssertEqual(TripsRules.nextTrip(upcoming, followedId: "z") { $0 }, "a")
        XCTAssertNil(TripsRules.nextTrip([String](), followedId: nil) { $0 })
    }

    func testTheNextTripLeadsTheUpcomingList() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let soon = TripsRow(id: "soon", title: "Soon", start: now.addingTimeInterval(60), end: now.addingTimeInterval(600), source: .account)
        let later = TripsRow(id: "later", title: "Later", start: now.addingTimeInterval(3600), end: now.addingTimeInterval(4000), source: .device)
        let latest = TripsRow(id: "latest", title: "Latest", start: now.addingTimeInterval(7200), end: now.addingTimeInterval(8000), source: .device)
        let rows = TripsRules.upcoming([latest, later, soon], now: now)
        XCTAssertEqual(TripsRules.nextFirst(rows, followedId: nil).map(\.id), ["soon", "later", "latest"], "soonest first without a followed trip")
        XCTAssertEqual(TripsRules.nextFirst(rows, followedId: "later").map(\.id), ["later", "soon", "latest"], "the followed trip leads")
        XCTAssertEqual(TripsRules.nextFirst([], followedId: nil).map(\.id), [])
    }

    func testATicketIsOfferedOnlyWhenExactlyOneIsValid() {
        XCTAssertEqual(TripsRules.singleTicket([1]), 1)
        XCTAssertNil(TripsRules.singleTicket([1, 2]))
        XCTAssertNil(TripsRules.singleTicket([Int]()))
    }

    func testNearbyStopsLeaveOutSavedOnesAndStopAtThree() {
        let stops = ["s1", "s2", "s3", "s4", "s5"]
        XCTAssertEqual(HomeRules.nearby(stops, savedIds: ["s2"]) { $0 }, ["s1", "s3", "s4"])
    }

    func testTripsSplitIntoUpcomingAndPast() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let later = TripsRow(id: "later", title: "Later", start: now.addingTimeInterval(3600), end: now.addingTimeInterval(4000), source: .device)
        let soon = TripsRow(id: "soon", title: "Soon", start: now.addingTimeInterval(60), end: now.addingTimeInterval(600), source: .account)
        let over = TripsRow(id: "over", title: "Over", start: now.addingTimeInterval(-7200), end: now.addingTimeInterval(-3600), source: .device)
        XCTAssertEqual(TripsRules.upcoming([later, over, soon], now: now).map(\.id), ["soon", "later"])
        XCTAssertEqual(TripsRules.past([later, over, soon], now: now).map(\.id), ["over"])
    }

    func testSearchIgnoresCaseAndAccentsAndNeedsEveryWord() {
        XCTAssertTrue(TripsRules.matches("munchen", in: ["München Hbf"]))
        XCTAssertTrue(TripsRules.matches("  ", in: ["Wien"]))
        XCTAssertFalse(TripsRules.matches("hbf muenchen", in: ["München Hbf"]), "ü is not ue: the search folds accents only")
        XCTAssertFalse(TripsRules.matches("hbf wien", in: ["München Hbf"]), "every word must match")
        XCTAssertFalse(TripsRules.matches("zürich", in: ["Wien"]))
    }

    func testEachListStateHasItsOwn() {
        XCTAssertEqual(TripsRules.state(total: 0, matching: 0, loading: true, failed: false), .loading)
        XCTAssertEqual(TripsRules.state(total: 0, matching: 0, loading: false, failed: true), .failed)
        XCTAssertEqual(TripsRules.state(total: 0, matching: 0, loading: false, failed: false), .empty)
        XCTAssertEqual(TripsRules.state(total: 2, matching: 0, loading: false, failed: false), .noMatch)
        XCTAssertEqual(TripsRules.state(total: 2, matching: 1, loading: false, failed: false), .content)
    }

    func testAccountDatesParseWithAndWithoutFractions() {
        XCTAssertNotNil(TripsRules.date("2026-12-08T10:00:00Z"))
        XCTAssertNotNil(TripsRules.date("2026-12-08T10:00:00.500Z"))
        XCTAssertNil(TripsRules.date("soon"))
        XCTAssertNil(TripsRules.date(nil))
    }
}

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

    func testHomeShowsOnlyWhatIsThere() {
        XCTAssertEqual(HomeRules.visible(HomeInput()), [.whereTo])
        XCTAssertTrue(HomeRules.isEmpty(HomeInput()))
        let full = HomeInput(hasNextTrip: true, validTicketCount: 1, savedStopCount: 2, usualRouteCount: 1,
                             nearbyCount: 3, savedLineOrConnectionCount: 1)
        XCTAssertEqual(HomeRules.visible(full), [.nextTrip, .validTickets, .savedStops, .usualRoutes, .nearby, .whereTo, .saved])
        XCTAssertFalse(HomeRules.isEmpty(full))
    }

    func testNextTripPrefersTheFollowedOne() {
        let upcoming = ["a", "b", "c"]
        XCTAssertEqual(HomeRules.nextTrip(upcoming, followedId: "b") { $0 }, "b")
        XCTAssertEqual(HomeRules.nextTrip(upcoming, followedId: "z") { $0 }, "a")
        XCTAssertNil(HomeRules.nextTrip([String](), followedId: nil) { $0 })
    }

    func testATicketIsOfferedOnlyWhenExactlyOneIsValid() {
        XCTAssertEqual(HomeRules.singleTicket([1]), 1)
        XCTAssertNil(HomeRules.singleTicket([1, 2]))
        XCTAssertNil(HomeRules.singleTicket([Int]()))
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

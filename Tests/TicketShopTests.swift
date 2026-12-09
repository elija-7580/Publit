// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

final class PartnerLinkTests: XCTestCase {
    private let programs = [
        PartnerProgram(name: "Deutsche Bahn", hosts: ["bahn.de"], template: "https://www.awin1.com/cread.php?awinmid=1&awinaffid=2&ued={url}"),
        PartnerProgram(name: "Off", hosts: ["oebb.at"], template: ""),
    ]

    func testShopLinkGoesThroughItsProgram() throws {
        let wrapped = try XCTUnwrap(PartnerLinks.wrap(URL(string: "https://int.bahn.de/en?x=1&y=2")!, in: programs))
        XCTAssertEqual(wrapped.host, "www.awin1.com")
        let ued = URLComponents(url: wrapped, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "ued" }?.value
        XCTAssertEqual(ued, "https://int.bahn.de/en?x=1&y=2")
    }

    func testOtherShopsAndEmptyProgramsStayUnchanged() {
        XCTAssertNil(PartnerLinks.wrap(URL(string: "https://tickets.oebb.at")!, in: programs))
        XCTAssertNil(PartnerLinks.wrap(URL(string: "https://notbahn.de")!, in: programs))
        XCTAssertNil(PartnerLinks.wrap(URL(string: "myapp://bahn.de")!, in: programs))
    }

    func testNoProgramIsActiveUntilFilledIn() {
        XCTAssertTrue(PartnerLinks.builtIn.allSatisfy { $0.template.isEmpty || $0.template.hasPrefix("https://") })
    }
}

/// The one server Publit calls: the map's address.
final class MapAddressTests: XCTestCase {
    func testMapAddressIsUsedOnlyWithACompleteHttpsAddress() {
        XCTAssertNil(AppConfig.parse(nil))
        XCTAssertNil(AppConfig.parse(""))
        XCTAssertNil(AppConfig.parse("$(MAP_BASE_URL)"), "an unexpanded build setting falls back")
        XCTAssertNil(AppConfig.parse("http://insecure.example.test/"))
        XCTAssertEqual(AppConfig.parse("https://api.example.test")?.absoluteString, "https://api.example.test/")
        XCTAssertEqual(AppConfig.parse("https://api.example.test/v1/")?.absoluteString, "https://api.example.test/v1/")
        // The test bundle sets no map address, so the app uses the production map.
        XCTAssertEqual(AppConfig.mapBaseURL, AppConfig.defaultMapBaseURL)
        XCTAssertEqual(AppConfig.dataSourcesURL.absoluteString, "https://api.transitgraph.unseenhorizonshq.com/map/data-sources.html")
    }
}

final class ShopSearchTests: XCTestCase {
    private func place(_ name: String, _ lat: Double, _ lon: Double) -> Place {
        Place(name: name, stopId: nil, parentId: nil, lat: lat, lon: lon, tz: "Europe/Berlin",
              scheduledArrival: nil, scheduledDeparture: nil, scheduledTrack: nil)
    }

    func testOperatorsWithASearchableShop() {
        XCTAssertEqual(ShopSearch.shop(for: "DB Fernverkehr AG"), .db)
        XCTAssertEqual(ShopSearch.shop(for: "Deutsche Bahn"), .db)
        XCTAssertEqual(ShopSearch.shop(for: "FlixBus"), .flix)
        XCTAssertEqual(ShopSearch.shop(for: "FlixTrain GmbH"), .flix)
        XCTAssertNil(ShopSearch.shop(for: "ÖBB-Personenverkehr AG"))
        XCTAssertNil(ShopSearch.shop(for: "Wiener Linien"))
    }

    func testDBSearchHasStartDestinationAndLocalDepartureTime() throws {
        // 2026-11-25 07:00 UTC = 08:00 in Munich.
        let departure = Date(timeIntervalSince1970: 1_795_590_000)
        let search = try XCTUnwrap(ShopSearch(operatorName: "DB Fernverkehr AG", from: place("München Hbf", 48.14, 11.56),
                                              to: place("Nürnberg Hbf", 49.45, 11.08), departure: departure))
        let url = try XCTUnwrap(search.dbURL).absoluteString
        XCTAssertTrue(url.hasPrefix("https://www.bahn.de/buchung/fahrplan/suche#sts=true&"), url)
        XCTAssertTrue(url.contains("so=M%C3%BCnchen%20Hbf"), url)
        XCTAssertTrue(url.contains("zo=N%C3%BCrnberg%20Hbf"), url)
        XCTAssertTrue(url.contains("soid=A%3D1%40O%3DM%C3%BCnchen%20Hbf%40"), url)
        XCTAssertTrue(url.contains("hd=2026-11-25T08:00:00"), url)
    }

    /// FlixBus's city IDs come only from FlixBus's server, which Publit does not call: its start page opens.
    func testFlixBusOpensItsStartPage() throws {
        let departure = Date(timeIntervalSince1970: 1_795_590_000)
        let search = try XCTUnwrap(ShopSearch(operatorName: "FlixBus", from: place("Wien Erdberg (VIB)", 48.19, 16.41),
                                              to: place("Graz Hbf", 47.07, 15.42), departure: departure))
        XCTAssertNil(search.dbURL)
        XCTAssertEqual(search.startPage.host, "www.flixbus.com")
    }
}

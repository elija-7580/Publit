// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// Which country the card on Plan offers for offline use.
final class OfflineSuggestionTests: XCTestCase {
    private let vienna = LatLon(lat: 48.2082, lon: 16.3738), sydney = LatLon(lat: -33.8688, lon: 151.2093)

    private func area(_ id: String, _ country: String, _ near: [String: Int]) -> OfflineSuggestion {
        OfflineSuggestion(id: id, country: country, name: id, bytes: 1_000_000, near: near)
    }

    private func pick(_ list: [OfflineSuggestion], at here: LatLon?, region: String? = nil, installed: Set<String> = [],
                      closed: Set<String> = []) -> String? {
        OfflineSuggestion.pick(at: here, region: region, installed: installed, closed: closed, from: list)?.id
    }

    /// Trains from abroad stop in Vienna as well: the file with the most departures around you is the right one.
    func testTheFileThatKnowsMostAboutThePlaceWins() {
        let list = [area("hu", "HU", ["192,65": 900]), area("at", "AT", ["192,65": 90_000]), area("de", "DE", ["210,53": 200_000])]
        XCTAssertEqual(pick(list, at: vienna, region: "DE"), "at")
        XCTAssertNil(pick(list, at: sydney, region: "DE"), "somewhere without a timetable the phone's region is no help")
        XCTAssertEqual(pick(list, at: nil, region: "DE"), "de")
        XCTAssertNil(pick(list, at: nil, region: "US"))
        XCTAssertNil(pick(list, at: nil))
    }

    func testAtABorderThePhoneRegionDecides() {
        let bregenz = LatLon(lat: 47.503, lon: 9.74)
        let list = [area("de", "DE", ["190,38": 70_000]), area("at", "AT", ["190,38": 19_000]), area("it", "IT", ["167,49": 9_000])]
        XCTAssertEqual(pick(list, at: bregenz, region: "AT"), "at")
        XCTAssertEqual(pick(list, at: bregenz, region: "IT"), "de", "Italy has nothing there")
    }

    func testNothingIsOfferedTwice() {
        let list = [area("hu", "HU", ["192,65": 900]), area("at", "AT", ["192,65": 90_000])]
        XCTAssertNil(pick(list, at: vienna, installed: ["at"]), "Austria is on the phone: Hungary is no replacement")
        XCTAssertNil(pick(list, at: vienna, closed: ["at"]))
        XCTAssertEqual(pick(list, at: vienna, installed: ["hu"], closed: ["hu"]), "at")
    }

    /// Cells are named by their south-west corner, also south of the equator and west of Greenwich.
    func testCellsBelowZero() {
        let lisbon = area("pt", "PT", ["154,-37": 7])
        XCTAssertEqual(lisbon.departures(near: LatLon(lat: 38.72, lon: -9.14)), 7)
        XCTAssertEqual(lisbon.departures(near: LatLon(lat: 38.72, lon: -8.99)), 0)
        XCTAssertEqual(lisbon.departures(near: LatLon(lat: .nan, lon: 0)), 0)
    }

    /// The list that comes with the app: capitals lead to their own country.
    func testListInTheApp() {
        XCTAssertGreaterThanOrEqual(OfflineSuggestion.all.count, 30)
        XCTAssertEqual(Set(OfflineSuggestion.all.map(\.id)).count, OfflineSuggestion.all.count)
        for (id, lat, lon) in [("at", 48.2082, 16.3738), ("de", 52.52, 13.405), ("fr", 48.8566, 2.3522), ("gb", 51.5074, -0.1278),
                               ("hu", 47.4979, 19.0402), ("sk", 48.1486, 17.1077), ("ch", 46.948, 7.4474), ("lu", 49.6117, 6.1319),
                               ("be", 50.8503, 4.3517), ("cy", 35.17, 33.36), ("pt", 38.7223, -9.1393), ("rs", 44.7866, 20.4489)] {
            XCTAssertEqual(pick(OfflineSuggestion.all, at: LatLon(lat: lat, lon: lon)), id)
        }
    }
}

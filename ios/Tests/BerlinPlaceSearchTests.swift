// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// #112: looking up a street in Berlin offered only wrong places. The map's search now ranks around
/// the point itself (owner, 2026-12-09). The fixtures are real Transitous answers (`/api/v1/geocode`, biased to central Berlin like the app does), recorded on 2026-11-29.
final class BerlinPlaceSearchTests: XCTestCase {
    private let berlin = LatLon(lat: 52.52, lon: 13.40)

    private func geocode(_ name: String) throws -> [GeocodeMatch] {
        try JSONDecoder().decode([GeocodeMatch].self, from: Fixtures.data(name))
    }

    // MARK: The map's order is kept

    /// The map's search ranks around the point it is sent; the app keeps that order (owner, 2026-12-09).
    func testTheMapsOrderIsKept() throws {
        let transit = try geocode("geocode_berlin_torstr")
        let hits = PlaceSearchRanking.list(transit, scope: .all)
        XCTAssertEqual(hits.compactMap(\.match).map(\.id), Array(transit.prefix(PlaceSearchRanking.limit)).map(\.id))
    }

    /// Berlin's stops are named "Friedrichstr."; the stops found under the short spelling come after the
    /// map's own hits, each place once.
    func testShortSpellingAddsTheBerlinStation() throws {
        let full = try geocode("geocode_berlin_friedrichstrasse")
        let short = try geocode("geocode_berlin_friedrichstr_stops")
        let transit = SearchBias.adding(short, to: full)
        XCTAssertEqual(Array(transit.prefix(full.count)).map(\.id), full.map(\.id))
        XCTAssertEqual(Set(transit.map(\.id)).count, transit.count)
        XCTAssertTrue(transit.contains { $0.name == "S+U Friedrichstr. Bhf (Berlin)" })
        let stops = PlaceSearchRanking.list(transit, scope: .stops)
        XCTAssertTrue(stops.allSatisfy(\.isStop))
    }

    // MARK: Spelling and anchor

    func testAbbreviatedSpelling() {
        XCTAssertEqual(SearchBias.abbreviated("Friedrichstraße"), "Friedrichstr.")
        XCTAssertEqual(SearchBias.abbreviated("Oranienstrasse 25"), "Oranienstr. 25")
        XCTAssertEqual(SearchBias.abbreviated("Karl-Marx-Straße"), "Karl-Marx-str.")
        XCTAssertNil(SearchBias.abbreviated("Torstr"))
        XCTAssertNil(SearchBias.abbreviated("Straßenbahnhof"), "only the word ending, not a longer word")
    }

    func testAnchorFallsBackToSavedPlaces() {
        let home = LatLon(lat: 52.5, lon: 13.4)
        XCTAssertEqual(SearchBias.anchor(location: berlin, saved: [home]), berlin)
        XCTAssertEqual(SearchBias.anchor(location: nil, saved: [home]), home)
        XCTAssertEqual(SearchBias.anchor(location: nil, saved: [LatLon(lat: .nan, lon: 0), home]), home)
        XCTAssertNil(SearchBias.anchor(location: nil, saved: []))
    }
}

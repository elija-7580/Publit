// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// #112: looking up a street in Berlin offered only wrong places. The fixtures are real Transitous
/// answers (`/api/v1/geocode`, biased to central Berlin like the app does), recorded on 2026-11-29.
final class BerlinPlaceSearchTests: XCTestCase {
    private let berlin = LatLon(lat: 52.52, lon: 13.40)

    private func geocode(_ name: String) throws -> [GeocodeMatch] {
        try JSONDecoder().decode([GeocodeMatch].self, from: Fixtures.data(name))
    }

    private func street(_ title: String, _ subtitle: String) -> PlaceSuggestion {
        PlaceSuggestion(id: title + "|" + subtitle, title: title, subtitle: subtitle, source: .apple, isAddress: true)
    }

    /// The matches in the order shown, with how far each is from Berlin.
    private func matches(_ hits: [PlaceHit]) -> [GeocodeMatch] { hits.compactMap(\.match) }

    private func assertNearBeforeFar(_ hits: [PlaceHit], file: StaticString = #filePath, line: UInt = #line) {
        let far = matches(hits).map { SearchBias.isFar($0, from: berlin) }
        guard let firstFar = far.firstIndex(of: true) else { return }
        XCTAssertFalse(far[firstFar...].contains(false), "a hit in Berlin after one in another town", file: file, line: line)
    }

    // MARK: A bare word finds the stop round the corner (wish #75, #453)

    /// "Campus" in Saarbrücken listed stops in France and the Netherlands; "Universität Campus,
    /// Saarbrücken" was not among 100 answers. Asked again with the town's name it comes first.
    /// Real answers recorded on 2026-12-16 (geocode biased to Saarbrücken, and what lies there).
    func testBareWordIsAskedAgainWithTheTownAndTheLocalStopComesFirst() throws {
        let here = LatLon(lat: 49.24, lon: 6.99)
        let first = try geocode("geocode_saarbruecken_campus")
        XCTAssertTrue(SearchBias.needsTownSearch("Campus", results: first, near: here))
        XCTAssertFalse(SearchBias.needsTownSearch("Campus", results: first, near: nil))
        XCTAssertFalse(SearchBias.needsTownSearch("Campus, Nancy", results: first, near: here), "the town is named")
        let town = try XCTUnwrap(SearchBias.town(of: try geocode("reverse_geocode_saarbruecken"), notIn: "Campus"))
        XCTAssertEqual(town, "Saarbrücken")
        XCTAssertNil(SearchBias.town(of: try geocode("reverse_geocode_saarbruecken"), notIn: "Campus Saarbrucken"))

        let local = try geocode("geocode_saarbruecken_campus_town")
        let all = SearchBias.addingTownStops(local, to: first, query: "Campus", near: here)
        XCTAssertEqual(all.first?.name, "Universität Campus, Saarbrücken")
        // Only stops that carry the word: "Saarbrücken Hbf" matched the town's name, not what was typed.
        XCTAssertFalse(all.prefix(3).contains { $0.name == "Saarbrücken Hbf" })
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        XCTAssertFalse(SearchBias.needsTownSearch("Campus", results: all, near: here))

        for scope in [PlaceSearchScope.all, .stops] {
            let hits = PlaceSearchRanking.order(transit: all, suggestions: [], query: "Campus", scope: scope, near: here)
            XCTAssertEqual(hits.first?.match?.name, "Universität Campus, Saarbrücken")
        }
    }

    // MARK: Ranking with recorded answers

    func testTorstrListsBerlinBeforeStopsInOtherTowns() throws {
        let transit = try geocode("geocode_berlin_torstr")
        let apple = [street("Torstraße", "Berlin")]
        let hits = PlaceSearchRanking.order(transit: transit, suggestions: apple, query: "Torstr", scope: .all, near: berlin)
        XCTAssertEqual(hits.first?.id, "s|Torstraße|Berlin", "Apple's Berlin street first, not the stop in Ulm")
        assertNearBeforeFar(hits)
        let ulm = try XCTUnwrap(hits.firstIndex { $0.title == "Ulm Torstraße" })
        XCTAssertGreaterThan(ulm, 0)
    }

    func testTorstrWithoutAppleStillStartsInBerlin() throws {
        let transit = try geocode("geocode_berlin_torstr")
        let hits = PlaceSearchRanking.order(transit: transit, suggestions: [], query: "Torstr", scope: .all, near: berlin)
        let first = try XCTUnwrap(hits.first?.match)
        XCTAssertEqual(first.name, "Torstraße")
        XCTAssertFalse(SearchBias.isFar(first, from: berlin))
        assertNearBeforeFar(hits)
    }

    /// Without an anchor nothing is "far": the order stays as before.
    func testWithoutAnAnchorTheOrderIsUnchanged() throws {
        let transit = try geocode("geocode_berlin_torstr")
        let hits = PlaceSearchRanking.order(transit: transit, suggestions: [], query: "Torstr", scope: .all)
        XCTAssertEqual(hits.first?.title, "Ulm Torstraße")
    }

    /// Berlin's stops are named "Friedrichstr."; the full spelling only found the stop in Munich.
    func testFriedrichstrasseFindsTheBerlinStation() throws {
        let full = try geocode("geocode_berlin_friedrichstrasse")
        let short = try geocode("geocode_berlin_friedrichstr_stops")
        XCTAssertFalse(full.contains { $0.isStop && !SearchBias.isFar($0, from: berlin) }, "the full spelling finds no Berlin stop")
        let transit = SearchBias.adding(short, to: full)
        let apple = [street("Friedrichstraße", "Berlin")]
        let hits = PlaceSearchRanking.order(transit: transit, suggestions: apple, query: "Friedrichstraße", scope: .all, near: berlin)
        XCTAssertEqual(hits.first?.title, "S+U Friedrichstr. Bhf (Berlin)")
        XCTAssertTrue(hits.prefix(5).contains { $0.id == "s|Friedrichstraße|Berlin" }, "the street right after the stops")
        assertNearBeforeFar(hits)
        let munich = try XCTUnwrap(hits.firstIndex { $0.match?.isStop == true && $0.title == "Friedrichstraße" })
        let lastBerlin = try XCTUnwrap(hits.lastIndex { $0.match.map { !SearchBias.isFar($0, from: berlin) } ?? true })
        XCTAssertGreaterThan(munich, lastBerlin)
    }

    func testStopsScopeKeepsFarStopsBehindBerlin() throws {
        let transit = try geocode("geocode_berlin_friedrichstr_stops")
        let hits = PlaceSearchRanking.order(transit: transit, suggestions: [], query: "Friedrichstraße", scope: .stops, near: berlin)
        XCTAssertEqual(hits.first?.title, "S+U Friedrichstr. Bhf (Berlin)")
        assertNearBeforeFar(hits)
    }

    func testHouseNumberStaysAndBerlinComesFirst() throws {
        let transit = try geocode("geocode_berlin_oranienstrasse_25")
        let apple = [street("Oranienstraße 25", "10999 Berlin")]
        let hits = PlaceSearchRanking.order(transit: transit, suggestions: apple, query: "Oranienstraße 25", scope: .all, near: berlin)
        XCTAssertEqual(hits.first?.id, "s|Oranienstraße 25|10999 Berlin")
        assertNearBeforeFar(hits)
        // Offline (no Apple): Transitous' own Berlin address with its number, the other towns after it.
        let offline = PlaceSearchRanking.order(transit: transit, suggestions: [], query: "Oranienstraße 25", scope: .addresses, near: berlin)
        let first = try XCTUnwrap(offline.first?.match)
        XCTAssertEqual(first.houseNumber, "25")
        XCTAssertFalse(SearchBias.isFar(first, from: berlin))
        assertNearBeforeFar(offline)
    }

    // MARK: Spelling and anchor

    func testStreetSpellingsMatchEachOther() {
        XCTAssertEqual(SearchBias.words("Friedrichstraße"), ["friedrichstr"])
        XCTAssertEqual(SearchBias.words("Friedrichstrasse"), ["friedrichstr"])
        XCTAssertEqual(SearchBias.words("S+U Friedrichstr. Bhf"), ["friedrichstr", "bhf"])
        XCTAssertEqual(SearchBias.words("Karl-Marx-Straße 100"), ["karl", "marx", "str", "100"])
    }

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

    func testFarMeansAnotherTown() throws {
        let transit = try geocode("geocode_berlin_torstr")
        let ulm = try XCTUnwrap(transit.first { $0.name == "Ulm Torstraße" })
        let mitte = try XCTUnwrap(transit.first { $0.name == "Torstraße" })
        XCTAssertTrue(SearchBias.isFar(ulm, from: berlin))
        XCTAssertFalse(SearchBias.isFar(mitte, from: berlin))
        XCTAssertFalse(SearchBias.isFar(ulm, from: nil))
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
import Foundation
@testable import Publit

/// `POST search/pick`: the body the map receives, its length caps, and the caller made once per run.
final class SearchPickTests: XCTestCase {
    private let decoder = TransitousClient.makeDecoder()

    private func rows(_ json: String) throws -> [GeocodeMatch] {
        let search = try decoder.decode(TransitGraphMapping.SearchWire.self, from: Data(json.utf8))
        return try TransitGraphMapping.geocodes(search, decoder: decoder)
    }

    private let validCaller = "abcdefghijklmnop0123456789-_ABCD"

    func testAStationPickCarriesItsKindLabelAreaAndStopIdsBusiestFirst() throws {
        let station = try rows("""
        { "results": [{ "kind": "station", "title": "Trg bana Jelačića", "area": "Zagreb", "lat": 45.813, "lon": 15.977,
          "station": { "members": [{ "id": 3, "onestopId": "s-busy", "globalId": "gt-st-3" }, { "id": 4, "onestopId": "s-quiet" }] } }] }
        """)[0]
        let pick = try XCTUnwrap(SearchPick.of(station, typed: "  trg bana ", caller: validCaller))
        XCTAssertEqual(pick.text, "trg bana")
        XCTAssertEqual(pick.kind, "station")
        XCTAssertEqual(pick.label, "Trg bana Jelačića")
        XCTAssertEqual(pick.area, "Zagreb")
        XCTAssertEqual(pick.onestopIds, ["s-busy", "s-quiet"])
        XCTAssertEqual(pick.caller, validCaller)

        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(pick)) as? [String: Any]
        XCTAssertEqual(Set(json.map { Array($0.keys) } ?? []),
                       ["text", "kind", "label", "area", "lat", "lon", "onestopIds", "caller"])
        // Nothing else that names the rider is in the body.
        XCTAssertNil(json?["account"])
        XCTAssertNil(json?["earlier"])
    }

    func testAPlaceKeepsItsCategoryAndSendsNoStopIds() throws {
        let poi = try rows("""
        { "results": [{ "kind": "poi", "title": "Muzej", "category": "museum", "lat": 45.8, "lon": 15.9 }] }
        """)[0]
        let pick = try XCTUnwrap(SearchPick.of(poi, typed: "muzej", caller: nil))
        XCTAssertEqual(pick.kind, "poi")
        XCTAssertEqual(pick.category, "museum")
        XCTAssertNil(pick.onestopIds)
        XCTAssertNil(pick.caller)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(pick)) as? [String: Any]
        XCTAssertNil(json?["caller"], "a pick without a caller leaves the field out")
    }

    func testAddressesAndRowsFromElsewhereAreNeverSent() throws {
        let address = try rows("""
        { "results": [{ "kind": "address", "title": "Savska 1", "lat": 45.79, "lon": 15.97 }] }
        """)[0]
        XCTAssertNil(SearchPick.of(address, typed: "savska"))
        // An Apple Maps row or a pin has no search kind.
        let apple = GeocodeMatch(type: "PLACE", name: "Café", id: "a", lat: 45.8, lon: 15.9, street: nil, houseNumber: nil,
                                 country: nil, areas: [], category: nil)
        XCTAssertNil(SearchPick.of(apple, typed: "cafe"))
        // No typed text: nothing to learn.
        let settlement = try rows("""
        { "results": [{ "kind": "settlement", "title": "Velika Gorica", "lat": 45.71, "lon": 16.07 }] }
        """)[0]
        XCTAssertNil(SearchPick.of(settlement, typed: "   "))
        XCTAssertNotNil(SearchPick.of(settlement, typed: "velika"))
    }

    func testEveryFieldIsCutToTheServersCaps() throws {
        let long = String(repeating: "x", count: 500)
        let ids = (0..<80).map { "id-\($0)" } + [String(repeating: "i", count: 101)]
        let row = GeocodeMatch(type: "STOP", name: long, id: "1", lat: 45.8, lon: 15.9, street: nil, houseNumber: nil,
                               country: nil, areas: [GeocodeArea(name: long, adminLevel: nil, default: true)],
                               category: long, searchKind: "station", onestopIds: ids)
        let pick = try XCTUnwrap(SearchPick.of(row, typed: long, caller: validCaller))
        XCTAssertEqual(pick.text.count, SearchPick.Cap.text)
        XCTAssertEqual(pick.label.count, SearchPick.Cap.label)
        XCTAssertEqual(pick.area?.count, SearchPick.Cap.area)
        XCTAssertEqual(pick.category?.count, SearchPick.Cap.category)
        XCTAssertEqual(pick.onestopIds?.count, SearchPick.Cap.onestopIds)
        XCTAssertTrue(pick.onestopIds?.allSatisfy { $0.count <= SearchPick.Cap.onestopId } ?? false)
    }

    func testAnUnusablePositionOrABadCallerIsNotSent() throws {
        let far = GeocodeMatch(type: "PLACE", name: "X", id: "x", lat: 95, lon: 15.9, street: nil, houseNumber: nil,
                               country: nil, areas: [], category: nil, searchKind: "settlement")
        XCTAssertNil(SearchPick.of(far, typed: "xyz"))
        let ok = GeocodeMatch(type: "PLACE", name: "X", id: "x", lat: 45, lon: 15.9, street: nil, houseNumber: nil,
                              country: nil, areas: [], category: nil, searchKind: "settlement")
        // A caller the map would refuse (400) is left out, so the pick still counts its day.
        XCTAssertNil(SearchPick.of(ok, typed: "xyz", caller: "short")?.caller)
        XCTAssertNil(SearchPick.of(ok, typed: "xyz", caller: "has spaces in it, too many")?.caller)
    }

    func testTheCallerIsMadeOncePerRunWithTheShapeTheMapAccepts() {
        let caller = SearchPickCaller.current
        XCTAssertTrue(SearchPickCaller.isValid(caller))
        XCTAssertTrue((16...64).contains(caller.count))
        XCTAssertEqual(SearchPickCaller.current, caller, "the same value for the whole run")
        XCTAssertNotEqual(SearchPickCaller.make(), SearchPickCaller.make(), "random, never derived from the device")
        XCTAssertEqual(SearchPickCaller.make(length: 4).count, 16)
        XCTAssertEqual(SearchPickCaller.make(length: 500).count, 64)
        XCTAssertFalse(SearchPickCaller.isValid(String(repeating: "a", count: 15)))
        XCTAssertFalse(SearchPickCaller.isValid(String(repeating: "a", count: 65)))
        XCTAssertFalse(SearchPickCaller.isValid("abcdefghijklmnopä"))
    }

    func testTheCallerIsNeverStored() {
        // It lives in memory only: nothing in the app's defaults holds it.
        let caller = SearchPickCaller.current
        let stored = UserDefaults.standard.dictionaryRepresentation().values.compactMap { $0 as? String }
        XCTAssertFalse(stored.contains(caller))
    }
}

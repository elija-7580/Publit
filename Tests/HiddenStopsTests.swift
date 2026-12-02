// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import XCTest
@testable import Publit

/// "Hide this stop" in Nearby (#287, wish #38).
final class HiddenStopsTests: XCTestCase {
    private func group(_ id: String, _ name: String, lat: Double, lon: Double = 16.37, stopIds: [String]? = nil,
                       pole: Bool = false, directions: [String] = []) -> StopGroup {
        StopGroup(id: id, name: name, coordinate: LatLon(lat: lat, lon: lon), stopIds: stopIds ?? [id],
                  departures: [], distance: nil, isPole: pole, directions: directions)
    }

    private func marienplatz() throws -> [StopGroup] {
        let res = try TransitousClient.makeDecoder()
            .decode(StopTimesResponse.self, from: Fixtures.data("stoptimes_marienplatz"))
        return StopGrouping.group(res.stopTimes, around: LatLon(lat: 48.1372, lon: 11.5755))
    }

    func testNothingHiddenShowsEverything() throws {
        let groups = try marienplatz()
        XCTAssertEqual(HiddenStops.visible(groups, hidden: []).map(\.id), groups.map(\.id))
    }

    func testHidingAStreetStopKeepsTheStationOfTheSameName() throws {
        let groups = try marienplatz()
        let bus = try XCTUnwrap(groups.first { $0.name == "Marienplatz" && $0.isPole })
        let hidden = HiddenStops.adding(bus, to: [])
        let shown = HiddenStops.visible(groups, hidden: hidden)
        XCTAssertEqual(shown.count, groups.count - 1)
        XCTAssertFalse(shown.contains { $0.id == bus.id })
        XCTAssertTrue(shown.contains { $0.name == "Marienplatz" && !$0.isPole }, "the station stays")
        XCTAssertEqual(shown.map(\.id), groups.map(\.id).filter { $0 != bus.id }, "order kept")
    }

    func testHidingAStationKeepsTheStreetStopInFrontOfIt() throws {
        let groups = try marienplatz()
        let station = try XCTUnwrap(groups.first { $0.name == "Marienplatz" && !$0.isPole })
        let shown = HiddenStops.visible(groups, hidden: [HiddenStop(station)])
        XCTAssertFalse(shown.contains { $0.name == "Marienplatz" && !$0.isPole })
        XCTAssertTrue(shown.contains { $0.name == "Marienplatz" && $0.isPole }, "the bus stop stays")
    }

    func testTheStopAcrossTheRoadStays() {
        // Two sides of one street stop: same name, about 22 m apart, own IDs.
        let north = group("at:1:north", "Rathaus", lat: 48.2100, pole: true, directions: ["Ring"])
        let south = group("at:1:south", "Rathaus", lat: 48.2102, pole: true, directions: ["Oper"])
        let hidden = HiddenStops.adding(north, to: [])
        XCTAssertEqual(HiddenStops.visible([north, south], hidden: hidden).map(\.id), ["at:1:south"])
        XCTAssertEqual(hidden.first?.directions, ["Ring"], "the list says which side is hidden")
    }

    func testFoundAgainWhenTheFeedGivesNewIds() {
        let hidden = [HiddenStop(group("old:7", "Rathaus", lat: 48.2100, pole: true)),
                      HiddenStop(group("old:hbf", "Hauptbahnhof", lat: 48.1850))]
        // The same street stop under a new ID, a few metres off; the station 120 m from its old middle.
        let stop = group("new:7", "rathaus", lat: 48.21003, pole: true)
        let station = group("new:hbf", "Hauptbahnhof", lat: 48.1861)
        let other = group("new:8", "Schottentor", lat: 48.2150, pole: true)
        XCTAssertEqual(HiddenStops.visible([stop, station, other], hidden: hidden).map(\.id), ["new:8"])
    }

    func testFoundAgainByAnyOfItsPlatformIds() {
        let hidden = [HiddenStop(group("s:1", "Praterstern", lat: 48.2180, stopIds: ["s:1:a", "s:1:b"]))]
        // Another platform heads the board next time, and the name is spelled differently.
        let later = group("s:9", "Wien Praterstern", lat: 48.2180, stopIds: ["s:1:b", "s:1:c"])
        XCTAssertTrue(HiddenStops.visible([later], hidden: hidden).isEmpty)
    }

    func testTheNumberAddedForADoubleIdDoesNotMatter() {
        XCTAssertEqual(HiddenStops.baseId("de:09162:2#3"), "de:09162:2")
        XCTAssertEqual(HiddenStops.baseId("de:09162:2"), "de:09162:2")
        XCTAssertEqual(HiddenStops.baseId("line#a"), "line#a")
        XCTAssertEqual(HiddenStops.baseId("x#"), "x#")
        let first = group("p:1#2", "Am Hof", lat: 48.2110, stopIds: [])
        let hidden = HiddenStops.adding(first, to: [])
        XCTAssertEqual(hidden.first?.id, "p:1")
        // Far from where it was and under another name: only the ID says it is the same.
        XCTAssertTrue(HiddenStops.visible([group("p:1#5", "Am Hof (Nord)", lat: 48.2200, stopIds: [])], hidden: hidden).isEmpty)
    }

    func testChosenByNameHidesStationAndStreetStops() throws {
        // The widget's own list: a stop picked by name, without knowing what kind stands there.
        let groups = try marienplatz()
        let station = try XCTUnwrap(groups.first { $0.name == "Marienplatz" && !$0.isPole })
        let byName = HiddenStop(id: "search:1", name: "Marienplatz", lat: station.coordinate.lat, lon: station.coordinate.lon)
        let shown = HiddenStops.visible(groups, hidden: [byName])
        XCTAssertFalse(shown.contains { $0.name == "Marienplatz" })
        XCTAssertEqual(shown.count, groups.filter { $0.name != "Marienplatz" }.count, "nothing else goes")
    }

    func testAStationOfTheSameNameInAnotherTownStays() {
        let hidden = [HiddenStop(group("a:1", "Bahnhof", lat: 48.2000))]
        XCTAssertEqual(HiddenStops.visible([group("b:1", "Bahnhof", lat: 48.3000)], hidden: hidden).count, 1)
    }

    func testAddingTwiceKeepsOneEntryAndRemovingBringsItBack() {
        let stop = group("at:1:north", "Rathaus", lat: 48.2100, pole: true)
        let once = HiddenStops.adding(stop, to: [])
        XCTAssertEqual(HiddenStops.adding(stop, to: once), once)
        let none = HiddenStops.removing(once[0], from: once)
        XCTAssertTrue(none.isEmpty)
        XCTAssertEqual(HiddenStops.visible([stop], hidden: none).count, 1)
    }

    func testListSurvivesSavingAndAnUnreadableListIsEmpty() {
        let stops = [HiddenStop(group("at:1:north", "Rathaus", lat: 48.2100, pole: true, directions: ["Ring", "Oper"])),
                     HiddenStop(id: "search:1", name: "Marienplatz", lat: 48.1372, lon: 11.5755)]
        XCTAssertEqual(HiddenStops.decode(HiddenStops.encode(stops)), stops)
        XCTAssertNil(HiddenStops.decode(HiddenStops.encode(stops))[1].isPole)
        XCTAssertTrue(HiddenStops.decode(Data()).isEmpty)
        XCTAssertTrue(HiddenStops.decode(Data("{\"not\":\"a list\"}".utf8)).isEmpty)
    }
}

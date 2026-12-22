// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// #443: the station plan from OpenStreetMap and the way between two platforms.
final class StationPlanTests: XCTestCase {
    func testLevelTagForms() {
        XCTAssertEqual(StationLevels.parse("0"), [0])
        XCTAssertEqual(StationLevels.parse("-1;0"), [-1, 0])
        XCTAssertEqual(StationLevels.parse("0-2"), [0, 1, 2])
        XCTAssertEqual(StationLevels.parse("-2--1"), [-2, -1])
        XCTAssertEqual(StationLevels.parse("1.5;x"), [1.5])
        XCTAssertEqual(StationLevels.parse(nil), [])
        // Nonsense from OSM is dropped instead of looping forever or trapping.
        XCTAssertEqual(StationLevels.parse("1e20-1e20;inf;nan;-1"), [-1])
        XCTAssertEqual(StationLevels.name(-1), "-1")
        XCTAssertEqual(StationLevels.name(0.5), "0.5")
    }

    func testOverpassElementsBecomePlanItems() throws {
        let json = """
        {"elements":[
         {"type":"way","id":1,"center":{"lat":48.1966,"lon":16.3385},"tags":{"railway":"platform","ref":"1;2","level":"0"}},
         {"type":"node","id":2,"lat":48.1964,"lon":16.3380,"tags":{"railway":"subway_entrance","ref":"A"}},
         {"type":"node","id":3,"lat":48.1965,"lon":16.3383,"tags":{"highway":"elevator","level":"-2;-1;0"}},
         {"type":"way","id":4,"center":{"lat":48.1965,"lon":16.3384},"tags":{"highway":"steps","conveying":"forward","level":"-1;0"}},
         {"type":"way","id":5,"center":{"lat":48.1960,"lon":16.3390},"tags":{"highway":"steps"}},
         {"type":"way","id":6,"center":{"lat":48.1966,"lon":16.3386},"tags":{"highway":"steps","tunnel":"yes"}},
         {"type":"way","id":7,"center":{"lat":48.1967,"lon":16.3387},"tags":{"public_transport":"platform","bus":"yes"}}
        ]}
        """
        let items = try StationPlans.parse(Data(json.utf8))
        XCTAssertEqual(items.map(\.kind), [.platform, .entrance, .elevator, .escalator, .stairs, .platform])
        XCTAssertEqual(items[0].label, "1/2")
        XCTAssertEqual(items[1].label, "A")
        XCTAssertEqual(items[2].levels, [-2, -1, 0])
        // The plain outdoor stair (id 5) is not part of the station.
        XCTAssertFalse(items.contains { $0.id == "w5" })
    }

    func testOverpassErrorRemarkIsAFailureNotAnEmptyPlan() {
        let json = #"{"elements":[],"remark":"runtime error: Query timed out in \"query\" at line 1 after 21 seconds."}"#
        XCTAssertThrowsError(try StationPlans.parse(Data(json.utf8)))
        XCTAssertThrowsError(try StationPlatforms.parse(Data(json.utf8)))
        XCTAssertEqual(try StationPlans.parse(Data(#"{"elements":[]}"#.utf8)), [])
    }

    // Two platforms on different floors, a lift and a stair between them.
    let p1 = StationPlanItem(id: "w1", kind: .platform, coordinate: LatLon(lat: 48.1966, lon: 16.3385), label: "1", levels: [0])
    let u3 = StationPlanItem(id: "w2", kind: .platform, coordinate: LatLon(lat: 48.1960, lon: 16.3385), label: "U3", levels: [-2])
    let stairs = StationPlanItem(id: "w3", kind: .stairs, coordinate: LatLon(lat: 48.1963, lon: 16.3385), label: nil, levels: [-2, -1, 0])
    let lift = StationPlanItem(id: "n4", kind: .elevator, coordinate: LatLon(lat: 48.1963, lon: 16.3400), label: nil, levels: [-2, 0])

    func testWayTakesTheNearestConnectionAndLiftsWhenStepFree() {
        let plan = StationPlan(items: [p1, u3, stairs, lift])
        XCTAssertEqual(plan.levels, [0, -2, -1].sorted(by: >))
        let quick = plan.way(from: p1, to: u3, stepFree: false)
        XCTAssertEqual(quick.via, stairs)
        XCTAssertFalse(quick.missingConnection)
        XCTAssertEqual(quick.meters, 66.7 * PlatformWalk.detour, accuracy: 3)
        let stepFree = plan.way(from: p1, to: u3, stepFree: true)
        XCTAssertEqual(stepFree.via, lift)
        XCTAssertGreaterThan(stepFree.meters, quick.meters)
        XCTAssertGreaterThanOrEqual(stepFree.minutes, 1)
    }

    func testWayWithoutLiftSaysSoAndSameFloorIsDirect() {
        let plan = StationPlan(items: [p1, u3, stairs])
        let way = plan.way(from: p1, to: u3, stepFree: true)
        XCTAssertNil(way.via)
        XCTAssertTrue(way.missingConnection)
        let p2 = StationPlanItem(id: "w9", kind: .platform, coordinate: LatLon(lat: 48.1966, lon: 16.3395), label: "2", levels: [0])
        let same = plan.way(from: p1, to: p2, stepFree: true)
        XCTAssertNil(same.via)
        XCTAssertFalse(same.missingConnection)
        // A stair spanning -1…0 does not get you from -2 to 0.
        XCTAssertFalse(StationPlan.connects(StationPlanItem(id: "x", kind: .stairs, coordinate: p1.coordinate, label: nil, levels: [-1, 0]), -2, 0))
        XCTAssertEqual(plan.platforms.map(\.label), ["1", "U3"])
    }
}

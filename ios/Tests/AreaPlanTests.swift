// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// "Anywhere within N km" (#223). Fixtures: api.transitous.org, 2026-11-29, München Hackerbrücke ↔ a field
/// near Aying (47.95, 11.80), Monday 30 Nov 08:00 UTC. `area_post_car`: last leg by car, 300 s
/// (Aying station, 3.1 km). `area_post_walk`: last leg on foot, 4167 s (Großhelfendorf, 0.8 and 1.5 km).
/// `area_pre_car`: the other way round, first leg by car, 300 s (Aying and Großhelfendorf).
final class AreaPlanTests: XCTestCase {
    private let field = LatLon(lat: 47.95, lon: 11.80)

    private func plan(_ name: String) throws -> [Itinerary] {
        try TransitousClient.makeDecoder().decode(PlanResponse.self, from: Fixtures.data(name)).itineraries
    }

    func testBudgetsFollowTheRadius() {
        XCTAssertEqual(AreaPlan.carSeconds(radiusKm: 5), 299)
        XCTAssertEqual(AreaPlan.carSeconds(radiusKm: 1), AreaPlan.minCarSeconds)
        XCTAssertEqual(AreaPlan.walkSeconds(radiusKm: 5), 4167)
        // The server takes at most two hours for a street leg.
        XCTAssertEqual(AreaPlan.walkSeconds(radiusKm: 10), AreaPlan.maxStreetSeconds)
    }

    func testDestinationAreaAsksForCarAndWalkAtTheEnd() {
        let area = AreaPlan.Area(center: field, radiusKm: 5)
        let searches = AreaPlan.searches(from: nil, to: area)
        XCTAssertEqual(searches.map(\.postModes), [["CAR"], ["WALK"]])
        XCTAssertEqual(searches.map(\.preModes), [nil, nil])
        XCTAssertTrue(AreaPlan.searches(from: nil, to: nil).isEmpty)
    }

    func testQueryReplacesOnlyTheAreaEnd() {
        let base = TransitousClient.planQuery(from: LatLon(lat: 48.14, lon: 11.56), to: field, time: nil, arriveBy: false)
        let legs = AreaPlan.searches(from: nil, to: AreaPlan.Area(center: field, radiusKm: 5))[0]
        let q = AreaPlan.query(base, legs: legs)
        func value(_ name: String) -> [String] { q.filter { $0.name == name }.compactMap(\.value) }
        XCTAssertEqual(value("postTransitModes"), ["CAR"])
        XCTAssertEqual(value("maxPostTransitTime"), ["299"])
        // The start keeps the usual walk.
        XCTAssertEqual(value("maxPreTransitTime"), [String(TransitousClient.walkLimits.prePost)])
        XCTAssertTrue(value("preTransitModes").isEmpty)
    }

    func testCarLegIsDroppedAndTheRouteEndsAtTheStop() throws {
        let area = AreaPlan.Area(center: field, radiusKm: 5)
        let it = try XCTUnwrap(plan("area_post_car").first)
        XCTAssertEqual(it.legs.last?.mode, "CAR")
        let trimmed = try XCTUnwrap(AreaPlan.trimmed(it, from: nil, to: area))
        XCTAssertTrue(trimmed.legs.last?.isTransit == true)
        XCTAssertEqual(trimmed.legs.last?.to.name, "Aying")
        XCTAssertEqual(trimmed.endTime, trimmed.legs.last?.endTime)
        XCTAssertLessThan(trimmed.endTime, it.endTime)
        XCTAssertEqual(trimmed.duration, Int(trimmed.endTime.timeIntervalSince(trimmed.startTime)))
        // The walk to the first stop stays: the start is not an area.
        XCTAssertEqual(trimmed.legs.first?.mode, "WALK")
    }

    func testStopsOutsideTheRadiusAreLeftOut() throws {
        // Aying is 3.1 km from the field: in a 5 km area, not in a 2 km one.
        let it = try XCTUnwrap(plan("area_post_car").first)
        XCTAssertNotNil(AreaPlan.trimmed(it, from: nil, to: AreaPlan.Area(center: field, radiusKm: 5)))
        XCTAssertNil(AreaPlan.trimmed(it, from: nil, to: AreaPlan.Area(center: field, radiusKm: 2)))
    }

    func testMergeRanksAllStopsBestFirst() throws {
        let area = AreaPlan.Area(center: field, radiusKm: 5)
        let merged = AreaPlan.merge([try plan("area_post_walk"), try plan("area_post_car")], from: nil, to: area, arriveBy: false)
        XCTAssertFalse(merged.isEmpty)
        let stops = merged.compactMap { AreaPlan.stop(of: $0, side: .destination)?.name }
        // Both searches count: the car one finds Aying, the walk one Großhelfendorf next to the place.
        XCTAssertTrue(stops.contains("Aying"))
        XCTAssertTrue(stops.contains { $0.hasPrefix("Großhelfendorf") })
        XCTAssertEqual(stops.first, "Aying", "arrives first (08:48)")
        XCTAssertEqual(merged.map(\.endTime), merged.map(\.endTime).sorted())
        // Every ride once; via the same stop nothing another route beats on both times and changes.
        XCTAssertEqual(Set(merged.map(\.rideKey)).count, merged.count)
        for a in merged {
            let stop = AreaPlan.stop(of: a, side: .destination)?.stationId
            XCTAssertFalse(merged.contains { AreaPlan.stop(of: $0, side: .destination)?.stationId == stop && AreaPlan.dominates($0, a) })
        }
        for it in merged {
            XCTAssertTrue(it.legs.last?.isTransit == true)
            XCTAssertTrue(area.contains(try XCTUnwrap(it.legs.last?.to.coordinate)))
        }
    }

    func testArriveByPutsTheLatestDepartureFirst() throws {
        let area = AreaPlan.Area(center: field, radiusKm: 5)
        let merged = AreaPlan.merge([try plan("area_post_car"), try plan("area_post_walk")], from: nil, to: area, arriveBy: true)
        XCTAssertEqual(merged.map(\.startTime), merged.map(\.startTime).sorted(by: >))
    }

    func testStartAreaDropsTheDriveToTheStop() throws {
        let area = AreaPlan.Area(center: field, radiusKm: 5)
        let merged = AreaPlan.merge([try plan("area_pre_car")], from: area, to: nil, arriveBy: false)
        XCTAssertFalse(merged.isEmpty)
        for it in merged {
            XCTAssertTrue(it.legs.first?.isTransit == true)
            XCTAssertEqual(it.startTime, it.legs.first?.startTime)
        }
        let first = try XCTUnwrap(merged.first)
        let m = try XCTUnwrap(AreaPlan.meeting(first, side: .start, area: area))
        XCTAssertEqual(m.time, first.legs.first?.startTime)
        XCTAssertLessThanOrEqual(m.meters, area.radiusMeters)
    }

    func testDominatedRouteGoes() throws {
        let its = try plan("area_post_car")
        var leavesEarlier = its[0]
        leavesEarlier.startTime = its[0].startTime.addingTimeInterval(-600)
        XCTAssertTrue(AreaPlan.dominates(its[0], leavesEarlier))
        XCTAssertFalse(AreaPlan.dominates(its[0], its[0]))
    }

    func testShareTextNamesTheStopTimeAndDistance() throws {
        let area = AreaPlan.Area(center: field, radiusKm: 5)
        let it = try XCTUnwrap(AreaPlan.trimmed(try plan("area_post_car")[0], from: nil, to: area))
        let m = try XCTUnwrap(AreaPlan.meeting(it, side: .destination, area: area))
        XCTAssertEqual(m.stopName, "Aying")
        XCTAssertEqual(m.meters, 3108, accuracy: 15)
        let text = AreaPlan.shareText(m, placeName: "Field")
        XCTAssertTrue(text.contains("Aying"))
        XCTAssertTrue(text.contains(Fmt.time(m.time, tz: m.tz)))
        XCTAssertTrue(text.contains("Field"))
        XCTAssertTrue(text.contains("https://maps.apple.com/?ll="))
        XCTAssertTrue(AreaPlan.line(m, placeName: "Field").contains("Aying"))
    }
}

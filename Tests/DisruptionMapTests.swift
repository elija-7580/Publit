// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

final class DisruptionMapTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func stop(_ n: Int, cancelled: Bool = false, alerts: [Alert]? = nil) -> Place {
        let at = t0.addingTimeInterval(Double(n) * 120)
        return Place(name: "S\(n)", stopId: "s\(n)", parentId: nil, lat: 48 + Double(n) * 0.01, lon: 16, tz: nil,
                     arrival: at, departure: at, scheduledArrival: at, scheduledDeparture: at,
                     track: nil, scheduledTrack: nil, cancelled: cancelled ? true : nil, alerts: alerts)
    }

    private var path: [LatLon] { (0...60).map { LatLon(lat: 48 + Double($0) * 0.001, lon: 16) } }

    func testNothingWhenAllRuns() {
        let d = DisruptionMap.of(stops: (0...6).map { stop($0) }, path: path, cancelled: false)
        XCTAssertTrue(d.isEmpty)
    }

    func testSkippedStopsCloseTheStretchAroundThem() {
        let stops = (0...6).map { stop($0, cancelled: $0 == 2 || $0 == 3) }
        let d = DisruptionMap.of(stops: stops, path: path, cancelled: false)
        XCTAssertEqual(d.closures.count, 1)
        let c = d.closures[0]
        XCTAssertFalse(c.wholeRide)
        // From S1 (last served) to S4 (first served again).
        XCTAssertEqual(c.path.first!.lat, 48.01, accuracy: 0.0005)
        XCTAssertEqual(c.path.last!.lat, 48.04, accuracy: 0.0005)
        XCTAssertEqual(d.warnings.map(\.stop), ["S2", "S3"])
        XCTAssertTrue(d.warnings.allSatisfy(\.severe))
    }

    func testTwoSeparateGaps() {
        let stops = (0...6).map { stop($0, cancelled: $0 == 1 || $0 == 5) }
        XCTAssertEqual(DisruptionMap.of(stops: stops, path: path, cancelled: false).closures.count, 2)
    }

    func testCancelledRideIsOneWholeClosureWithoutStopSigns() {
        let d = DisruptionMap.of(stops: (0...3).map { stop($0) }, path: path, cancelled: true)
        XCTAssertEqual(d.closures.count, 1)
        XCTAssertTrue(d.closures[0].wholeRide)
        XCTAssertEqual(d.closures[0].path.count, path.count)
        XCTAssertTrue(d.warnings.isEmpty)
    }

    func testAlertGivesSignWithMostSeriousFirst() {
        let info = Alert(headerText: "Lift out of order", descriptionText: "", url: nil)
        let closed = Alert(headerText: "Track works", descriptionText: "", url: nil, effect: "NO_SERVICE")
        let stops = (0...3).map { stop($0, alerts: $0 == 2 ? [info, closed] : nil) }
        let d = DisruptionMap.of(stops: stops, path: path, cancelled: false)
        XCTAssertTrue(d.closures.isEmpty)
        XCTAssertEqual(d.warnings.count, 1)
        XCTAssertEqual(d.warnings[0].title, "Track works")
        XCTAssertTrue(d.warnings[0].severe)
    }

    func testExpiredAlertIsNotDrawn() {
        let old = Alert(headerText: "Old", descriptionText: "", url: nil,
                        impactPeriod: [AlertPeriod(start: t0.addingTimeInterval(-7200), end: t0.addingTimeInterval(-3600))])
        let stops = (0...3).map { stop($0, alerts: $0 == 1 ? [old] : nil) }
        XCTAssertTrue(DisruptionMap.of(stops: stops, path: path, cancelled: false).warnings.isEmpty)
    }

    func testWithoutPathFallsBackToStops() {
        let stops = (0...3).map { stop($0, cancelled: $0 == 2) }
        let d = DisruptionMap.of(stops: stops, path: [], cancelled: false)
        XCTAssertEqual(d.closures.first?.path.count, 3)
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// The ride at a glance: the stop behind you, where you are or the next stop, the next ones, the stop to get off.
final class RideGlanceTests: XCTestCase {
    typealias N = RideGlance.Node

    func testBeforeBoardingShowsTheBoardingStopTheNextOnesAndTheEnd() {
        XCTAssertEqual(RideGlance.nodes(count: 10, progress: .notStarted),
                       [N.stop(index: 0, mark: .here), .stop(index: 1, mark: .ahead), .stop(index: 2, mark: .ahead),
                        .stop(index: 3, mark: .ahead), .gap(count: 5), .stop(index: 9, mark: .getOff)])
    }

    func testBetweenStopsTheNextStopIsMarked() {
        XCTAssertEqual(RideGlance.nodes(count: 10, progress: .between(index: 3, fraction: 0.5)),
                       [N.stop(index: 3, mark: .past), .stop(index: 4, mark: .next), .stop(index: 5, mark: .ahead),
                        .stop(index: 6, mark: .ahead), .gap(count: 2), .stop(index: 9, mark: .getOff)])
    }

    func testShortRideShowsEveryStopWithoutGap() {
        XCTAssertEqual(RideGlance.nodes(count: 4, progress: .atStop(index: 1)),
                       [N.stop(index: 0, mark: .past), .stop(index: 1, mark: .here), .stop(index: 2, mark: .ahead),
                        .stop(index: 3, mark: .getOff)])
    }

    func testNextStopIsWhereToGetOff() {
        XCTAssertEqual(RideGlance.nodes(count: 8, progress: .between(index: 6, fraction: 0.2)),
                       [N.gap(count: 6), .stop(index: 6, mark: .past), .stop(index: 7, mark: .getOff)])
        XCTAssertEqual(RideGlance.nodes(count: 2, progress: .notStarted),
                       [N.stop(index: 0, mark: .here), .stop(index: 1, mark: .getOff)])
    }

    func testNeverMoreThanTheSlots() {
        for count in 2...30 {
            for i in 0..<count {
                let nodes = RideGlance.nodes(count: count, progress: .atStop(index: i))
                let stops = nodes.filter { if case .stop = $0 { return true } else { return false } }
                XCTAssertLessThanOrEqual(stops.count, 5, "count \(count) at \(i)")
                XCTAssertEqual(stops.last, i == count - 1 ? .stop(index: count - 1, mark: .here) : .stop(index: count - 1, mark: .getOff))
            }
        }
    }
}

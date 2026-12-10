// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// Arrival and departure apart where the vehicle waits (wish #69).
final class StopDwellTests: XCTestCase {
    private func stop(arrival: Date?, departure: Date?) -> Place {
        Place(name: "Linz Hbf", stopId: "l", parentId: nil, lat: 48.29, lon: 14.29, tz: "Europe/Vienna",
              arrival: arrival, departure: departure, scheduledArrival: nil, scheduledDeparture: nil,
              track: nil, scheduledTrack: nil, cancelled: nil, alerts: nil)
    }

    func testAWaitOfAMinuteOrMoreShowsBothTimes() throws {
        let a = Date(timeIntervalSince1970: 1_800_000_000)
        let line = try XCTUnwrap(StopDwell.line(stop(arrival: a, departure: a.addingTimeInterval(180))))
        XCTAssertTrue(line.contains(Fmt.time(a, tz: "Europe/Vienna")))
        XCTAssertTrue(line.contains(Fmt.time(a.addingTimeInterval(180), tz: "Europe/Vienna")))
    }

    func testANormalStopAndTheEndsSayNothing() {
        let a = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNil(StopDwell.line(stop(arrival: a, departure: a.addingTimeInterval(30))))
        XCTAssertNil(StopDwell.line(stop(arrival: nil, departure: a)), "first stop")
        XCTAssertNil(StopDwell.line(stop(arrival: a, departure: nil)), "last stop")
    }
}

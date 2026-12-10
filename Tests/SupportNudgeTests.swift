// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

final class SupportNudgeTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testOnlyFromTheTenthArrival() {
        XCTAssertFalse(SupportNudge.shouldShow(arrivals: 9, dismissedAt: nil, supporter: false, now: now))
        XCTAssertTrue(SupportNudge.shouldShow(arrivals: 10, dismissedAt: nil, supporter: false, now: now))
    }

    func testSupportersNeverSeeIt() {
        XCTAssertFalse(SupportNudge.shouldShow(arrivals: 50, dismissedAt: nil, supporter: true, now: now))
    }

    func testPutAwayItStaysAwayForHalfAYear() {
        let recently = now.addingTimeInterval(-179 * 86_400), longAgo = now.addingTimeInterval(-181 * 86_400)
        XCTAssertFalse(SupportNudge.shouldShow(arrivals: 50, dismissedAt: recently, supporter: false, now: now))
        XCTAssertTrue(SupportNudge.shouldShow(arrivals: 50, dismissedAt: longAgo, supporter: false, now: now))
    }

    func testEachTripCountsOnce() {
        let name = "SupportNudgeTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        SupportNudge.recordArrival(tripId: "a", defaults: defaults)
        SupportNudge.recordArrival(tripId: "a", defaults: defaults)
        SupportNudge.recordArrival(tripId: "b", defaults: defaults)
        XCTAssertEqual(defaults.integer(forKey: SupportNudge.arrivalsKey), 2)
    }

    func testAfterAPurchaseNoCardForAYear() {
        let defaults = UserDefaults(suiteName: "supportNudge.tests.support")!
        defaults.removePersistentDomain(forName: "supportNudge.tests.support")
        defaults.set(SupportNudge.arrivalsBeforeShowing, forKey: SupportNudge.arrivalsKey)
        XCTAssertTrue(SupportNudge.shouldShow(now: now, supporter: false, defaults: defaults))
        SupportNudge.recordSupport(now: now, defaults: defaults)
        XCTAssertFalse(SupportNudge.shouldShow(now: now.addingTimeInterval(364 * 86_400), supporter: false, defaults: defaults))
        XCTAssertTrue(SupportNudge.shouldShow(now: now.addingTimeInterval(366 * 86_400), supporter: false, defaults: defaults))
    }
}

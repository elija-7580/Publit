// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// When Publit asks for an App Store rating: after the third on-time arrival, once per version, every 120 days.
final class ReviewPromptTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testNotBeforeTheThirdGoodArrival() {
        XCTAssertFalse(ReviewPrompt.shouldAsk(arrivals: 2, lastAsked: nil, lastVersion: nil, version: "1.3", now: now))
        XCTAssertTrue(ReviewPrompt.shouldAsk(arrivals: 3, lastAsked: nil, lastVersion: nil, version: "1.3", now: now))
    }

    func testOncePerVersion() {
        let long = now.addingTimeInterval(-200 * 86_400)
        XCTAssertFalse(ReviewPrompt.shouldAsk(arrivals: 9, lastAsked: long, lastVersion: "1.3", version: "1.3", now: now))
        XCTAssertTrue(ReviewPrompt.shouldAsk(arrivals: 9, lastAsked: long, lastVersion: "1.3", version: "1.4", now: now))
    }

    func testWaits120Days() {
        let recent = now.addingTimeInterval(-30 * 86_400)
        XCTAssertFalse(ReviewPrompt.shouldAsk(arrivals: 9, lastAsked: recent, lastVersion: "1.2", version: "1.4", now: now))
    }

    func testCountsAndAsksOnTheThirdArrival() throws {
        let suite = "ReviewPromptTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let it = Itinerary(id: "x", duration: 600, startTime: now, endTime: now, transfers: 0, legs: [])
        XCTAssertFalse(ReviewPrompt.recordArrival(it, tripId: "a", now: now, version: "1.3", defaults: defaults))
        // The same trip again (screen reopened, "arrived" flipped) does not count twice.
        XCTAssertFalse(ReviewPrompt.recordArrival(it, tripId: "a", now: now, version: "1.3", defaults: defaults))
        XCTAssertFalse(ReviewPrompt.recordArrival(it, tripId: "b", now: now, version: "1.3", defaults: defaults))
        XCTAssertTrue(ReviewPrompt.recordArrival(it, tripId: "c", now: now, version: "1.3", defaults: defaults))
        XCTAssertFalse(ReviewPrompt.recordArrival(it, tripId: "d", now: now, version: "1.3", defaults: defaults))
    }
}

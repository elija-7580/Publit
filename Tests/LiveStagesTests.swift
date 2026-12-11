// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// The departure board no longer waits for slow extra live sources (`LiveOverlay.applyInStages`).
final class LiveStagesTests: XCTestCase {
    @MainActor
    func testBoardWithoutRidesIsShownOnceAndAtOnce() async {
        let res = StopTimesResponse(stopTimes: [], place: nil, nextPageCursor: nil)
        var shown = 0
        let started = Date()
        await LiveOverlay.applyInStages(res) { _ in shown += 1 }
        XCTAssertEqual(shown, 1)
        XCTAssertLessThan(Date().timeIntervalSince(started), LiveOverlay.quickBudget)
    }

    func testNothingToAskIsComplete() async {
        let r = await LiveOverlay.lookupChecked([], now: Date(), budget: 2)
        XCTAssertTrue(r.complete)
        XCTAssertTrue(r.fixes.isEmpty)
    }
}

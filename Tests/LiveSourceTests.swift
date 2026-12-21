// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// #445/#455: the map says when live data is old and that vehicle positions are estimated, not GPS.
final class LiveSourceTests: XCTestCase {
    func testStaleOnlyAfterMissedRefreshes() {
        let loaded = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNil(LiveMap.staleNotice(loadedAt: nil, refreshEvery: 30, now: loaded))
        XCTAssertNil(LiveMap.staleNotice(loadedAt: loaded, refreshEvery: 30, now: loaded.addingTimeInterval(119)))
        XCTAssertNotNil(LiveMap.staleNotice(loadedAt: loaded, refreshEvery: 30, now: loaded.addingTimeInterval(120)))
        XCTAssertNil(LiveMap.staleNotice(loadedAt: loaded, refreshEvery: 120, now: loaded.addingTimeInterval(180)), "zoomed out refreshes slower")
    }

    func testSourceNoteNamesTheOperator() {
        XCTAssertTrue(LiveMap.sourceNote(agency: "TTC").contains("TTC"))
        XCTAssertFalse(LiveMap.sourceNote(agency: " ").contains("Transitous"))
    }
}

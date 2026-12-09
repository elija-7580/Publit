// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// Wish #64: many alerts at a big station fold behind "Show all alerts".
final class AlertFoldingTests: XCTestCase {
    private func alerts(_ n: Int) -> [Alert] {
        (0..<n).map { Alert(headerText: "Alert \($0)", descriptionText: "", url: nil) }
    }

    func testFewAlertsShowInFull() {
        XCTAssertEqual(Alert.folded(alerts(2), showsAll: false).count, 2)
        // Folding would hide only one: show it instead of a "Show all" row.
        XCTAssertEqual(Alert.folded(alerts(3), showsAll: false).count, 3)
        XCTAssertFalse(Alert.needsFolding(alerts(3)))
    }

    func testManyAlertsFoldToTheFirstTwo() {
        let many = alerts(9)
        XCTAssertTrue(Alert.needsFolding(many))
        XCTAssertEqual(Alert.folded(many, showsAll: false).map(\.headerText), ["Alert 0", "Alert 1"])
        XCTAssertEqual(Alert.folded(many, showsAll: true).count, 9)
    }
}

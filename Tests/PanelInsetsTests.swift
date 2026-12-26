// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

final class PanelInsetsTests: XCTestCase {
    func testDuoListHasAnInsetThatTheScrollAreaDoesNot() {
        // iPhone19,4 unfolded, 951 × 669. Both the navigation controller
        // and the adjusted scroll area have zero side insets.
        XCTAssertTrue(PanelInsets.needsLocalReference(left: 0, right: 84, adjustedLeft: 0, adjustedRight: 0))
        XCTAssertTrue(PanelInsets.needsLocalReference(left: 84, right: 0, adjustedLeft: 0, adjustedRight: 0))
    }

    func testLeaveSymmetricAndAlreadyAdjustedListsAlone() {
        XCTAssertFalse(PanelInsets.needsLocalReference(left: 0, right: 0, adjustedLeft: 0, adjustedRight: 0))
        XCTAssertFalse(PanelInsets.needsLocalReference(left: 0.4, right: 0, adjustedLeft: 0, adjustedRight: 0))
        XCTAssertFalse(PanelInsets.needsLocalReference(left: 0, right: 84, adjustedLeft: 0, adjustedRight: 84))
    }
}

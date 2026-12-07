// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// #113: the wide layout's panel cancels any side safe area UIKit hands it.
final class PanelInsetsTests: XCTestCase {
    typealias Sides = PanelInsets.Sides

    func testNothingToDoWithoutSideInsets() {
        XCTAssertNil(PanelInsets.additional(measured: .zero, current: .zero))
        XCTAssertNil(PanelInsets.additional(measured: Sides(left: 0.3, right: 0.4), current: .zero))
    }

    /// iPhone Duo, unfolded: the upright tab bar's ~100 pt on the trailing edge reached the panel.
    func testTrailingInsetIsCancelled() {
        let fix = PanelInsets.additional(measured: Sides(left: 0, right: 104), current: .zero)
        XCTAssertEqual(fix, Sides(left: 0, right: -104))
    }

    /// Rotated, the bar moves to the other side: the next pass adds to what is already set.
    func testFurtherInsetAddsToTheEarlierCorrection() {
        let fix = PanelInsets.additional(measured: Sides(left: 59, right: 0), current: Sides(left: 0, right: -104))
        XCTAssertEqual(fix, Sides(left: -59, right: -104))
    }

    /// Once the inset is gone the correction stays; the next pass does not undo it.
    func testCorrectedPanelIsLeftAlone() {
        XCTAssertNil(PanelInsets.additional(measured: .zero, current: Sides(left: 0, right: -104)))
    }

    func testBurstLimit() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let recent = (0..<PanelInsets.burstLimit).map { now.addingTimeInterval(-0.1 * Double($0)) }
        XCTAssertFalse(PanelInsets.mayCorrect(at: now, after: recent))
        XCTAssertTrue(PanelInsets.mayCorrect(at: now, after: Array(recent.dropLast())))
        let old = recent.map { $0.addingTimeInterval(-5) }
        XCTAssertTrue(PanelInsets.mayCorrect(at: now, after: old))
    }
}

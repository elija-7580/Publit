// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

#if canImport(SwiftUI)
import XCTest
import SwiftUI
@testable import Publit

/// The dotted rail of a walk or change fills its row from edge to edge (feedback on build 162: gaps).
final class RailDotsTests: XCTestCase {
    func testDotsReachBothEndsWithHalfAStepOfRoom() {
        for height in [3.0, 22.0, 26.0, 44.0, 61.5, 130.0] as [CGFloat] {
            let n = RailDots.count(height: height)
            let step = height / CGFloat(n)
            let box = RailDots().path(in: CGRect(x: 0, y: 0, width: 16, height: height)).boundingRect
            XCTAssertGreaterThanOrEqual(n, 1)
            // First and last dot sit half a step from the edges, so two rows meet at one full step.
            XCTAssertEqual(box.minY, step / 2 - 2, accuracy: 0.01)
            XCTAssertEqual(box.maxY, height - step / 2 + 2, accuracy: 0.01)
            XCTAssertEqual(box.midX, 8, accuracy: 0.01)
            if height >= 12 { XCTAssertEqual(step, 8, accuracy: 2.7) }
        }
    }
}
#endif

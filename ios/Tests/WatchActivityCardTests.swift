// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest

/// The Live Activity on the Apple Watch (Smart Stack) was cut off at the top (#309): the card had four
/// lines of text and a bar where three lines fit. The widget extension cannot be laid out in a unit
/// test, so this reads its source: three fixed lines (wish #55), and the label shares a line with the
/// countdown instead of standing above it.
final class WatchActivityCardTests: XCTestCase {
    private func smallCard() throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Widgets/PublitWidgets.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "private struct SmallActivityView"))
        let end = try XCTUnwrap(source.range(of: "private struct StepIcon"))
        return String(source[start.lowerBound..<end.lowerBound])
    }

    /// Wish #55: a Live Activity is laid out at its ideal size, so `ViewThatFits` always took the tallest
    /// variant and the card was still cut. Now one fixed layout of three lines that never wrap.
    func testTheCardIsThreeLinesThatNeverWrap() throws {
        let card = try smallCard()
        XCTAssertFalse(card.contains("ViewThatFits"))
        XCTAssertFalse(card.contains("TripProgressBar"))
        XCTAssertFalse(card.contains("lineLimit(2)"))
        XCTAssertTrue(card.contains("Text(state.headline)"))
        XCTAssertTrue(card.contains(".fixedSize(horizontal: false, vertical: true)"))
    }

    func testLabelAndCountdownShareALine() throws {
        let card = try smallCard()
        let label = try XCTUnwrap(card.range(of: "CueLabel(state: state)"))
        let countdown = try XCTUnwrap(card.range(of: "Countdown(state: state)"))
        let row = try XCTUnwrap(card.range(of: "HStack(alignment: .firstTextBaseline"))
        XCTAssertLessThan(row.lowerBound, label.lowerBound)
        XCTAssertLessThan(label.lowerBound, countdown.lowerBound)
        // No stack of label above time any more.
        XCTAssertFalse(card[row.lowerBound..<countdown.lowerBound].contains("VStack"))
    }
}

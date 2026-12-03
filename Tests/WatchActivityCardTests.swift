// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest

/// The Live Activity on the Apple Watch (Smart Stack) was cut off at the top (#309): the card had four
/// lines of text and a bar where three lines fit. The widget extension cannot be laid out in a unit
/// test, so this reads its source: the card picks the first layout that fits, and the label shares a
/// line with the countdown instead of standing above it.
final class WatchActivityCardTests: XCTestCase {
    private func smallCard() throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Widgets/PublitWidgets.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "private struct SmallActivityView"))
        let end = try XCTUnwrap(source.range(of: "private struct StepIcon"))
        return String(source[start.lowerBound..<end.lowerBound])
    }

    func testTheCardPicksTheFirstLayoutThatFits() throws {
        let card = try smallCard()
        XCTAssertTrue(card.contains("ViewThatFits(in: .vertical)"))
        // From full to short; the last one is the countdown and one line of the sentence.
        XCTAssertEqual(card.components(separatedBy: "card(headlineLines:").count - 1, 5)   // four layouts and the function
        XCTAssertTrue(card.contains("card(headlineLines: 1, vehicle: false, progress: false)"))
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

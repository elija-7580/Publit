// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Widgets and complications cannot be laid out in a unit test, so these read the sources (as
/// `WatchActivityCardTests` does): the watch slots stay within their size (wish #55), tinted and clear
/// Home Screens keep badges and symbols readable (wish #56), and "Location needed" is only for missing
/// access (Publit-Android#102, same on iOS).
final class WidgetLookTests: XCTestCase {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// The watch redraws once per minute even when a refresh failed. Expired rows must
    /// make room for later departures instead of saying "now" until the next successful load.
    func testWatchBoardsExpireRowsAtTheTimelineDateBeforeLimiting() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let decoder = TransitousClient.makeDecoder()
        let times = try (-12...12).map { minute -> StopTime in
            let dep = DateParsing.format(now.addingTimeInterval(Double(minute) * 60))
            return try decoder.decode(StopTime.self, from: Data("""
            {"place":{"name":"A","stopId":"s","lat":48,"lon":16,"departure":"\(dep)"},
             "mode":"BUS","realTime":false,"headsign":"B","tripId":"\(minute)"}
            """.utf8))
        }
        let group = try XCTUnwrap(StopGrouping.group(times, around: nil).first)
        let later = now.addingTimeInterval(13 * 60)
        XCTAssertEqual(WatchBoard.saved(times, at: now).map(\.tripId), (0..<12).map(String.init))
        XCTAssertTrue(WatchBoard.saved(times, at: later).isEmpty)
        let nearby = WatchBoard.nearby([group], at: now)
        XCTAssertEqual(nearby.first?.departures.map(\.tripId), ["0", "1", "2", "3"])
        XCTAssertTrue(WatchBoard.nearby([group], at: later).isEmpty)
    }

    func testComplicationsStayInTheirSlots() throws {
        let s = try source("WatchWidgets/PublitComplications.swift")
        XCTAssertTrue(s.contains(".dynamicTypeSize(...DynamicTypeSize.large)"))
        // The round slot has the system backdrop and no running timer with hours, which was wider than the slot.
        XCTAssertTrue(s.contains("AccessoryWidgetBackground()"))
        XCTAssertTrue(s.contains("showsHours: false"))
        XCTAssertFalse(s.contains("style: .timer"))
        // Two rows when they fit, else one.
        XCTAssertTrue(s.contains("ViewThatFits(in: .vertical)"))
    }

    func testWatchLiveActivityTextIsCapped() throws {
        let s = try source("Widgets/PublitWidgets.swift")
        let small = try XCTUnwrap(s.range(of: "case .small:"))
        let rest = s[small.lowerBound...]
        let cap = try XCTUnwrap(rest.range(of: ".dynamicTypeSize(...DynamicTypeSize.large)"))
        let next = try XCTUnwrap(rest.range(of: "default:"))
        XCTAssertLessThan(cap.lowerBound, next.lowerBound)
    }

    func testTintedHomeScreenKeepsBadgesAndSymbolsReadable() throws {
        let badge = try source("Sources/Views/Components/LineBadge.swift")
        XCTAssertTrue(badge.contains("@Environment(\\.widgetRenderingMode)"))
        XCTAssertTrue(badge.contains(".widgetAccentable()"))
        let shortcuts = try source("Widgets/ShortcutsWidget.swift")
        // The filled plates go through the one building block that knows the rendering mode.
        let view = try XCTUnwrap(shortcuts.range(of: "struct ShortcutsWidgetView"))
        let plate = try XCTUnwrap(shortcuts.range(of: "struct WidgetIconPlate"))
        XCTAssertFalse(shortcuts[view.lowerBound..<plate.lowerBound].contains("Palette.fill"))
        XCTAssertTrue(shortcuts.contains("WidgetIconPlate(size: 44"))
        XCTAssertTrue(shortcuts.contains("WidgetIconPlate(size: 30"))
    }

    func testLocationNeededOnlyWithoutAccess() throws {
        let nearby = try source("Widgets/ShortcutsWidget.swift")
        XCTAssertTrue(nearby.contains("OneShotLocator.mayLocate()"))
        XCTAssertTrue(nearby.contains("favoritesBoard("))
        XCTAssertTrue(nearby.contains("\"Waiting for your location…\""))
        let watch = try source("WatchWidgets/PublitComplications.swift")
        XCTAssertTrue(watch.contains("OneShotLocator.mayLocate()"))
    }
}

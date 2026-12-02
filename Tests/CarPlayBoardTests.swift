// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Publit in CarPlay (driving task app, Dec 2026): what the start list, the departures and the trip card
/// say, and that the scene stays within Apple's rules (2 templates deep, 12 items, refresh ≥ 10 s).
final class CarPlayBoardTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testTitleJoinsLineAndDirection() {
        XCTAssertEqual(CarPlayBoard.title(line: "S1", direction: "Wien Floridsdorf"), "S1 · Wien Floridsdorf")
        XCTAssertEqual(CarPlayBoard.title(line: "S1", direction: "  "), "S1")
        XCTAssertEqual(CarPlayBoard.title(line: "S1", direction: nil), "S1")
    }

    func testDetailShowsMinutesDelayAndPlatform() {
        let d = CarPlayBoard.detail(time: now.addingTimeInterval(5 * 60), delayMinutes: 3, cancelled: false,
                                    platform: "2", tz: nil, now: now)
        XCTAssertTrue(d.contains(Formatting.time(now.addingTimeInterval(5 * 60))), d)
        XCTAssertTrue(d.contains(L10n.f("%lld min", 5)), d)
        XCTAssertTrue(d.contains(L10n.f("+%lld min", 3)), d)
        XCTAssertTrue(d.contains(L10n.f("Pl. %@", "2")), d)
    }

    func testDetailForLeavingNowAndCancelled() {
        let leaving = CarPlayBoard.detail(time: now.addingTimeInterval(20), delayMinutes: 0, cancelled: false,
                                          platform: nil, tz: nil, now: now)
        XCTAssertEqual(leaving, L10n.t("Now"))
        let cancelled = CarPlayBoard.detail(time: now, delayMinutes: 0, cancelled: true, platform: "1", tz: nil, now: now)
        XCTAssertTrue(cancelled.hasPrefix(L10n.t("Cancelled")), cancelled)
    }

    func testSavedStopsNearestFirstAndCapped() {
        let here = LatLon(lat: 48.2, lon: 16.37)
        var stops = (0..<9).map { i in
            SavedPlace(id: "s\(i)", name: "Stop \(i)", subtitle: nil, lat: 48.2 + Double(9 - i) * 0.01, lon: 16.37, stopId: "id\(i)")
        }
        stops.append(SavedPlace(id: "addr", name: "Address", subtitle: nil, lat: 48.2, lon: 16.37, stopId: nil))
        let shown = CarPlayBoard.savedStops(stops, near: here)
        XCTAssertEqual(shown.count, CarPlayBoard.maxSaved)
        XCTAssertEqual(shown.first?.id, "s8")
        XCTAssertFalse(shown.contains { $0.stopId == nil })
        XCTAssertEqual(CarPlayBoard.savedStops(stops, near: nil).first?.id, "s0")
    }

    #if canImport(ActivityKit)
    func testTripCardFromLiveActivity() {
        var s = TripActivityAttributes.ContentState(
            phase: "beforeLeaving", headline: "Leave in 6 min", detail: "", nextEvent: now, delayMinutes: 4,
            arrival: now.addingTimeInterval(3600), lineName: "REX 7", lineColor: nil, lineTextColor: nil, updatedAt: now)
        s.direction = "Wien Hbf"
        s.platform = "3"
        s.boardAt = "Krems"
        s.legTime = now.addingTimeInterval(600)
        s.destination = "Wien Mitte"
        let facts = CarPlayBoard.facts(s)
        XCTAssertEqual(facts.first, .init(title: L10n.t("Line"), value: "REX 7 · Wien Hbf"))
        XCTAssertTrue(facts.contains { $0.title == L10n.t("Platform") && $0.value == "3" })
        XCTAssertTrue(facts.contains { $0.title == L10n.t("Delay") })
        XCTAssertTrue(facts.contains { $0.value.hasPrefix("Wien Mitte") })
        let row = CarPlayBoard.tripRow(s)
        XCTAssertEqual(row.text, "Leave in 6 min")
        XCTAssertTrue(row.detail.hasPrefix("REX 7 · Wien Hbf"), row.detail)
    }
    #endif

    /// Apple's driving task rules: lists ready for 12 items, refresh not more often than every 10 seconds,
    /// and never more than two templates (the start list and one pushed list or card).
    func testStaysWithinDrivingTaskRules() throws {
        XCTAssertLessThanOrEqual(CarPlayBoard.maxItems, 12)
        XCTAssertGreaterThanOrEqual(CarPlayBoard.refreshSeconds, 10)
        XCTAssertLessThanOrEqual(CarPlayBoard.maxSaved + CarPlayBoard.maxNearby + 1, 12)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/CarPlay/CarPlaySceneDelegate.swift"), encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "interface.templates.count < 2").count - 1,
                       source.components(separatedBy: "pushTemplate(").count - 1)
        XCTAssertFalse(source.contains("CPSearchTemplate"))
        XCTAssertFalse(source.contains("CPMapTemplate"))
    }
}

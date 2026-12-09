// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Usual routes: when the phone checks them, what a check says, which prices changed and what was told already.
/// The zone is the first ride's (Europe/Zagreb here), never the phone's; cases near midnight and on the DST days.
final class UsualRouteRulesTests: XCTestCase {
    private let zagreb = TimeZone(identifier: "Europe/Zagreb")!

    private func utc(_ text: String) -> Date { SherlaneDates.parse(text)! }

    private func tram(start: String = "2026-12-01T06:30:00Z", end: String = "2026-12-01T07:00:00Z") -> SherlaneLeg {
        SherlaneLeg(operatorGlobalId: "gt-zet", mode: "TRAM", isTransit: true, startTime: start, endTime: end,
                    fromLat: 45.81, fromLon: 15.97, toLat: 45.80, toLon: 15.95, routeShortName: "2",
                    fromStopName: "Trg bana Jelačića", toStopName: "Savski most", fromTimeZone: "Europe/Zagreb")
    }

    private func route(_ schedule: SherlaneUsualSchedule?, legs: [SherlaneLeg]? = nil) -> UsualRoute {
        UsualRoute(id: "r1", name: "Work", legs: legs ?? [tram()], schedule: schedule, priceSnapshot: nil,
                   createdAt: .distantPast, updatedAt: .distantPast)
    }

    private let weekdays0730 = SherlaneUsualSchedule(days: SherlaneUsualSchedule.weekdays, leaveAt: "07:30", leadMinutes: 60, notify: true)

    // MARK: Schedule

    func testLeaveTimeIsStrictHHmm() {
        XCTAssertNotNil(SherlaneUsualSchedule.parseLeaveAt("07:30"))
        XCTAssertNil(SherlaneUsualSchedule.parseLeaveAt("7:30"))
        XCTAssertNil(SherlaneUsualSchedule.parseLeaveAt("24:00"))
        XCTAssertNil(SherlaneUsualSchedule.parseLeaveAt("07:60"))
        XCTAssertFalse(SherlaneUsualSchedule(days: 0, leaveAt: "07:30", leadMinutes: 60, notify: true).isValid)
        XCTAssertFalse(SherlaneUsualSchedule(days: 31, leaveAt: "07:30", leadMinutes: 45, notify: true).isValid)
        XCTAssertTrue(weekdays0730.isValid)
    }

    func testWeekdayBitsStartOnMonday() {
        XCTAssertEqual(SherlaneUsualSchedule.bit(forCalendarWeekday: 2), 1)   // Monday
        XCTAssertEqual(SherlaneUsualSchedule.bit(forCalendarWeekday: 6), 16)  // Friday
        XCTAssertEqual(SherlaneUsualSchedule.bit(forCalendarWeekday: 7), 32)  // Saturday
        XCTAssertEqual(SherlaneUsualSchedule.bit(forCalendarWeekday: 1), 64)  // Sunday
    }

    func testNoTimingWithoutNotificationsOrZone() {
        var off = weekdays0730
        off.notify = false
        XCTAssertNil(UsualRouteSchedule.timing(of: route(off)))
        var noZone = tram()
        noZone.fromTimeZone = nil
        XCTAssertNil(UsualRouteSchedule.timing(of: route(weekdays0730, legs: [noZone])))
        XCTAssertNotNil(UsualRouteSchedule.timing(of: route(weekdays0730)))
    }

    func testMorningCheckIsTheLeadBeforeTheLeaveTimeOnTheRoutesClock() throws {
        // Monday 7 December 2026, 06:00 in Zagreb (05:00 UTC).
        let timing = try XCTUnwrap(UsualRouteSchedule.timing(of: route(weekdays0730)))
        let next = try XCTUnwrap(UsualRouteSchedule.next(timing, now: utc("2026-12-07T05:00:00Z")))
        XCTAssertEqual(next.kind, .morning)
        XCTAssertEqual(next.at, utc("2026-12-07T05:30:00Z"))           // 06:30 Zagreb
        XCTAssertEqual(next.windowStart, utc("2026-12-07T06:30:00Z"))  // 07:30 Zagreb
        XCTAssertEqual(next.windowEnd, utc("2026-12-07T07:00:00Z"))    // the saved 30 minutes
    }

    func testEveningCheckComesTheEveningBeforeAScheduledDayOnly() throws {
        // Saturday noon: no ride on Saturday or Sunday, so the next check is Sunday 20:00 for Monday.
        let timing = try XCTUnwrap(UsualRouteSchedule.timing(of: route(weekdays0730)))
        let next = try XCTUnwrap(UsualRouteSchedule.next(timing, now: utc("2026-12-12T11:00:00Z")))
        XCTAssertEqual(next.kind, .evening)
        XCTAssertEqual(next.at, utc("2026-12-13T19:00:00Z"))
        XCTAssertEqual(next.windowStart, utc("2026-12-14T06:30:00Z"))
    }

    func testCheckJustBeforeLocalMidnightBelongsToTheNextDay() throws {
        // 23:50 Zagreb on Monday (22:50 UTC) is still Monday there; the next check is Tuesday's morning one.
        let late = SherlaneUsualSchedule(days: SherlaneUsualSchedule.everyDay, leaveAt: "00:30", leadMinutes: 30, notify: true)
        let timing = try XCTUnwrap(UsualRouteSchedule.timing(of: route(late)))
        let next = try XCTUnwrap(UsualRouteSchedule.next(timing, now: utc("2026-12-07T22:50:00Z")))
        XCTAssertEqual(next.kind, .morning)
        XCTAssertEqual(next.at, utc("2026-12-07T23:00:00Z"))           // Tuesday 00:00 Zagreb
        XCTAssertEqual(next.windowStart, utc("2026-12-07T23:30:00Z"))  // Tuesday 00:30 Zagreb
    }

    func testSpringForwardGapMovesTheLeaveTimeForwardAnHour() throws {
        // 28 March 2027: 02:00 jumps to 03:00 in Zagreb, so 02:30 does not exist and is read as 03:30 CEST.
        let early = SherlaneUsualSchedule(days: SherlaneUsualSchedule.everyDay, leaveAt: "02:30", leadMinutes: 30, notify: true)
        let timing = try XCTUnwrap(UsualRouteSchedule.timing(of: route(early)))
        let plans = UsualRouteSchedule.plans(timing, now: utc("2027-03-27T12:00:00Z"))
        XCTAssertTrue(plans.contains { $0.kind == .morning && $0.windowStart == utc("2027-03-28T01:30:00Z") })
    }

    func testAutumnOverlapTakesTheEarlierInstant() throws {
        // 31 October 2027: 03:00 goes back to 02:00 in Zagreb; 02:30 happens twice and the first (CEST) is taken.
        let early = SherlaneUsualSchedule(days: SherlaneUsualSchedule.everyDay, leaveAt: "02:30", leadMinutes: 30, notify: true)
        let timing = try XCTUnwrap(UsualRouteSchedule.timing(of: route(early)))
        let plans = UsualRouteSchedule.plans(timing, now: utc("2027-10-30T12:00:00Z"))
        XCTAssertTrue(plans.contains { $0.kind == .morning && $0.windowStart == utc("2027-10-31T00:30:00Z") })
    }

    func testWindowOfAFinishedTripReadsToTheEndOfTheLocalDay() {
        let check = UsualCheck(kind: .morning, at: utc("2026-12-07T05:30:00Z"), windowStart: utc("2026-12-07T06:30:00Z"),
                               windowEnd: utc("2026-12-07T07:00:00Z"))
        let window = UsualRouteSchedule.window(for: check, now: utc("2026-12-07T08:00:00Z"), zone: zagreb)
        XCTAssertEqual(window.from, utc("2026-12-07T08:00:00Z"))
        XCTAssertEqual(window.to, utc("2026-12-07T23:00:00Z"))  // midnight in Zagreb
    }

    func testPricingUsesTodaysLeaveTimeWhileAheadElseTheNextScheduledDay() {
        XCTAssertEqual(UsualRouteSchedule.pricingDeparture(now: utc("2026-12-07T05:00:00Z"), zone: zagreb, schedule: weekdays0730),
                       utc("2026-12-07T06:30:00Z"))
        // Friday after the leave time: Monday.
        XCTAssertEqual(UsualRouteSchedule.pricingDeparture(now: utc("2026-12-11T10:00:00Z"), zone: zagreb, schedule: weekdays0730),
                       utc("2026-12-14T06:30:00Z"))
    }

    func testRetimeKeepsEachLegsOffset() {
        let walk = SherlaneLeg(mode: "WALK", isTransit: false, startTime: "2026-12-01T06:20:00Z", endTime: "2026-12-01T06:30:00Z",
                               fromLat: 0, fromLon: 0, toLat: 0, toLon: 0)
        let moved = UsualRouteSchedule.retime([walk, tram()], firstStart: utc("2026-12-07T06:20:00Z"))
        XCTAssertEqual(moved[1].startDate, utc("2026-12-07T06:30:00Z"))
        XCTAssertEqual(moved[1].endDate, utc("2026-12-07T07:00:00Z"))
    }

    // MARK: What a check says

    private func fact(line: UsualLineState = .found, alertsChecked: Bool = true, warnings: [String] = [],
                      cancellations: UsualCancellationFact? = nil, agency: String = "ZET") -> UsualLegFact {
        UsualLegFact(lineLabel: "tram 2", agencyName: agency, lineState: line,
                     from: UsualStationFact(kind: .active, name: "Trg bana Jelačića"), to: nil,
                     alertsChecked: alertsChecked, warnings: warnings, cancellations: cancellations)
    }

    func testNoChangesNamesTheLineAndSaysWhenThereIsNoLiveData() {
        let live = UsualRouteRules.legLines(fact(cancellations: UsualCancellationFact(cancelled: 0, scheduled: 40, observable: 38, source: "ZET")))
        XCTAssertEqual(live.count, 1)
        XCTAssertFalse(live[0].warning)
        XCTAssertTrue(live[0].text.contains("tram 2"))
        XCTAssertFalse(live[0].text.contains("no live data"))
        let timetable = UsualRouteRules.legLines(fact())
        XCTAssertTrue(timetable[0].text.contains("no live data"))
    }

    func testAlertsNotReadIsNeverNoChanges() {
        let lines = UsualRouteRules.legLines(fact(alertsChecked: false))
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(lines[0].warning)
        XCTAssertFalse(lines[0].text.contains("No changes"))
    }

    func testLineNoLongerInTheTimetableSaysOnlyThat() {
        let lines = UsualRouteRules.legLines(fact(line: .notFound, warnings: ["Detour"]))
        XCTAssertEqual(lines.count, 1)
        XCTAssertTrue(lines[0].text.hasPrefix("Tram 2"))
    }

    func testCancellationsNameTheirSourceAndCountAgainOnANewDay() {
        let leg = fact(cancellations: UsualCancellationFact(cancelled: 3, scheduled: 12, observable: 12, source: "ZET"))
        let lines = UsualRouteRules.legLines(leg)
        XCTAssertTrue(lines.contains { $0.warning && $0.text.contains("3 of 12") && $0.text.contains("ZET") })
        let monday = UsualRouteRules.items([leg], day: "2026-12-07").map(\.key)
        let tuesday = UsualRouteRules.items([leg], day: "2026-12-08").map(\.key)
        XCTAssertNotEqual(monday, tuesday)
    }

    func testStationFacts() {
        XCTAssertNotNil(UsualRouteRules.stationText(UsualStationFact(kind: .retired, name: "A")))
        XCTAssertNotNil(UsualRouteRules.stationText(UsualStationFact(kind: .gone, name: "A")))
        XCTAssertNotNil(UsualRouteRules.stationText(UsualStationFact(kind: .replaced, name: "A", successorName: "B")))
        XCTAssertNil(UsualRouteRules.stationText(UsualStationFact(kind: .replaced, name: "A")))
        XCTAssertNil(UsualRouteRules.stationText(UsualStationFact(kind: .unknown, name: "A")))
    }

    func testCheckableLegNeedsAnAgencyAndALineOrStation() {
        XCTAssertTrue(UsualRouteRules.isCheckable(tram()))
        var noAgency = tram()
        noAgency.operatorGlobalId = nil
        XCTAssertFalse(UsualRouteRules.isCheckable(noAgency))
        var bare = tram()
        bare.routeShortName = nil
        XCTAssertFalse(UsualRouteRules.isCheckable(bare))
        bare.fromStationGlobalId = "gt-st-1"
        XCTAssertTrue(UsualRouteRules.isCheckable(bare))
    }

    // MARK: Prices

    private func price(_ product: Int, _ amount: Decimal?, _ currency: String = "EUR", state: String = "Priced") -> UsualPriceFact {
        UsualPriceFact(productId: product, name: "60-minute ticket", state: state, amount: amount, currency: currency)
    }

    func testOnlyAKnownPriceInTheSameCurrencyCanChange() {
        XCTAssertEqual(UsualRouteRules.priceChanges(saved: [price(1, 1.59)], now: [price(1, 1.99)]).count, 1)
        XCTAssertTrue(UsualRouteRules.priceChanges(saved: [price(1, 1.59)], now: [price(1, 1.59)]).isEmpty)
        XCTAssertTrue(UsualRouteRules.priceChanges(saved: [price(1, 1.59)], now: [price(1, 600, "HUF")]).isEmpty)
        XCTAssertTrue(UsualRouteRules.priceChanges(saved: [price(1, 1.59)], now: [price(1, nil, state: "Unknown")]).isEmpty)
        XCTAssertTrue(UsualRouteRules.priceChanges(saved: [price(1, 1.59)], now: [price(1, 2, state: "LookupFailed")]).isEmpty)
        XCTAssertTrue(UsualRouteRules.priceChanges(saved: [price(1, 1.59)], now: []).isEmpty)
        XCTAssertTrue(UsualRouteRules.priceChanges(saved: [price(1, 1.59)], now: [price(2, 1.99)]).isEmpty)
    }

    // MARK: Told once

    func testAChangeIsToldOnceForFourteenDays() {
        var seen: [String: Date] = [:]
        let now = utc("2026-12-07T05:30:00Z")
        XCTAssertEqual(UsualRouteNotified.unseen(seen, routeId: "r1", itemKeys: ["warn|a", "warn|a"], now: now), ["warn|a"])
        UsualRouteNotified.remember(&seen, routeId: "r1", itemKeys: ["warn|a"], now: now)
        XCTAssertTrue(UsualRouteNotified.unseen(seen, routeId: "r1", itemKeys: ["warn|a"], now: now.addingTimeInterval(3600)).isEmpty)
        // Another route's same item is its own.
        XCTAssertEqual(UsualRouteNotified.unseen(seen, routeId: "r2", itemKeys: ["warn|a"], now: now), ["warn|a"])
        // After 14 days it is forgotten and told again.
        let later = now.addingTimeInterval(15 * 24 * 3600)
        XCTAssertEqual(UsualRouteNotified.unseen(seen, routeId: "r1", itemKeys: ["warn|a"], now: later), ["warn|a"])
        UsualRouteNotified.remember(&seen, routeId: "r1", itemKeys: [], now: later)
        XCTAssertTrue(seen.isEmpty)
    }

    func testNotificationBodyShowsTwoItemsThenACount() {
        let body = UsualRouteRules.notificationBody(["a", "b", "c", "d"], kind: .morning, checkedAt: "06:30")
        let lines = body.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 4)
        XCTAssertEqual(lines[0], "a")
        XCTAssertTrue(lines[2].contains("2"))
        XCTAssertTrue(lines[3].contains("06:30"))
        let evening = UsualRouteRules.notificationBody(["a"], kind: .evening, checkedAt: "20:00")
        XCTAssertTrue(evening.hasPrefix("Tomorrow"))
    }
}

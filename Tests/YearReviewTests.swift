// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// "Your year in review": the year of "Your statistics" as a story.
final class YearReviewTests: XCTestCase {
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 8) -> Date {
        utc.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    private func line(_ mode: String, _ name: String) throws -> LostTime.Ride {
        try JSONDecoder().decode(LostTime.Ride.self, from: Data(#"{"mode":"\#(mode)","routeShortName":"\#(name)"}"#.utf8))
    }

    private func entry(_ id: String, _ start: Date, _ mode: String = "SUBWAY", _ name: String = "U6", km: Double = 6,
                       country: String? = "at") throws -> TravelLog.Entry {
        TravelLog.Entry(id: id, start: start, end: start.addingTimeInterval(1200),
                        rides: [TravelLog.Ride(line: try line(mode, name), meters: km * 1000, seconds: 1200, country: country)],
                        walkMeters: 0)
    }

    func testWhichYear() throws {
        let log = [try entry("a", day(2026, 3, 2)), try entry("b", day(2026, 3, 3)), try entry("c", day(2026, 11, 4))]
        XCTAssertEqual(YearReview.year(log, now: day(2026, 12, 11), calendar: utc), 2026)
        XCTAssertEqual(YearReview.year(log, now: day(2027, 1, 20), calendar: utc), 2026, "January looks back on the year that ended")
        XCTAssertNil(YearReview.year(log, now: day(2027, 2, 1), calendar: utc), "no trips in 2027 yet")
        XCTAssertNil(YearReview.year(Array(log.prefix(2)), now: day(2026, 12, 11), calendar: utc), "two trips make no story")
    }

    func testFactsOfTheYear() throws {
        // 2026 starts on a Thursday. Two Monday-morning U6 rides in March, a Railjet on a Saturday in May, one in 2025.
        let log = [try entry("old", day(2025, 6, 1)),
                   try entry("a", day(2026, 3, 2)), try entry("b", day(2026, 3, 9)),
                   try entry("c", day(2026, 5, 16, 18), "LONG_DISTANCE", "RJ", km: 300, country: "de")]
        let lost = [LostTime.Entry(id: "a", title: "", plannedArrival: day(2026, 3, 2), actualArrival: day(2026, 3, 2), ride: nil),
                    LostTime.Entry(id: "b", title: "", plannedArrival: day(2026, 3, 9), actualArrival: day(2026, 3, 9).addingTimeInterval(300), ride: nil),
                    LostTime.Entry(id: "c", title: "", plannedArrival: day(2026, 5, 16), actualArrival: day(2026, 5, 16), ride: nil)]
        let r = YearReview.make(log, lost: lost, year: 2026, now: day(2027, 1, 5), calendar: utc)
        XCTAssertEqual(r.summary.trips, 3, "only 2026")
        XCTAssertEqual(r.days.count, 365)
        XCTAssertEqual(r.firstWeekday, 3, "1 January 2026 is a Thursday")
        XCTAssertEqual(r.days[31 + 28 + 1], 1, "2 March")
        XCTAssertEqual(r.daysWithTrips, 3)
        XCTAssertEqual(r.longestMeters, 300_000)
        XCTAssertEqual(r.earthShare, 312_000 / YearReview.earthMeters, accuracy: 1e-9)
        XCTAssertEqual(r.busiestMonth?.index, 3)
        XCTAssertEqual(r.busiestMonth?.trips, 2)
        XCTAssertEqual(r.topMode?.mode.group, .train)
        XCTAssertEqual(r.favouriteWeekday, 0, "Monday")
        XCTAssertEqual(r.favouritePart, 0, "6–9")
        XCTAssertEqual(r.summary.lines.first?.ride.lineName, "U6")
        XCTAssertEqual(r.pages, [.intro, .distance, .time, .months, .lines, .modes, .when, .countries, .punctuality, .co2, .share])
    }

    func testPagesWithLittleToSay() throws {
        let log = [try entry("a", day(2026, 3, 2), "FERRY", "F1", km: 0.5, country: nil),
                   try entry("b", day(2026, 3, 3), "FERRY", "F1", km: 0.5, country: nil),
                   try entry("c", day(2026, 3, 4), "FERRY", "F1", km: 0.5, country: nil)]
        let r = YearReview.make(log, lost: [], year: 2026, now: day(2026, 12, 11), calendar: utc)
        XCTAssertEqual(r.pages, [.intro, .distance, .time, .months, .lines, .modes, .when, .share],
                       "no countries, no live times, ferries save no CO₂")
    }

    func testFirstMaxKeepsTheEarlierOnATie() {
        XCTAssertEqual(YearReview.firstMax([1, 3, 3, 0]), 1)
        XCTAssertEqual(YearReview.firstMax([0, 0]), 0)
    }
}

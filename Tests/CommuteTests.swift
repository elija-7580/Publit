// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Smart Commute (#444): schedule, what to tell about today's connection, and learning regular trips.
final class CommuteTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Vienna")!
        c.firstWeekday = 2
        return c
    }()

    /// Wednesday 16 Dec 2026, h:m in Vienna.
    private func wed(_ h: Int, _ m: Int = 0, plusDays: Int = 0) -> Date {
        var dc = DateComponents(year: 2026, month: 12, day: 16 + plusDays, hour: h, minute: m)
        dc.timeZone = cal.timeZone
        return cal.date(from: dc)!
    }

    func testScheduleFindsTheNextWorkdayArrivalAndTheWindow() {
        let c = Commute(weekdays: Commute.workdays, arriveBy: 8 * 60 + 30)
        XCTAssertEqual(CommuteSchedule.next(c, after: wed(7), calendar: cal), wed(8, 30))
        XCTAssertEqual(CommuteSchedule.next(c, after: wed(9), calendar: cal), wed(8, 30, plusDays: 1), "today's is past: tomorrow")
        // Friday after 8:30: next is Monday.
        XCTAssertEqual(CommuteSchedule.next(c, after: wed(9, plusDays: 2), calendar: cal), wed(8, 30, plusDays: 5))
        XCTAssertEqual(CommuteSchedule.active(c, now: wed(7), calendar: cal), wed(8, 30))
        XCTAssertNil(CommuteSchedule.active(c, now: wed(6), calendar: cal), "more than two hours ahead")
        XCTAssertNil(CommuteSchedule.active(c, now: wed(7, plusDays: 3), calendar: cal), "Saturday is no commute day")
        XCTAssertNil(CommuteSchedule.next(Commute(weekdays: [], arriveBy: 500), after: wed(7), calendar: cal))
        XCTAssertEqual(CommuteSchedule.weekdaysText(Commute.workdays, calendar: cal), L10n.t("Mon–Fri"))
        XCTAssertEqual(CommuteSchedule.weekdaysText(Set(1...7), calendar: cal), L10n.t("Every day"))
        XCTAssertEqual(CommuteSchedule.weekdaysText([7, 1], calendar: cal),
                       [cal.shortWeekdaySymbols[6], cal.shortWeekdaySymbols[0]].joined(separator: ", "), "Monday-first order")
    }

    // MARK: Today's connection

    private func route(_ id: String, trip: String, leave: Date, depart: Date, arrive: Date, late: Int = 0, cancelled: Bool = false,
                       line: String = "U1") throws -> Itinerary {
        func iso(_ d: Date) -> String { DateParsing.format(d) }
        let start = depart.addingTimeInterval(Double(late) * 60)
        let end = arrive.addingTimeInterval(Double(late) * 60)
        let walk = """
        {"mode":"WALK","from":{"name":"Home","lat":48.2,"lon":16.3},"to":{"name":"Stop","stopId":"s1","lat":48.201,"lon":16.3},
         "duration":\(Int(depart.timeIntervalSince(leave))),"startTime":"\(iso(leave))","endTime":"\(iso(depart))",
         "scheduledStartTime":"\(iso(leave))","scheduledEndTime":"\(iso(depart))","realTime":false,"legGeometry":{"points":"","precision":6,"length":0}}
        """
        let ride = """
        {"mode":"SUBWAY","from":{"name":"Stop","stopId":"s1","lat":48.201,"lon":16.3},"to":{"name":"Work","stopId":"s2","lat":48.22,"lon":16.37},
         "duration":\(Int(arrive.timeIntervalSince(depart))),"startTime":"\(iso(start))","endTime":"\(iso(end))",
         "scheduledStartTime":"\(iso(depart))","scheduledEndTime":"\(iso(arrive))","realTime":true,"routeShortName":"\(line)",
         "tripId":"\(trip)","cancelled":\(cancelled),"legGeometry":{"points":"","precision":6,"length":0}}
        """
        let d = TransitousClient.makeDecoder()
        let legs = [try d.decode(Leg.self, from: Data(walk.utf8)), try d.decode(Leg.self, from: Data(ride.utf8))]
        return Itinerary(id: id, duration: Int(end.timeIntervalSince(leave)), startTime: leave, endTime: end, transfers: 0, legs: legs)
    }

    func testFirstLookSuggestsTheLastConnectionThatArrivesInTime() throws {
        let target = wed(8, 30)
        let early = try route("a", trip: "t1", leave: wed(7, 50), depart: wed(7, 55), arrive: wed(8, 15))
        let good = try route("b", trip: "t2", leave: wed(8, 0), depart: wed(8, 5), arrive: wed(8, 25))
        let tooLate = try route("c", trip: "t3", leave: wed(8, 10), depart: wed(8, 15), arrive: wed(8, 35))
        XCTAssertEqual(CommuteSchedule.best([early, good, tooLate], arriveBy: target, now: wed(7))?.id, "b")
        let out = CommuteWatch.decide(previous: nil, routes: [early, good, tooLate], target: target, now: wed(7))
        XCTAssertEqual(out.notice, .leave("b"))
        XCTAssertEqual(out.snapshot?.tripId, "t2")
        XCTAssertEqual(out.snapshot?.line, "U1")
        // The same again: nothing new to tell.
        let again = CommuteWatch.decide(previous: out.snapshot, routes: [early, good, tooLate], target: target, now: wed(7, 20))
        XCTAssertNil(again.notice)
    }

    func testLateRideIsToldOnceWithABetterConnection() throws {
        let target = wed(8, 30)
        let early = try route("a", trip: "t1", leave: wed(7, 50), depart: wed(7, 55), arrive: wed(8, 15))
        let good = try route("b", trip: "t2", leave: wed(8, 0), depart: wed(8, 5), arrive: wed(8, 25))
        let first = CommuteWatch.decide(previous: nil, routes: [early, good], target: target, now: wed(7)).snapshot
        // t2 is now 7 min late and misses 8:30; the earlier t1 still makes it.
        let lateGood = try route("b2", trip: "t2", leave: wed(8, 0), depart: wed(8, 5), arrive: wed(8, 25), late: 7)
        let out = CommuteWatch.decide(previous: first, routes: [early, lateGood], target: target, now: wed(7, 30))
        XCTAssertEqual(out.notice, .late(minutes: 7, instead: "a"))
        XCTAssertEqual(out.route, "a")
        XCTAssertEqual(out.snapshot?.toldDelay, 7)
        XCTAssertNil(CommuteWatch.decide(previous: out.snapshot, routes: [early, lateGood], target: target, now: wed(7, 35)).notice,
                     "the same delay is not told twice")
        // Two minutes late: no news.
        let bitLate = try route("b3", trip: "t2", leave: wed(8, 0), depart: wed(8, 5), arrive: wed(8, 25), late: 2)
        XCTAssertNil(CommuteWatch.decide(previous: first, routes: [early, bitLate], target: target, now: wed(7, 30)).notice)
    }

    func testCancelledRideOffersTheNextBest() throws {
        let target = wed(8, 30)
        let early = try route("a", trip: "t1", leave: wed(7, 50), depart: wed(7, 55), arrive: wed(8, 15))
        let good = try route("b", trip: "t2", leave: wed(8, 0), depart: wed(8, 5), arrive: wed(8, 25))
        let first = CommuteWatch.decide(previous: nil, routes: [early, good], target: target, now: wed(7)).snapshot
        let gone = try route("b2", trip: "t2", leave: wed(8, 0), depart: wed(8, 5), arrive: wed(8, 25), cancelled: true)
        let out = CommuteWatch.decide(previous: first, routes: [early, gone], target: target, now: wed(7, 30))
        XCTAssertEqual(out.notice, .cancelled(instead: "a"))
        XCTAssertEqual(out.snapshot?.tripId, "t1", "now following the new connection")
        let none = CommuteWatch.decide(previous: first, routes: [gone], target: target, now: wed(7, 30))
        XCTAssertEqual(none.notice, .cancelled(instead: nil))
        XCTAssertNil(CommuteWatch.decide(previous: none.snapshot, routes: [gone], target: target, now: wed(7, 40)).notice, "told once")
    }

    // MARK: Learning

    private func entry(_ id: String, end: Date, from: (Double, Double) = (48.2, 16.3), to: (Double, Double) = (48.22, 16.37)) -> TravelLog.Entry {
        TravelLog.Entry(id: id, start: end.addingTimeInterval(-1500), end: end, rides: [], walkMeters: 300,
                        from: TravelLog.End(name: "Home", lat: from.0, lon: from.1), to: TravelLog.End(name: "Office", lat: to.0, lon: to.1))
    }

    func testLearnsAWorkdayCommuteFromFourMornings() throws {
        // Mon 14 … Thu 17 Dec, arriving 8:12–8:24; one evening trip back does not count.
        let log = [entry("1", end: wed(8, 12, plusDays: -2)), entry("2", end: wed(8, 20, plusDays: -1)),
                   entry("3", end: wed(8, 24)), entry("4", end: wed(8, 18, plusDays: 1)),
                   entry("x", end: wed(18, 0), from: (48.22, 16.37), to: (48.2, 16.3))]
        let s = try XCTUnwrap(CommuteLearning.suggest(log, skip: [], now: wed(20, plusDays: 1), calendar: cal))
        XCTAssertEqual(s.commute.weekdays, Commute.workdays)
        XCTAssertEqual(s.commute.arriveBy, 8 * 60 + 20, "the usual arrival, rounded up to five minutes")
        XCTAssertEqual(s.trips, 4)
        XCTAssertEqual(s.from.name, "Home")
        XCTAssertEqual(s.to.name, "Office")
        XCTAssertNil(CommuteLearning.suggest(log, skip: [s.key], now: wed(20, plusDays: 1), calendar: cal), "put away or set up")
        XCTAssertNil(CommuteLearning.suggest(Array(log.prefix(3)), skip: [], now: wed(20, plusDays: 1), calendar: cal), "three days are not enough")
        XCTAssertNil(CommuteLearning.suggest(log, skip: [], now: wed(20, plusDays: 60), calendar: cal), "older than six weeks")
    }

    func testScatteredTimesAreNoCommute() {
        let log = [entry("1", end: wed(7, 0, plusDays: -2)), entry("2", end: wed(11, 0, plusDays: -1)),
                   entry("3", end: wed(15, 0)), entry("4", end: wed(19, 0, plusDays: 1))]
        XCTAssertNil(CommuteLearning.suggest(log, skip: [], now: wed(20, plusDays: 1), calendar: cal))
    }

    // MARK: Planning ahead and the card on Nearby

    private func snap(target: Date, depart: Date, checked: Date? = nil, late: Int = 0) -> CommuteSnapshot {
        CommuteSnapshot(target: target, tripId: "t", scheduledDeparture: depart, leave: depart.addingTimeInterval(-300),
                        departure: depart.addingTimeInterval(Double(late) * 60), arrival: target.addingTimeInterval(-300),
                        line: "U1", fromStop: "Stop", checked: checked)
    }

    func testPlansTheEveningBeforeThenOnlyWithinTheWindow() {
        let c = Commute(weekdays: Commute.workdays, arriveBy: 8 * 60 + 30)
        // Tuesday 18:00 → Wednesday 8:30 is 14.5 h ahead: planned now.
        let tue = wed(18, plusDays: -1)
        XCTAssertEqual(CommuteSchedule.upcoming(c, now: tue, calendar: cal), wed(8, 30))
        XCTAssertNil(CommuteSchedule.upcoming(c, now: wed(9, plusDays: 2), calendar: cal), "Friday after 8:30: Monday is too far")
        let target = wed(8, 30)
        XCTAssertTrue(CommuteSchedule.needsSearch(nil, target: target, now: tue), "first look")
        let planned = snap(target: target, depart: wed(8), checked: tue)
        XCTAssertFalse(CommuteSchedule.needsSearch(planned, target: target, now: tue.addingTimeInterval(3600)), "planned, window not yet on")
        XCTAssertTrue(CommuteSchedule.needsSearch(planned, target: target, now: wed(7)), "window on: look again")
        let fresh = snap(target: target, depart: wed(8), checked: wed(7))
        XCTAssertFalse(CommuteSchedule.needsSearch(fresh, target: target, now: wed(7, 1)), "searched a minute ago")
        XCTAssertTrue(CommuteSchedule.needsSearch(fresh, target: target, now: wed(7, 3)))
        XCTAssertFalse(CommuteSchedule.needsSearch(fresh, target: target, now: wed(8, 5)), "gone")
        XCTAssertTrue(CommuteSchedule.needsSearch(fresh, target: wed(8, 30, plusDays: 1), now: wed(18)), "next day is new")
    }

    func testCardShowsTheNextCommuteUntilItsRideLeaves() {
        let a = snap(target: wed(8, 30), depart: wed(8), late: 4)
        let b = snap(target: wed(17, 30), depart: wed(17))
        let all = ["a": a, "b": b, "gone": snap(target: wed(8, 30), depart: wed(8))]
        XCTAssertEqual(CommuteSchedule.card(all, ids: ["a", "b"], now: wed(7))?.id, "a", "the one you leave for first; unsaved left out")
        XCTAssertEqual(a.lateMinutes, 4)
        XCTAssertEqual(CommuteSchedule.card(all, ids: ["a", "b"], now: wed(9))?.id, "b", "after the morning ride left")
        XCTAssertNil(CommuteSchedule.card(all, ids: ["a", "b"], now: wed(18)))
    }

    // MARK: "Depart at" and the line you take (Elijá 21.12.2026)

    func testDepartAtTakesTheFirstLeavingThenAndPrefersTheLine() throws {
        let at = wed(7, 45)
        let before = try route("a", trip: "t1", leave: wed(7, 40), depart: wed(7, 44), arrive: wed(8, 10))
        let first = try route("b", trip: "t2", leave: wed(7, 46), depart: wed(7, 50), arrive: wed(8, 15), line: "13A")
        let u1 = try route("c", trip: "t3", leave: wed(7, 52), depart: wed(7, 56), arrive: wed(8, 20))
        let leave = Commute(weekdays: Commute.workdays, arriveBy: 7 * 60 + 45, departs: true)
        XCTAssertEqual(CommuteSchedule.best([before, first, u1], commute: leave, target: at, now: wed(7))?.id, "b")
        var onU1 = leave
        onU1.line = "U1"
        XCTAssertEqual(CommuteSchedule.best([before, first, u1], commute: onU1, target: at, now: wed(7))?.id, "c", "the line you take")
        onU1.line = "U6"
        XCTAssertEqual(CommuteSchedule.best([before, first, u1], commute: onU1, target: at, now: wed(7))?.id, "b", "no such line: any")
        // Arriving, with a line: the last one on that line that is still in time.
        let arrive = Commute(weekdays: Commute.workdays, arriveBy: 8 * 60 + 30, line: "13A")
        XCTAssertEqual(CommuteSchedule.best([before, first, u1], commute: arrive, target: wed(8, 30), now: wed(7))?.id, "b")
        XCTAssertEqual(CommuteSchedule.summary(onU1, calendar: cal).components(separatedBy: " · ").last, "U6")
    }

    func testOlderSavedCommutesStillLoad() throws {
        let old = Data(#"{"weekdays":[2,3],"arriveBy":510,"alerts":false}"#.utf8)
        let c = try JSONDecoder().decode(Commute.self, from: old)
        XCTAssertEqual(c.arriveBy, 510)
        XCTAssertFalse(c.departs)
        XCTAssertNil(c.line)
        XCTAssertFalse(c.alerts)
    }
}

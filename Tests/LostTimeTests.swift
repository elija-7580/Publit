// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// "Lost time" (#321): delays at the destination of the user's own trips, summed on the device.
final class LostTimeTests: XCTestCase {
    private let t0 = 1_796_515_200.0   // 2026-12-06 00:00 UTC
    private func date(_ m: Double) -> Date { Date(timeIntervalSince1970: t0 + m * 60) }
    private func iso(_ m: Double) -> String { DateParsing.format(date(m)) }
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func entry(_ id: String, at m: Double, late: Double, line: String? = "U6") throws -> LostTime.Entry {
        LostTime.Entry(id: id, title: "A → B", plannedArrival: date(m), actualArrival: date(m + late),
                       ride: try line.map { LostTime.Ride(try leg($0, start: 0, end: 10, late: 0, realTime: true)) })
    }

    private func legJSON(_ line: String, start: Double, end: Double, late: Double, realTime: Bool, mode: String = "SUBWAY") -> String {
        """
        {"mode":"\(mode)","from":{"name":"A","lat":48.2,"lon":16.37},"to":{"name":"B","lat":48.3,"lon":16.5},
         "duration":\(Int((end - start) * 60)),"startTime":"\(iso(start + late))","endTime":"\(iso(end + late))",
         "scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))","realTime":\(realTime),
         "tripId":"\(line)-1","routeShortName":"\(line)","legGeometry":{"points":"","precision":6,"length":0}}
        """
    }

    private func leg(_ line: String, start: Double, end: Double, late: Double, realTime: Bool) throws -> Leg {
        try TransitousClient.makeDecoder().decode(Leg.self, from: Data(legJSON(line, start: start, end: end, late: late, realTime: realTime).utf8))
    }

    /// A ride from `start` to `end` (minutes), `late` minutes late at both ends, then a 5 min walk.
    private func route(_ line: String = "U6", start: Double, end: Double, late: Double, realTime: Bool = true) throws -> Itinerary {
        let walkStart = end + late, walkEnd = end + late + 5
        let walk = """
        {"mode":"WALK","from":{"name":"B","lat":48.3,"lon":16.5},"to":{"name":"C","lat":48.31,"lon":16.5},
         "duration":300,"startTime":"\(iso(walkStart))","endTime":"\(iso(walkEnd))",
         "scheduledStartTime":"\(iso(walkStart))","scheduledEndTime":"\(iso(walkEnd))","realTime":false,
         "legGeometry":{"points":"","precision":6,"length":0}}
        """
        let json = """
        {"id":"r-\(line)-\(start)","duration":\(Int((walkEnd - start - late) * 60)),"startTime":"\(iso(start + late))",
         "endTime":"\(iso(walkEnd))","transfers":0,"legs":[\(legJSON(line, start: start, end: end, late: late, realTime: realTime)),\(walk)]}
        """
        return try TransitousClient.makeDecoder().decode(Itinerary.self, from: Data(json.utf8))
    }

    private func trip(_ id: String, _ it: Itinerary, planned: Date? = nil) -> SavedTrip {
        SavedTrip(id: id, itinerary: it, fromName: "A", toName: "C", savedAt: date(-100), plannedArrival: planned)
    }

    // MARK: One trip

    func testUnderAMinuteIsOnTimeAndEarlyTakesNothingOff() {
        XCTAssertEqual(LostTime.lost(planned: date(0), actual: date(0.9)), 0)
        XCTAssertEqual(LostTime.lost(planned: date(0), actual: date(1)), 60)
        XCTAssertEqual(LostTime.lost(planned: date(0), actual: date(-4)), 0)
    }

    func testEntryComparesTheLastRidesLiveArrivalWithTheTimetable() throws {
        let it = try route(start: 0, end: 20, late: 7)
        XCTAssertEqual(LostTime.scheduledArrival(it), date(25), "timetable arrival = walk end without the ride's delay")
        let e = try XCTUnwrap(LostTime.entry(for: trip("t", it), now: date(60)))
        XCTAssertEqual(e.plannedArrival, date(25))
        XCTAssertEqual(e.actualArrival, date(32))
        XCTAssertEqual(e.lostSeconds, 7 * 60)
        XCTAssertEqual(e.ride?.lineName, "U6")
    }

    func testNoEntryBeforeArrivalWithoutLiveTimesOrForAWalk() throws {
        XCTAssertNil(LostTime.entry(for: trip("t", try route(start: 0, end: 20, late: 7)), now: date(10)), "not arrived yet")
        XCTAssertNil(LostTime.entry(for: trip("t", try route(start: 0, end: 20, late: 0, realTime: false)), now: date(60)),
                     "nothing measured")
    }

    /// A missed change: the new connection arrives later than the one planned when saving.
    func testPlannedArrivalFromSavingCountsAMissedChange() throws {
        let rerouted = try route("S7", start: 30, end: 50, late: 2)
        let e = try XCTUnwrap(LostTime.entry(for: trip("t", rerouted, planned: date(25)), now: date(90)))
        XCTAssertEqual(e.lostSeconds, (57 - 25) * 60)
    }

    // MARK: Totals

    func testSummarySplitsMonthYearAllTimeAndFindsTheWorst() throws {
        let entries = [
            try entry("a", at: 60, late: 12),                   // today
            try entry("b", at: 120, late: 0.5),                 // on time
            try entry("c", at: 180, late: -3),                  // early
            try entry("d", at: -60 * 24 * 20, late: 25, line: "13A"),  // 16 Nov: this year, not this month
            try entry("e", at: -60 * 24 * 400, late: 4),        // last year
        ]
        let s = LostTime.summary(entries, now: date(600), calendar: utc)
        XCTAssertEqual(s.month, 12 * 60)
        XCTAssertEqual(s.year, (12 + 25) * 60)
        XCTAssertEqual(s.total, (12 + 25 + 4) * 60)
        XCTAssertEqual(s.trips, 5)
        XCTAssertEqual(s.delayedTrips, 3)
        XCTAssertEqual(s.worst?.id, "d")
        XCTAssertEqual(s.lines.map(\.line), ["13A", "U6"])
        XCTAssertEqual(s.lines.last?.lostSeconds, 16 * 60)
        XCTAssertEqual(s.lines.last?.delayedTrips, 2)
    }

    func testEmptySummary() {
        let s = LostTime.summary([], now: date(0), calendar: utc)
        XCTAssertTrue(s.isEmpty)
        XCTAssertNil(s.worst)
        XCTAssertEqual(s.total, 0)
    }

    func testMergeAddsOnceAndUpdatesALaterRefresh() throws {
        let first = try XCTUnwrap(LostTime.merged([], with: [trip("t", try route(start: 0, end: 20, late: 3))], now: date(60)))
        XCTAssertEqual(first.count, 1)
        XCTAssertNil(LostTime.merged(first, with: [trip("t", try route(start: 0, end: 20, late: 3))], now: date(60)),
                     "nothing new: no write")
        let later = try XCTUnwrap(LostTime.merged(first, with: [trip("t", try route(start: 0, end: 20, late: 9))], now: date(60)))
        XCTAssertEqual(later.map { $0.lostSeconds }, [TimeInterval(9 * 60)])
    }

    // MARK: Store

    func testEntriesStayWhenThePastTripIsDeletedAndResetClearsThem() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { JSONPersistence.flush(); try? FileManager.default.removeItem(at: dir) }
        // A ride that ended an hour ago, 6 min late.
        let now = Date()
        let start = (now.timeIntervalSince1970 - t0) / 60 - 90
        let it = try route(start: start, end: start + 20, late: 6)
        let result: (Int, Int, Int, Int) = await MainActor.run {
            let store = TripStore(directory: dir)
            let saved = store.save(it, from: "A", to: "C")
            store.recordLostTime()
            let before = store.lostTime.count
            store.remove(saved.id)
            let after = store.lostTime.count
            JSONPersistence.flush()
            let reloaded = TripStore(directory: dir).lostTime.count
            store.resetLostTime()
            return (before, after, reloaded, store.lostTime.count)
        }
        XCTAssertEqual(result.0, 1)
        XCTAssertEqual(result.1, 1, "deleting the trip keeps its lost time")
        XCTAssertEqual(result.2, 1, "kept on disk")
        XCTAssertEqual(result.3, 0)
    }

    func testSavingKeepsTheTimetableArrival() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { JSONPersistence.flush(); try? FileManager.default.removeItem(at: dir) }
        let it = try route(start: 0, end: 20, late: 4)
        let planned = await MainActor.run { TripStore(directory: dir).save(it, from: "A", to: "C").plannedArrival }
        XCTAssertEqual(planned, date(25))
    }
}

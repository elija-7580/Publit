// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// "Your statistics": the user's own trips summed on the device.
final class TravelStatsTests: XCTestCase {
    private let t0 = 1_796_515_200.0   // 2026-12-06 00:00 UTC, a Sunday
    private func date(_ m: Double) -> Date { Date(timeIntervalSince1970: t0 + m * 60) }
    private func iso(_ m: Double) -> String { DateParsing.format(date(m)) }
    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func legJSON(_ line: String, mode: String, start: Double, end: Double, realTime: Bool = true,
                         distance: Double? = nil, stop: String = "at-Wiener-Linien_1", cancelled: Bool = false) -> String {
        let d = distance.map { ",\"distance\":\($0)" } ?? ""
        return """
        {"mode":"\(mode)","from":{"name":"A","stopId":"\(stop)","lat":48.2,"lon":16.37},"to":{"name":"B","lat":48.3,"lon":16.37},
         "duration":\(Int((end - start) * 60)),"startTime":"\(iso(start))","endTime":"\(iso(end))",
         "scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))","realTime":\(realTime),"cancelled":\(cancelled),
         "tripId":"\(line)-1","routeShortName":"\(line)","legGeometry":{"points":"","precision":6,"length":0}\(d)}
        """
    }

    private func route(_ legs: [String], start: Double, end: Double) throws -> Itinerary {
        let json = """
        {"id":"r-\(start)","duration":\(Int((end - start) * 60)),"startTime":"\(iso(start))","endTime":"\(iso(end))",
         "transfers":\(max(0, legs.count - 1)),"legs":[\(legs.joined(separator: ","))]}
        """
        return try TransitousClient.makeDecoder().decode(Itinerary.self, from: Data(json.utf8))
    }

    private func trip(_ id: String, _ it: Itinerary) -> SavedTrip {
        SavedTrip(id: id, itinerary: it, fromName: "A", toName: "B", savedAt: date(-100))
    }

    func testEntryKeepsRidesDistanceAndCountry() throws {
        let it = try route([legJSON("U6", mode: "SUBWAY", start: 0, end: 10, distance: 5000),
                            legJSON("RJ", mode: "LONG_DISTANCE", start: 15, end: 75, stop: "de-DELFI_x")], start: 0, end: 75)
        XCTAssertNil(TravelLog.entry(for: trip("t", it), now: date(30)), "not arrived yet")
        let e = try XCTUnwrap(TravelLog.entry(for: trip("t", it), now: date(80)))
        XCTAssertEqual(e.rides.count, 2)
        XCTAssertEqual(e.rides[0].meters, 5000)
        XCTAssertEqual(e.rides[1].meters, 11_120, accuracy: 50, "no distance, no shape: straight line 0.1° north")
        XCTAssertEqual(e.rides.map(\.country), ["at", "de"])
        XCTAssertEqual(e.rideSeconds, 70 * 60)
    }

    func testTripsWithoutLiveTimesCountToo() throws {
        let it = try route([legJSON("13A", mode: "BUS", start: 0, end: 10, realTime: false)], start: 0, end: 10)
        XCTAssertNotNil(TravelLog.entry(for: trip("t", it), now: date(20)))
        XCTAssertNil(LostTime.entry(for: trip("t", it), now: date(20)), "lost time still needs live times")
    }

    func testCO2AgainstTheCar() {
        let ride = { (mode: String) in
            TravelLog.Ride(line: LostTime.Ride(try! self.leg(mode)), meters: 10_000, seconds: 600, country: nil)
        }
        XCTAssertEqual(TravelStats.savedGrams(ride("LONG_DISTANCE")), (154 - 29) * 10, accuracy: 0.01)
        XCTAssertEqual(TravelStats.savedGrams(ride("BUS")), (154 - 83) * 10, accuracy: 0.01)
        XCTAssertEqual(TravelStats.savedGrams(ride("SUBWAY")), (154 - 54) * 10, accuracy: 0.01)
        XCTAssertEqual(TravelStats.savedGrams(ride("FERRY")), 0)
    }

    private func leg(_ mode: String) throws -> Leg {
        try TransitousClient.makeDecoder().decode(Leg.self, from: Data(legJSON("X", mode: mode, start: 0, end: 10).utf8))
    }

    func testSummaryForTheYearWithPunctualityBarsLinesAndHeat() throws {
        // Mon 7 Dec 07:30, U6, 4 min late; Tue 8 Dec 17:00, U6 on time; 1 Nov S45; last year RJ.
        func e(_ id: String, _ line: String, _ mode: String, at m: Double) throws -> TravelLog.Entry {
            try XCTUnwrap(TravelLog.entry(for: trip(id, try route([legJSON(line, mode: mode, start: m, end: m + 20, distance: 8000)], start: m, end: m + 20)), now: date(m + 60)))
        }
        let log = [try e("old", "RJ", "LONG_DISTANCE", at: -60 * 24 * 400),
                   try e("nov", "S45", "SUBURBAN", at: -60 * 24 * 35),
                   try e("a", "U6", "SUBWAY", at: 60 * 24 + 450),
                   try e("b", "U6", "SUBWAY", at: 60 * 48 + 1020)]
        let lost = [LostTime.Entry(id: "a", title: "", plannedArrival: date(60 * 24 + 470), actualArrival: date(60 * 24 + 474), ride: nil),
                    LostTime.Entry(id: "b", title: "", plannedArrival: date(60 * 48 + 1040), actualArrival: date(60 * 48 + 1040), ride: nil)]
        let now = date(60 * 72)
        let year = TravelStats.summary(log, lost: lost, period: .year, now: now, calendar: utc)
        XCTAssertEqual(year.trips, 3)
        XCTAssertEqual(year.meters, 24_000)
        XCTAssertEqual(year.punctuality, TravelStats.Punctuality(onTime: 1, slightlyLate: 1, late: 0))
        XCTAssertEqual(year.lostSeconds, 240)
        XCTAssertEqual(year.bars.count, 12)
        XCTAssertEqual(year.bars[10].trips, 1)
        XCTAssertEqual(year.bars[11].trips, 2)
        XCTAssertTrue(year.bars[11].isCurrent)
        XCTAssertEqual(year.lines.first?.ride.lineName, "U6")
        XCTAssertEqual(year.lines.first?.rides, 2)
        XCTAssertNil(year.lines.first?.punctuality, "needs three measured arrivals")
        XCTAssertEqual(year.heat[0][0], 1, "Monday morning")
        XCTAssertEqual(year.heat[2][1], 1, "Tuesday 16–19")
        XCTAssertEqual(year.modes.map(\.group), [.suburban, .subway])
        XCTAssertEqual(year.countries, [TravelStats.CountryCount(code: "at", trips: 3)])

        let month = TravelStats.summary(log, lost: lost, period: .month, now: now, calendar: utc)
        XCTAssertEqual(month.trips, 2)
        XCTAssertEqual(month.bars.count, 31)
        let all = TravelStats.summary(log, lost: lost, period: .all, now: now, calendar: utc)
        XCTAssertEqual(all.trips, 4)
        XCTAssertEqual(all.bars.map(\.index), [2025, 2026])
    }

    func testAllTimeWithAClockSetBack() {
        let bars = TravelStats.bars([2027: 2, 2026: 1], period: .all, now: date(0), calendar: utc)
        XCTAssertEqual(bars.map(\.index), [2026, 2027])
    }

    func testFlag() {
        XCTAssertEqual(TravelStats.flag("at"), "🇦🇹")
    }

    func testLogStaysWhenThePastTripIsDeletedAndResetClearsIt() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { JSONPersistence.flush(); try? FileManager.default.removeItem(at: dir) }
        let start = (Date().timeIntervalSince1970 - t0) / 60 - 90
        let it = try route([legJSON("U6", mode: "SUBWAY", start: start, end: start + 20, realTime: false)], start: start, end: start + 20)
        let result: (Int, Int, Int, Int) = await MainActor.run {
            let store = TripStore(directory: dir)
            let saved = store.save(it, from: "A", to: "B")
            store.recordLostTime()
            let before = store.travelLog.count
            store.remove(saved.id)
            let after = store.travelLog.count
            JSONPersistence.flush()
            let reloaded = TripStore(directory: dir).travelLog.count
            store.resetStatistics()
            return (before, after, reloaded, store.travelLog.count)
        }
        XCTAssertEqual(result.0, 1)
        XCTAssertEqual(result.1, 1)
        XCTAssertEqual(result.2, 1)
        XCTAssertEqual(result.3, 0)
    }
}

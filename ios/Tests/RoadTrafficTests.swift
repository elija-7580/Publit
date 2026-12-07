// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// Road traffic as an extra risk for the change after a bus (#238): when it counts, how much,
/// and that live times and measured delays are never counted twice.
final class RoadTrafficTests: XCTestCase {
    private let t0 = 1_791_360_000.0   // Wednesday 7 Oct 2026, 10:00 in Vienna
    private var now: Date { Date(timeIntervalSince1970: t0 - 1800) }

    /// A ride from (48.20, 16.30) eastwards; `km` sets how far apart the stops are.
    private func leg(_ mode: String, _ from: String, _ to: String, start: Int, end: Int, realTime: Bool = false, delay: Int = 0,
                     km: Double = 5, route: String = "de-T_R9") throws -> Leg {
        func iso(_ m: Int, _ d: Int = 0) -> String { DateParsing.format(Date(timeIntervalSince1970: t0 + Double(m) * 60 + Double(d))) }
        let lon2 = 16.30 + km / 74.0
        let json = """
        {"mode":"\(mode)","from":{"name":"\(from)","stopId":"de-T_\(from)","lat":48.2,"lon":16.3,"tz":"Europe/Vienna"},
         "to":{"name":"\(to)","stopId":"de-T_\(to)","lat":48.2,"lon":\(lon2),"tz":"Europe/Vienna"},
         "duration":\((end - start) * 60),"startTime":"\(iso(start, delay))","endTime":"\(iso(end, delay))",
         "scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))","routeId":"\(route)",
         "realTime":\(realTime),"tripId":"\(mode)-\(from)-\(start)","legGeometry":{"points":"","precision":6,"length":0}}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    private func itinerary(_ legs: [Leg]) -> Itinerary {
        Itinerary(id: UUID().uuidString, duration: Int(legs.last!.endTime.timeIntervalSince(legs.first!.startTime)),
                  startTime: legs.first!.startTime, endTime: legs.last!.endTime,
                  transfers: max(0, legs.filter(\.isTransit).count - 1), legs: legs)
    }

    private func reading(traffic: Double, quiet: Double, meters: Double = 5_000, at: Date? = nil) -> RoadTraffic.Reading {
        RoadTraffic.Reading(trafficSeconds: traffic, quietSeconds: quiet, routeMeters: meters, measuredAt: at ?? now)
    }

    private let table = DelayHistory.Table(text: """
    D|2026-11-17|30|2026-10-19
    M|BUS|w|-30,0,60,120,240|-30,0,30,90,180|0|5000
    """)

    private func changes(_ it: Itinerary, traffic: Double?, history: DelayHistory.Table? = nil) -> [SmartRouting.Change] {
        SmartRouting.changes(it, at: now, history: { _ in history }, walkModel: .prior, extraSeconds: 0, learned: nil,
                             traffic: { _ in traffic })
    }

    // MARK: Which legs

    func testOnlyBusesWithoutLiveTimesLeavingSoon() throws {
        XCTAssertTrue(RoadTraffic.applies(to: try leg("BUS", "A", "B", start: 0, end: 20), at: now))
        XCTAssertTrue(RoadTraffic.applies(to: try leg("COACH", "A", "B", start: 0, end: 20), at: now))
        XCTAssertFalse(RoadTraffic.applies(to: try leg("BUS", "A", "B", start: 0, end: 20, realTime: true), at: now))
        XCTAssertFalse(RoadTraffic.applies(to: try leg("TRAM", "A", "B", start: 0, end: 20), at: now))
        XCTAssertFalse(RoadTraffic.applies(to: try leg("BUS", "A", "B", start: 0, end: 3), at: now), "too short to matter")
        XCTAssertFalse(RoadTraffic.applies(to: try leg("BUS", "A", "B", start: 150, end: 170), at: now), "beyond the forecast horizon")
        XCTAssertFalse(RoadTraffic.applies(to: try leg("BUS", "A", "B", start: -40, end: 20), at: now), "already under way")
    }

    func testOnlyBusesBeforeAChangeAreAsked() throws {
        let bus1 = try leg("BUS", "A", "B", start: 0, end: 20)
        let train = try leg("REGIONAL_RAIL", "B", "C", start: 25, end: 60)
        let bus2 = try leg("BUS", "C", "D", start: 65, end: 85)
        XCTAssertEqual(RoadTraffic.legsToCheck(itinerary([bus1, train, bus2]), at: now).map(\.from.name), ["A"])
    }

    // MARK: How much

    func testOnlyCongestionBeyondTheTimetableAllowanceCounts() throws {
        let bus = try leg("BUS", "A", "B", start: 0, end: 20)   // 1200 s: the timetable allows 180 s for traffic
        XCTAssertEqual(try XCTUnwrap(RoadTraffic.extraSeconds(for: bus, reading: reading(traffic: 1500, quiet: 900), at: now)), 420, accuracy: 0.1)
        XCTAssertNil(RoadTraffic.extraSeconds(for: bus, reading: reading(traffic: 1100, quiet: 900), at: now), "within the allowance")
        XCTAssertEqual(try XCTUnwrap(RoadTraffic.extraSeconds(for: bus, reading: reading(traffic: 5000, quiet: 900), at: now)),
                       RoadTraffic.maxExtraSeconds, accuracy: 0.1, "capped")
    }

    func testReadingsThatDoNotFitAreIgnored() throws {
        let bus = try leg("BUS", "A", "B", start: 0, end: 20)
        XCTAssertNil(RoadTraffic.extraSeconds(for: bus, reading: reading(traffic: 1500, quiet: 900, meters: 9_000), at: now),
                     "the car takes another road")
        XCTAssertNil(RoadTraffic.extraSeconds(for: bus, reading: reading(traffic: 1500, quiet: 900, at: now.addingTimeInterval(-1200)), at: now),
                     "too old")
        let live = try leg("BUS", "A", "B", start: 0, end: 20, realTime: true)
        XCTAssertNil(RoadTraffic.extraSeconds(for: live, reading: reading(traffic: 1500, quiet: 900), at: now), "live times win")
    }

    func testMeasuredDelaysAlreadyContainTheUsualTraffic() {
        XCTAssertEqual(RoadTraffic.beyondHistory(300, medianDelay: 60), 240)
        XCTAssertEqual(RoadTraffic.beyondHistory(50, medianDelay: 60), 0)
        XCTAssertEqual(RoadTraffic.beyondHistory(300, medianDelay: -30), 300)
    }

    func testQuietReadingIsAtNightInTheStopsTimeZone() throws {
        let vienna = try XCTUnwrap(TimeZone(identifier: "Europe/Vienna"))
        let quiet = RoadTraffic.quietTime(after: Date(timeIntervalSince1970: t0), timeZone: vienna)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = vienna
        XCTAssertEqual(cal.component(.hour, from: quiet), RoadTraffic.quietHour)
        XCTAssertEqual(quiet.timeIntervalSince(Date(timeIntervalSince1970: t0)), 17 * 3600, accuracy: 1)
    }

    func testStoreKeepsReadingsPerLegAndAsksAgainWhenOld() throws {
        let store = RoadTrafficStore()
        let bus = try leg("BUS", "A", "B", start: 0, end: 20)
        XCTAssertTrue(store.needsReading(bus, at: now))
        store.set(reading(traffic: 1500, quiet: 900), for: bus)
        XCTAssertFalse(store.needsReading(bus, at: now))
        XCTAssertTrue(store.needsReading(bus, at: now.addingTimeInterval(RoadTraffic.maxAge + 1)))
    }

    // MARK: The change after the bus

    func testTrafficLowersTheEstimatedChanceAndIsShown() throws {
        let bus = try leg("BUS", "A", "B", start: 0, end: 20)
        let train = try leg("REGIONAL_RAIL", "B", "C", start: 26, end: 60)
        let it = itinerary([bus, train])
        let calm = try XCTUnwrap(changes(it, traffic: nil).first)
        let jam = try XCTUnwrap(changes(it, traffic: 300).first)
        XCTAssertLessThan(jam.chance, calm.chance)
        XCTAssertEqual(jam.trafficMinutes, 5)
        XCTAssertNil(calm.trafficMinutes)
        XCTAssertTrue(jam.isEstimate)
        // The planned times stay as they are: only the risk changes.
        XCTAssertEqual(jam.spareMinutes, calm.spareMinutes)
    }

    func testLiveTimesAreNeverCombinedWithTraffic() throws {
        let bus = try leg("BUS", "A", "B", start: 0, end: 20, realTime: true, delay: 120)
        let train = try leg("REGIONAL_RAIL", "B", "C", start: 26, end: 60)
        let it = itinerary([bus, train])
        let without = try XCTUnwrap(changes(it, traffic: nil).first)
        let with = try XCTUnwrap(changes(it, traffic: 600).first)
        XCTAssertEqual(with.chance, without.chance)
        XCTAssertNil(with.trafficMinutes)
    }

    func testOnlyTrafficBeyondMeasuredDelaysCounts() throws {
        let bus = try leg("BUS", "A", "B", start: 0, end: 20)
        let train = try leg("BUS", "B", "C", start: 26, end: 60, route: "de-T_R8")
        let it = itinerary([bus, train])
        let measured = try XCTUnwrap(changes(it, traffic: nil, history: table).first)
        guard case .history = measured.source else { return XCTFail("expected measured chance, got \(measured.source)") }
        // The measured median delay of buses here is 60 s: 60 s of traffic is nothing new.
        let usual = try XCTUnwrap(changes(it, traffic: 60, history: table).first)
        XCTAssertEqual(usual.chance, measured.chance)
        XCTAssertNil(usual.trafficMinutes)
        XCTAssertEqual(usual.source, measured.source)
        // 360 s: 300 s more than usual, and the chance becomes an estimate.
        let jam = try XCTUnwrap(changes(it, traffic: 360, history: table).first)
        XCTAssertLessThan(jam.chance, measured.chance)
        XCTAssertEqual(jam.trafficMinutes, 5)
        XCTAssertTrue(jam.isEstimate)
    }

    func testTransferRiskWarnsOnlyTightAndMarksTheEstimate() throws {
        let bus = try leg("BUS", "A", "B", start: 0, end: 20)
        let train = try leg("REGIONAL_RAIL", "B", "C", start: 26, end: 60)
        let it = itinerary([bus, train])
        XCTAssertTrue(TransferRisk.warnings(for: it, traffic: { _ in nil }).isEmpty)
        let w = try XCTUnwrap(TransferRisk.warnings(for: it, traffic: { _ in 600 }).first)
        XCTAssertEqual(w.level, .tight)
        XCTAssertTrue(w.byTraffic)
        XCTAssertEqual(w.bufferMinutes, 6, "the planned buffer stays")
        let live = try leg("BUS", "A", "B", start: 0, end: 20, realTime: true)
        XCTAssertTrue(TransferRisk.warnings(for: itinerary([live, train]), traffic: { _ in 600 }).isEmpty)
    }
}

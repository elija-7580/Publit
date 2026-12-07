// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation
import XCTest
@testable import Publit

/// Crowding from publit.eu/<ns|ch>/data (tools/ns_bezetting.py, tools/ch_belegung.py in publit-site) and live from
/// Entur. Android `CrowdingTest` checks the same cases.
final class CrowdingTests: XCTestCase {
    // Train 3529 on 3 Dec 2026 (real NDOV data, shortened): Dordrecht … Utrecht … Eindhoven, split there.
    private let text = """
    D|2026-12-03|2026-12-02
    S|ddr|51.80720|4.66810
    S|gv|52.08080|4.32490
    S|ledn|52.16610|4.48170
    S|ut|52.08942|5.11012
    S|ehv|51.44330|5.48140
    S|hm|51.48470|5.66240
    T|3529|ddr|gv,3,VIRM,8|ledn,4|ut,3|ehv,2|hm,2,VIRM,4
    T|3024|ut|asd,5,?,0
    """

    private func leg(agency: String = "NS", number: String? = "3529", tripId: String? = "20261203_08:13_nl-OpenOV_1",
                     mode: String = "REGIONAL_RAIL", from: (Double, Double), to: (Double, Double)) throws -> Leg {
        func q(_ s: String?) -> String { s.map { "\"\($0)\"" } ?? "null" }
        let json = """
        {"mode":"\(mode)","from":{"name":"A","lat":\(from.0),"lon":\(from.1)},"to":{"name":"B","lat":\(to.0),"lon":\(to.1)},
         "duration":600,"startTime":"2026-12-03T08:09:00Z","endTime":"2026-12-03T08:35:00Z",
         "scheduledStartTime":"2026-12-03T08:09:00Z","scheduledEndTime":"2026-12-03T08:35:00Z",
         "realTime":false,"agencyName":"\(agency)","tripShortName":\(q(number)),"tripId":\(q(tripId)),
         "legGeometry":{"points":"","precision":6,"length":0}}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    func testParsesStationsAndTrains() {
        let day = Crowding.Day(text: text)
        XCTAssertEqual(day.date, "2026-12-03")
        XCTAssertEqual(day.stations.count, 6)
        XCTAssertEqual(day.trains[3529]?.stations, ["ddr", "gv", "ledn", "ut", "ehv", "hm"])
        XCTAssertEqual(day.trains[3529]?.sections[2], .init(to: "ut", level: .few, vehicle: "VIRM", coaches: 8))
        XCTAssertNil(day.trains[3024]?.sections[0].vehicle)
    }

    func testRideTakesBusiestSectionAndBoardingLength() {
        let day = Crowding.Day(text: text)
        // The Hague (near the station) to Utrecht: standing room between The Hague and Leiden.
        let i = day.info(train: 3529, from: LatLon(lat: 52.0812, lon: 4.3245), to: LatLon(lat: 52.0901, lon: 5.1102))
        XCTAssertEqual(i, .init(level: .standing, vehicle: "VIRM", coaches: 8, lengthChanges: false))
        // Utrecht to Helmond: shortened in Eindhoven.
        let j = day.info(train: 3529, from: LatLon(lat: 52.0901, lon: 5.1102), to: LatLon(lat: 51.4847, lon: 5.6624))
        XCTAssertEqual(j, .init(level: .many, vehicle: "VIRM", coaches: 8, lengthChanges: true))
        // A stop far from every station of the train, or the wrong way round: nothing.
        XCTAssertNil(day.info(train: 3529, from: LatLon(lat: 52.37, lon: 4.90), to: LatLon(lat: 52.09, lon: 5.11)))
        XCTAssertNil(day.info(train: 3529, from: LatLon(lat: 52.0901, lon: 5.1102), to: LatLon(lat: 52.0812, lon: 4.3245)))
        XCTAssertNil(day.info(train: 9999, from: LatLon(lat: 52.0812, lon: 4.3245), to: LatLon(lat: 52.0901, lon: 5.1102)))
    }

    func testOnlyNSTrainsWithPlainNumbers() throws {
        let a = (52.08, 4.32), b = (52.09, 5.11)
        XCTAssertEqual(Crowding.trainNumber(try leg(from: a, to: b)), 3529)
        XCTAssertNil(Crowding.trainNumber(try leg(agency: "Arriva", from: a, to: b)))
        XCTAssertNil(Crowding.trainNumber(try leg(number: "IC 3529", from: a, to: b)))
        XCTAssertNil(Crowding.trainNumber(try leg(number: nil, from: a, to: b)))
    }

    func testOperatingDayFromTripIdOrAmsterdamDate() throws {
        let a = (52.08, 4.32), b = (52.09, 5.11)
        XCTAssertEqual(Crowding.operatingDay(try leg(tripId: "20261202_24:13_nl-OpenOV_1", from: a, to: b)), "2026-12-02")
        XCTAssertEqual(Crowding.operatingDay(try leg(tripId: nil, from: a, to: b)), "2026-12-03")
    }

    func testStoreKeepsDayAndAnswersForLeg() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = CrowdingStore(cacheDirectory: dir)
        XCTAssertFalse(store.install(text: "D|2026-12-03|x\n"))
        XCTAssertTrue(store.install(text: text))
        let l = try leg(from: (52.0812, 4.3245), to: (52.0901, 5.1102))
        XCTAssertEqual(store.info(for: l)?.level, .standing)
        // A fresh store reads it back from disk.
        XCTAssertEqual(CrowdingStore(cacheDirectory: dir).info(for: l)?.coaches, 8)
    }

    func testDayInfoDefaultsToNS() {
        let day = Crowding.Day(text: text)
        let i = day.info(train: 3529, from: LatLon(lat: 52.0812, lon: 4.3245), to: LatLon(lat: 52.0901, lon: 5.1102))
        XCTAssertEqual(i?.source, .ns)
    }

    // Swiss day file (tools/ch_belegung.py, real data of 6 Dec 2026, shortened): IC 824 St. Gallen … Zürich HB … Bern.
    private let swiss = """
    D|2026-12-06|2026-12-06
    S|8503000|47.37818|8.54021
    S|8503016|47.45000|8.56236
    S|8507000|46.94883|7.43913
    S|8507100|46.75468|7.62948
    T|824|8503016|8503000,2|8507000,3|8507100,3
    """

    func testSwissTrainsByFeedAndMode() throws {
        let zh = (47.3782, 8.5402), be = (46.9488, 7.4391)
        let id = "20261206_14:47_ch-opentransportdataswiss26_.ojp-91-8-E.1.TA.1742.j26"
        let ic = try leg(agency: "Schweizerische Bundesbahnen SBB", number: "824", tripId: id, mode: "LONG_DISTANCE", from: zh, to: be)
        XCTAssertEqual(Crowding.dayProvider(for: ic)?.path, "ch")
        XCTAssertEqual(Crowding.trainNumber(ic), 824)
        XCTAssertEqual(Crowding.operatingDay(ic, timeZone: "Europe/Zurich"), "2026-12-06")
        // A bus in the same feed, or a train from another feed: not covered.
        XCTAssertNil(Crowding.dayProvider(for: try leg(agency: "PostAuto", number: "824", tripId: id, mode: "BUS", from: zh, to: be)))
        XCTAssertNil(Crowding.dayProvider(for: try leg(agency: "DB", number: "824", tripId: "20261206_14:47_de-DELFI_1", from: zh, to: be)))

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = CrowdingStore(cacheDirectory: dir)
        XCTAssertTrue(store.install(text: swiss, path: "ch"))
        XCTAssertEqual(store.info(for: ic), .init(level: .few, vehicle: nil, coaches: 0, lengthChanges: false, source: .switzerland))
        // The NS folder does not answer for Swiss trains.
        XCTAssertNil(CrowdingStore(cacheDirectory: dir).day(path: "ns", date: "2026-12-06"))
    }

    func testEnturJourneyAndLiveLevels() throws {
        let oslo = (59.9104, 10.7550), ski = (59.7190, 10.8360)
        let l = try leg(agency: "Vy", number: nil, tripId: "20261206_15:00_no-Entur_VYG:ServiceJourney:1141-HVK_443020-R",
                        from: oslo, to: ski)
        let j = try XCTUnwrap(Crowding.Entur.journey(l))
        XCTAssertEqual(j.id, "VYG:ServiceJourney:1141-HVK_443020-R")
        XCTAssertEqual(j.day, "2026-12-06")
        XCTAssertNil(Crowding.dayProvider(for: l))
        XCTAssertTrue(CrowdingStore.covers(l))
        XCTAssertNil(Crowding.Entur.journey(try leg(tripId: "20261206_15:00_nl-OpenOV_1", from: oslo, to: ski)))

        let json = """
        {"data":{"serviceJourney":{"estimatedCalls":[
         {"quay":{"latitude":59.922325,"longitude":10.678694},"occupancyStatus":"standingRoomOnly"},
         {"quay":{"latitude":59.9104,"longitude":10.754999},"occupancyStatus":"manySeatsAvailable"},
         {"quay":{"latitude":59.8000,"longitude":10.8000},"occupancyStatus":"fewSeatsAvailable"},
         {"quay":{"latitude":59.7190,"longitude":10.8360},"occupancyStatus":"noData"}]}}}
        """
        let calls = try XCTUnwrap(Crowding.Entur.calls(Data(json.utf8)))
        XCTAssertEqual(calls.count, 4)
        XCTAssertNil(calls[3].level)
        // Oslo S to Ski: the busiest departure on the way is "few seats"; before boarding does not count.
        XCTAssertEqual(Crowding.Entur.info(calls, from: LatLon(lat: oslo.0, lon: oslo.1), to: LatLon(lat: ski.0, lon: ski.1)),
                       .init(level: .few, vehicle: nil, coaches: 0, lengthChanges: false, source: .entur))
        XCTAssertNil(Crowding.Entur.calls(Data("{\"errors\":[]}".utf8)))
    }

    func testEnturOnlyAroundTheRide() throws {
        let l = try leg(from: (59.91, 10.75), to: (59.72, 10.84)) // 08:09–08:35 UTC
        let at = { (s: String) in ISO8601DateFormatter().date(from: s)! }
        XCTAssertFalse(Crowding.Entur.isLiveWindow(l, now: at("2026-12-03T07:00:00Z")))
        XCTAssertTrue(Crowding.Entur.isLiveWindow(l, now: at("2026-12-03T07:45:00Z")))
        XCTAssertTrue(Crowding.Entur.isLiveWindow(l, now: at("2026-12-03T08:30:00Z")))
        XCTAssertFalse(Crowding.Entur.isLiveWindow(l, now: at("2026-12-03T09:00:00Z")))
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation
import XCTest
@testable import Publit

/// NS crowding from publit.eu/ns/data (tools/ns_bezetting.py in publit-site). Android `NsCrowdingTest` checks the same cases.
final class NSCrowdingTests: XCTestCase {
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
                     from: (Double, Double), to: (Double, Double)) throws -> Leg {
        func q(_ s: String?) -> String { s.map { "\"\($0)\"" } ?? "null" }
        let json = """
        {"mode":"REGIONAL_RAIL","from":{"name":"A","lat":\(from.0),"lon":\(from.1)},"to":{"name":"B","lat":\(to.0),"lon":\(to.1)},
         "duration":600,"startTime":"2026-12-03T08:09:00Z","endTime":"2026-12-03T08:35:00Z",
         "scheduledStartTime":"2026-12-03T08:09:00Z","scheduledEndTime":"2026-12-03T08:35:00Z",
         "realTime":false,"agencyName":"\(agency)","tripShortName":\(q(number)),"tripId":\(q(tripId)),
         "legGeometry":{"points":"","precision":6,"length":0}}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    func testParsesStationsAndTrains() {
        let day = NSCrowding.Day(text: text)
        XCTAssertEqual(day.date, "2026-12-03")
        XCTAssertEqual(day.stations.count, 6)
        XCTAssertEqual(day.trains[3529]?.stations, ["ddr", "gv", "ledn", "ut", "ehv", "hm"])
        XCTAssertEqual(day.trains[3529]?.sections[2], .init(to: "ut", level: .few, vehicle: "VIRM", coaches: 8))
        XCTAssertNil(day.trains[3024]?.sections[0].vehicle)
    }

    func testRideTakesBusiestSectionAndBoardingLength() {
        let day = NSCrowding.Day(text: text)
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
        XCTAssertEqual(NSCrowding.trainNumber(try leg(from: a, to: b)), 3529)
        XCTAssertNil(NSCrowding.trainNumber(try leg(agency: "Arriva", from: a, to: b)))
        XCTAssertNil(NSCrowding.trainNumber(try leg(number: "IC 3529", from: a, to: b)))
        XCTAssertNil(NSCrowding.trainNumber(try leg(number: nil, from: a, to: b)))
    }

    func testOperatingDayFromTripIdOrAmsterdamDate() throws {
        let a = (52.08, 4.32), b = (52.09, 5.11)
        XCTAssertEqual(NSCrowding.operatingDay(try leg(tripId: "20261202_24:13_nl-OpenOV_1", from: a, to: b)), "2026-12-02")
        XCTAssertEqual(NSCrowding.operatingDay(try leg(tripId: nil, from: a, to: b)), "2026-12-03")
    }

    func testStoreKeepsDayAndAnswersForLeg() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = NSCrowdingStore(cacheDirectory: dir)
        XCTAssertFalse(store.install(text: "D|2026-12-03|x\n"))
        XCTAssertTrue(store.install(text: text))
        let l = try leg(from: (52.0812, 4.3245), to: (52.0901, 5.1102))
        XCTAssertEqual(store.info(for: l)?.level, .standing)
        // A fresh store reads it back from disk.
        XCTAssertEqual(NSCrowdingStore(cacheDirectory: dir).info(for: l)?.coaches, 8)
    }
}

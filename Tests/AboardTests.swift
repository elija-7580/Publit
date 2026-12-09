// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// "I'm already on board": the vehicles around you, nearest first.
final class AboardTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let here = LatLon(lat: 48.1500, lon: 11.5800)

    /// A vehicle driving north through `lon`, passing `here`'s latitude halfway at `t0`.
    private func track(_ id: String, lon: Double) -> VehicleTrack {
        let piece = VehicleTrack.Piece(
            departure: t0.addingTimeInterval(-60), arrival: t0.addingTimeInterval(60),
            ruler: PolylineRuler([LatLon(lat: 48.1450, lon: lon), LatLon(lat: 48.1550, lon: lon)]),
            toName: "Stop \(id)", delayMinutes: 0)
        return VehicleTrack(id: id, name: id, mode: "TRAM", colorHex: "#000000", realTime: true, pieces: [piece])
    }

    func testNearestFirstAndFarOnesLeftOut() {
        // ~0 m, ~150 m and ~1.5 km east of here.
        let tracks = [track("far", lon: 11.6000), track("near", lon: 11.5820), track("mine", lon: 11.5800)]
        let list = Aboard.candidates(tracks, here: here, at: t0)
        XCTAssertEqual(list.map(\.id), ["mine", "near"])
        XCTAssertLessThan(list[0].meters, 20)
        XCTAssertEqual(list[1].meters, 150, accuracy: 20)
        XCTAssertEqual(list[0].vehicle.nextStop, "Stop mine")
    }

    func testGoneVehiclesAreNotOffered() {
        let list = Aboard.candidates([track("mine", lon: 11.5800)], here: here, at: t0.addingTimeInterval(600))
        XCTAssertTrue(list.isEmpty)
    }

    func testAtMostEight() {
        let tracks = (0..<12).map { track("v\($0)", lon: 11.5800 + Double($0) * 0.0001) }
        XCTAssertEqual(Aboard.candidates(tracks, here: here, at: t0).count, Aboard.maxShown)
    }

    func testBoxIsWiderInLongitude() {
        let box = Aboard.box(around: here, meters: 600)
        XCTAssertEqual(box.max.lat - here.lat, 600 / 111_000, accuracy: 1e-9)
        XCTAssertGreaterThan(box.max.lon - here.lon, box.max.lat - here.lat)
    }

    // MARK: Late vehicles without live times (feedback 09.12.2026: a late train near Vienna was not offered)

    /// A segment going north through `here`'s longitude from 48.14 to 48.16, by the timetable from
    /// `dep` to `arr` minutes after `t0`.
    private func segment(_ trip: String, dep: Double, arr: Double, lon: Double = 11.5800, realTime: Bool = false) throws -> TripSegment {
        func iso(_ m: Double) -> String { DateParsing.format(t0.addingTimeInterval(m * 60)) }
        // A polyline may hold a backslash, which JSON needs escaped.
        let line = Polyline.encode([LatLon(lat: 48.1400, lon: lon), LatLon(lat: 48.1600, lon: lon)], precision: 5)
            .replacingOccurrences(of: "\\", with: "\\\\")
        let json = """
        {"trips":[{"tripId":"\(trip)","displayName":"S 50","routeShortName":"S50"}],"mode":"SUBURBAN","distance":2200,
         "from":{"name":"Before","stopId":"at:before","lat":48.14,"lon":\(lon)},"to":{"name":"After","lat":48.16,"lon":\(lon)},
         "departure":"\(iso(dep))","arrival":"\(iso(arr))","scheduledDeparture":"\(iso(dep))",
         "scheduledArrival":"\(iso(arr))","realTime":\(realTime),"polyline":"\(line)"}
        """
        return try TransitousClient.makeDecoder().decode(TripSegment.self, from: Data(json.utf8))
    }

    func testLateVehicleWithoutLiveTimesIsLookedUp() throws {
        // Due here 9 minutes ago by the timetable: on time it is gone, late it may be the one you sit in.
        let list = try Aboard.lateSuspects([segment("late", dep: -10, arr: -8)], here: here, now: t0)
        XCTAssertEqual(list.map(\.tripId), ["late"])
        XCTAssertEqual(list[0].ride.stopName, "Before")
        XCTAssertEqual(list[0].ride.stopId, "at:before")
        XCTAssertEqual(list[0].ride.scheduled, t0.addingTimeInterval(-600))
        XCTAssertEqual(list[0].ride.lines, ["S50", "S 50"])
        XCTAssertEqual(list[0].due.timeIntervalSince(t0), -540, accuracy: 15)
    }

    func testOnlyRecentVehiclesWithoutLiveTimesNearbyAreLookedUp() throws {
        let segments = try [
            segment("due-now", dep: -1, arr: 1),          // the timetable has it here now: no lookup needed
            segment("long-gone", dep: -50, arr: -48),     // later than half an hour: not yours
            segment("live", dep: -10, arr: -8, realTime: true),
            segment("elsewhere", dep: -10, arr: -8, lon: 11.6100),
            segment("found", dep: -10, arr: -8),
            segment("excluded", dep: -10, arr: -8),
        ]
        let list = Aboard.lateSuspects(segments, here: here, now: t0, excluding: ["excluded"])
        XCTAssertEqual(list.map(\.tripId), ["found"])
    }

    func testLeastLateFirstAndCapped() throws {
        let segments = try (0..<12).map { try segment("v\($0)", dep: -Double($0) - 4, arr: -Double($0) - 2) }
        let list = Aboard.lateSuspects(segments, here: here, now: t0)
        XCTAssertEqual(list.count, Aboard.maxLookups)
        XCTAssertEqual(list.first?.tripId, "v0")
    }

    func testFoundDelayPutsTheVehicleWhereYouAre() throws {
        let seg = try segment("late", dep: -10, arr: -8)
        // By the timetable it is gone.
        let plain = LiveMap.build([seg], filter: .all, precision: 5, tolerance: 2, tier: .detail, buses: true)
        XCTAssertTrue(Aboard.candidates(plain.tracks, here: here, at: t0).isEmpty)
        // The extra source says it left the stop before 9 minutes late.
        let suspect = try XCTUnwrap(Aboard.lateSuspects([seg], here: here, now: t0).first)
        let known = try XCTUnwrap(Aboard.known(suspect, LiveFix(departure: t0.addingTimeInterval(-60), source: "ÖBB")))
        XCTAssertEqual(known.source, "ÖBB")
        let shifted = LiveMap.build([seg], filter: .all, precision: 5, tolerance: 2, tier: .detail, buses: true, known: ["late": known])
        let list = Aboard.candidates(shifted.tracks, here: here, at: t0)
        XCTAssertEqual(list.map(\.id), ["late"])
        XCTAssertLessThan(list[0].meters, 50)
        XCTAssertEqual(list[0].vehicle.delayMinutes, 9)
        // A source without a time adds nothing.
        XCTAssertNil(Aboard.known(suspect, LiveFix(cancelled: true, source: "ÖBB")))
    }
}

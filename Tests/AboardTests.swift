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

    /// A live vehicle standing `lon` east of `here`.
    private func vehicle(_ id: String, lon: Double) -> LiveVehicle {
        LiveVehicle(id: id, name: id, mode: "TRAM", colorHex: "#000000", coordinate: LatLon(lat: here.lat, lon: lon),
                    heading: nil, nextStop: "", delayMinutes: 0, realTime: true)
    }

    func testLiveVehiclesAreNearestFirstAndFarOnesLeftOut() {
        let list = Aboard.candidates(vehicles: [vehicle("far", lon: 11.6000), vehicle("near", lon: 11.5820), vehicle("mine", lon: 11.5800)],
                                     here: here)
        XCTAssertEqual(list.map(\.id), ["mine", "near"])
    }

    func testLiveVehiclesAtMostEight() {
        let vehicles = (0..<12).map { vehicle("v\($0)", lon: 11.5800 + Double($0) * 0.0001) }
        XCTAssertEqual(Aboard.candidates(vehicles: vehicles, here: here).count, Aboard.maxShown)
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// "Stops nearby" shortcut with a chosen radius (Reddit wish, 30.11.2026).
final class StopsNearbyTests: XCTestCase {
    private let here = LatLon(lat: 48.2082, lon: 16.3738)

    /// A platform `north` metres north and `east` metres east of `here`.
    private func stop(_ name: String, _ id: String, north: Double, east: Double = 0, parent: String? = nil,
                      importance: Double = 0, modes: [String] = ["BUS"]) -> MapStop {
        let metresPerLon: Double = 111_320 * cos(here.lat * Double.pi / 180)
        let lat: Double = here.lat + north / 110_540
        let lon: Double = here.lon + east / metresPerLon
        return MapStop(name: name, stopId: id, parentId: parent, lat: lat, lon: lon, importance: importance, modes: modes)
    }

    func testOnlyStationsInsideTheRadiusNearestFirst() {
        let stops = [
            stop("Far Away", "f", north: 900),
            stop("Second", "b", north: 0, east: 300),
            stop("Closest", "a", north: 80),
            stop("Just Outside", "o", north: 520),
        ]
        let result = NearbyStops.within(stops, of: here, radius: 500, limit: 10)
        XCTAssertEqual(result.map(\.name), ["Closest", "Second"])
        XCTAssertEqual(result[0].distance, 80, accuracy: 2)
        XCTAssertEqual(result[1].distance, 300, accuracy: 3)
    }

    func testPlatformsOfOneStationAreOneStop() {
        let stops = [
            stop("Karlsplatz", "k1", north: 200, parent: "k", importance: 5, modes: ["SUBWAY"]),
            stop("Karlsplatz", "k2", north: 220, parent: "k", importance: 3, modes: ["TRAM"]),
            stop("Karlsplatz", "k3", north: 180, east: 30, modes: ["BUS"]),
        ]
        let result = NearbyStops.within(stops, of: here, radius: 500, limit: 10)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.stopId, "k")
        XCTAssertEqual(result.first?.mainMode, "SUBWAY")
    }

    func testLimitKeepsTheNearest() {
        let stops: [MapStop] = (1...30).map { i in
            let north: Double = Double(i) * 15
            let east: Double = Double(i % 2) * 400
            return stop("Stop \(i)", "s\(i)", north: north, east: east)
        }
        let result = NearbyStops.within(stops, of: here, radius: 1000, limit: 3)
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result.map(\.distance), result.map(\.distance).sorted())
    }

    func testNearStopsAreNotLostInABusyCity() {
        // Many important stations further out must not push the small stop next door out of the answer.
        var stops: [MapStop] = (0..<400).map { i in
            let north: Double = 1500 + Double(i)
            let east: Double = Double(i % 20) * 50
            return stop("Station \(i)", "x\(i)", north: north, east: east, importance: 10)
        }
        stops.append(stop("Next Door", "n", north: 40, importance: 0))
        let result = NearbyStops.within(stops, of: here, radius: 3000, limit: 5)
        XCTAssertEqual(result.first?.name, "Next Door")
    }

    func testRadiusAndLimitStayInRange() {
        XCTAssertEqual(NearbyStops.clampedRadius(5), NearbyStops.minRadius)
        XCTAssertEqual(NearbyStops.clampedRadius(99_999), NearbyStops.maxRadius)
        XCTAssertEqual(NearbyStops.clampedRadius(750), 750)
        XCTAssertEqual(NearbyStops.clampedLimit(0), 1)
        XCTAssertEqual(NearbyStops.clampedLimit(500), NearbyStops.maxLimit)
    }

    func testBoxHoldsTheCircle() {
        let (lo, hi) = NearbyStops.box(around: here, radius: 1000)
        XCTAssertEqual(LatLon(lat: lo.lat, lon: here.lon).distance(to: here), 1000, accuracy: 10)
        XCTAssertEqual(LatLon(lat: here.lat, lon: hi.lon).distance(to: here), 1000, accuracy: 10)
    }

    /// The intent's limits match the ones the loader clamps to.
    func testIntentRangesMatchTheLoader() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/Intents/PublitIntents.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("default: \(NearbyStops.defaultRadius), inclusiveRange: (\(NearbyStops.minRadius), \(NearbyStops.maxRadius))"))
        XCTAssertTrue(source.contains("default: \(NearbyStops.defaultLimit), inclusiveRange: (1, \(NearbyStops.maxLimit))"))
    }
}

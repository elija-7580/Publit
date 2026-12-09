// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// #224: in Valencia the live map drew Metrovalencia as straight lines criss-crossing the city.
/// The feed's shapes run back and forth between far stations, so each stop-to-stop piece of
/// line 5 (500 m) came out as a zigzag of 10 to 24 km. Fixture: a real `/map/trips` answer
/// (metro and tram only), recorded 29 Nov 2026 around 39.43,-0.42 to 39.52,-0.33.
final class ShapelessLinesTests: XCTestCase {
    private let decoder = TransitousClient.makeDecoder()

    private func valencia() throws -> [TripSegment] {
        try decoder.decode([TripSegment].self, from: Fixtures.data("map_trips_valencia"))
    }

    private func length(_ p: [LatLon]) -> Double {
        zip(p, p.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }

    private func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    func testNoDrawnPieceWandersFarFromItsStops() throws {
        let segs = try valencia()
        let raw = LiveMap.build(segs, filter: .all, precision: 5, tolerance: 2)
        XCTAssertFalse(raw.shapes.isEmpty)
        // Every stop-to-stop piece in the fixture is at most a few km; none may be drawn longer.
        for shape in raw.shapes {
            XCTAssertLessThan(length(shape.points), 5_000, "\(shape.id) zigzags across the city")
        }
    }

    func testBrokenShapeFallsBackToTheStraightHop() throws {
        let s = try XCTUnwrap(try valencia().first { $0.from.name == "Marítim" && $0.to.name == "Ayora" })
        let raw = Polyline.decode(s.polyline, precision: 5)
        XCTAssertGreaterThan(length(raw), 20_000, "the recorded shape runs out to the airport and back")
        let way = LiveMap.trackPoints(s, raw: raw)
        XCTAssertFalse(way.followsTracks)
        XCTAssertEqual(way.points, [s.from.coordinate, s.to.coordinate])
    }

    func testRealShapeIsKept() throws {
        // Horta Vella to Masies: 3.8 km of track for 3.7 km between the stops.
        let s = try XCTUnwrap(try valencia().first { $0.from.name == "Horta Vella" && $0.to.name == "Masies" })
        let raw = Polyline.decode(s.polyline, precision: 5)
        let way = LiveMap.trackPoints(s, raw: raw)
        XCTAssertTrue(way.followsTracks)
        XCTAssertEqual(way.points, raw)
    }

    /// Bus 486 from Krems station to Mautern (recorded 30 Nov 2026): the stops are 2.6 km apart across
    /// the Danube, the road goes over the bridge 2 km east, 7.5 km in all. Drawn straight, the line
    /// ran across the river and the fields (feedback 2026-11-30).
    func testRoadRoundARiverIsKept() throws {
        let s = try XCTUnwrap(try decoder.decode([TripSegment].self, from: Fixtures.data("map_trips_krems")).first)
        let raw = Polyline.decode(s.polyline, precision: 5)
        XCTAssertGreaterThan(length(raw), s.from.coordinate.distance(to: s.to.coordinate) * LiveMap.maxDetourRatio)
        let way = LiveMap.trackPoints(s, raw: raw)
        XCTAssertTrue(way.followsTracks)
        XCTAssertEqual(way.points, raw)
    }

    func testMunichShapesAreUntouched() throws {
        let segs = try decoder.decode([TripSegment].self, from: Fixtures.data("map_trips"))
        for s in segs {
            let raw = Polyline.decode(s.polyline, precision: 5)
            XCTAssertEqual(LiveMap.trackPoints(s, raw: raw).points, raw)
        }
    }

    func testStraightHopIsDrawnOnceForBothDirections() throws {
        let segs = try valencia()
        let snap = LiveMap.build(segs, filter: .all, precision: 5, tolerance: 2)
        let maritimAyora = snap.shapes.filter {
            $0.id.contains("es-Metro-de-Valencia_122") && $0.id.contains("es-Metro-de-Valencia_123")
        }
        // Line 5 runs Marítim–Ayora both ways (two segments) but is one line; line 7 is a metro too. Since 09.12.2026 lines
        // are coloured by kind (`MapPalette`), so the straight hop is drawn once for both lines and both directions.
        XCTAssertEqual(maritimAyora.filter { !$0.id.contains(">") }.count, 1)
        XCTAssertTrue(maritimAyora.allSatisfy { $0.colorHex == MapPalette.swatch("Subway").fill })
        // Shaped pieces stay one per direction (the tracks may differ).
        XCTAssertTrue(LiveMap.shapeKey(segs[0], color: "AAAAAA", straight: false).contains(">"))
    }

    func testVehicleTravelsTheStraightHop() throws {
        let segs = try valencia()
        let snap = LiveMap.build(segs, filter: .all, precision: 5, tolerance: 2)
        let trip = "20261129_13:00_es-Metro-de-Valencia_4871836"
        let track = try XCTUnwrap(snap.tracks.first { $0.id == trip })
        // 12:00 to 12:01 Marítim to Ayora: half way, the train is between the two stations,
        // not out near the airport where the broken shape went.
        let v = try XCTUnwrap(track.vehicle(at: date("2026-11-29T12:00:30Z")))
        let s = try XCTUnwrap(segs.first { $0.trips.first?.tripId == trip && $0.from.name == "Marítim" })
        let mid = LatLon(lat: (s.from.lat + s.to.lat) / 2, lon: (s.from.lon + s.to.lon) / 2)
        XCTAssertLessThan(v.coordinate.distance(to: mid), 50)
    }

    /// EC 202 and EC 144 between Wien Westbahnhof and Wien Meidling (recorded 9 Dec 2026, ÖBB, MÁV and
    /// PKP Intercity feeds): the stops are 2.5 km apart, the tracks run out west via Penzing, 10.5 km.
    /// Straightened, the trains ran north-south through Sechshaus on the map (feedback 2026-12-09).
    func testTrainLoopAroundTheCityIsKept() throws {
        let segs = try decoder.decode([TripSegment].self, from: Fixtures.data("map_trips_vienna_westbahn"))
        XCTAssertFalse(segs.isEmpty)
        for s in segs {
            let raw = Polyline.decode(s.polyline, precision: 5)
            XCTAssertGreaterThan(length(raw), 9_000)
            let way = LiveMap.trackPoints(s, raw: raw)
            XCTAssertTrue(way.followsTracks, s.trips.first?.displayName ?? "")
            XCTAssertEqual(way.points, raw)
        }
    }
}

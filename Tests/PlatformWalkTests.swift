// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// #427: the walk to the platform of the track where the feed has one point for the whole station.
final class PlatformWalkTests: XCTestCase {
    // Frankfurt (Main) Hauptbahnhof: DELFI's one point, and platforms 11 and 1 from OpenStreetMap (rounded).
    let station = LatLon(lat: 50.10668, lon: 8.662828)
    lazy var platforms = [
        StationPlatform(refs: ["11", "12"], coordinate: LatLon(lat: 50.1078, lon: 8.6630), level: 0),
        StationPlatform(refs: ["1", "2"], coordinate: LatLon(lat: 50.1065, lon: 8.6655)),
        StationPlatform(refs: ["101", "102"], coordinate: LatLon(lat: 50.10670, lon: 8.66290), level: -2),
    ]

    func testRefsFromOsmTags() {
        XCTAssertEqual(PlatformWalk.refs(["ref": "11;12"]), ["11", "12"])
        XCTAssertEqual(PlatformWalk.refs(["railway:track_ref": "3", "local_ref": "Gleis 3/4"]), ["3", "4"])
        XCTAssertEqual(PlatformWalk.normalize("Gleis 7a"), "7A")
        XCTAssertTrue(PlatformWalk.refs([:]).isEmpty)
    }

    func testAddsTheWayFromTheStationPointToTheTrack() {
        let extra = PlatformWalk.extraMeters(at: station, track: "11", platforms: platforms)
        XCTAssertGreaterThan(extra, 100, "platform 11 is north of DELFI's point")
        XCTAssertEqual(PlatformWalk.extraMeters(at: station, track: "101", platforms: platforms), 0, "S-Bahn platform is at the point")
        XCTAssertEqual(PlatformWalk.extraMeters(at: station, track: "11a", platforms: platforms), extra, "11a finds platform 11")
        XCTAssertEqual(PlatformWalk.extraMeters(at: station, track: "77", platforms: platforms), 0, "unknown track adds nothing")
        XCTAssertEqual(PlatformWalk.extraMeters(at: station, track: nil, platforms: platforms), 0)
        XCTAssertEqual(PlatformWalk.extraMeters(at: LatLon(lat: 50.2, lon: 8.7), track: "11", platforms: platforms), 0, "another station")
    }

    func testCountsInTheChange() {
        let store = StationPlatforms()
        store.store(platforms, near: station)
        XCTAssertEqual(store.platforms(near: station)?.count, 3)
        let walk = TransferWalk(plannedSeconds: 120)
        XCTAssertEqual(walk.platformMeters, 0)
        let longer = TransferWalk(incoming: leg(track: "101", mode: "SUBURBAN", at: station, arriving: true), walks: [],
                                  outgoing: leg(track: "11", mode: "HIGHSPEED_RAIL", at: station, arriving: false),
                                  platformMeters: PlatformWalk.extraMeters(at: station, track: "11", platforms: platforms))
        XCTAssertGreaterThan(longer.plannedSeconds, 100)
    }

    private func leg(track: String, mode: String, at p: LatLon, arriving: Bool) -> Leg {
        let place = "{\"name\":\"Frankfurt (Main) Hauptbahnhof\",\"lat\":\(p.lat),\"lon\":\(p.lon),\"track\":\"\(track)\"}"
        let t = DateParsing.format(Date(timeIntervalSince1970: 1_791_360_000))
        let json = """
        {"mode":"\(mode)","from":\(place),"to":\(place),"duration":600,"startTime":"\(t)","endTime":"\(t)",
         "scheduledStartTime":"\(t)","scheduledEndTime":"\(t)","realTime":false,"legGeometry":{"points":"","precision":6,"length":0}}
        """
        return try! TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }
}

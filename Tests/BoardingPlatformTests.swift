// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// Publit#289: front, middle and back of the train are measured on the platform from OpenStreetMap, because the
/// feed's stop point is often at one end of it. Recorded rides and platforms of stations from the reports.
final class BoardingPlatformTests: XCTestCase {
    private struct Recorded: Decodable {
        struct Case: Decodable { let name: String; let expected: ExitAdvice.Part?; let legs: [Leg] }
        let cases: [Case]
    }

    /// The recorded cases with their platforms, read by the app's own Overpass parser.
    private func recorded() throws -> [(Recorded.Case, [StationPlatform])] {
        let data = try Fixtures.data("boarding_platforms")
        let cases = try TransitousClient.makeDecoder().decode(Recorded.self, from: data).cases
        let raw = try XCTUnwrap((JSONSerialization.jsonObject(with: data) as? [String: Any])?["cases"] as? [[String: Any]])
        return try zip(cases, raw).map { c, r in
            (c, try StationPlatforms.parse(JSONSerialization.data(withJSONObject: XCTUnwrap(r["platforms"]))))
        }
    }

    private func exits() -> StationExits { StationExits(defaults: UserDefaults(suiteName: "BoardingPlatformTests-\(UUID().uuidString)")!) }

    func testRecordedStationsGetThePartTheirPlatformShows() throws {
        let all = try recorded()
        XCTAssertEqual(all.count, 9)
        for (c, platforms) in all {
            let a = ExitAdvice.forRide(0, in: c.legs, exits: exits(), platforms: { PlatformWalk.outlines(at: $0, in: platforms) })
            XCTAssertEqual(a?.part, c.expected, c.name)
        }
    }

    func testATrainWithoutAKnownPlatformGetsNoPart() throws {
        for (c, _) in try recorded() {
            XCTAssertNil(ExitAdvice.forRide(0, in: c.legs, exits: exits(), platforms: { _ in [] })?.part, c.name)
        }
    }

    func testStairsBesideThePlatformAreNotItsStairs() throws {
        let (c, platforms) = try XCTUnwrap(try recorded().first { $0.0.name == "ber_rb24" })
        let stairs = try XCTUnwrap(ExitAdvice.leavesPlatform(WalkRoute(leg: c.legs[1], exits: exits())))
        let own = PlatformWalk.outlines(at: c.legs[0].to, in: platforms)
        XCTAssertFalse(own.isEmpty)
        XCTAssertGreaterThan(try XCTUnwrap(own.compactMap { $0.aside(stairs) }.max()), ExitAdvice.maxStairsAside)
        // Nor are stairs of a walk that starts on another floor than the platform (-1 there, the walk on 0).
        XCTAssertEqual(c.legs[1].steps?.first?.fromLevel, 0)
        let krems = try XCTUnwrap(try recorded().first { $0.0.name == "krems" })
        func part(_ level: Double?) -> ExitAdvice.Part? {
            ExitAdvice.forRide(0, in: krems.0.legs, exits: exits(), platforms: { place in
                PlatformWalk.outlines(at: place, in: krems.1).map { PlatformOutline(ends: $0.ends, level: level) }
            })?.part
        }
        XCTAssertEqual(part(krems.0.legs[1].steps?.first?.fromLevel), .middle)
        XCTAssertNil(part(-3))
    }

    // MARK: Made-up station: the train drives north, the stop point is at the platform's south end.

    private let stop = LatLon(lat: 50, lon: 10)
    private func at(_ north: Double, _ east: Double = 0) -> LatLon {
        LatLon(lat: stop.lat + north / 110_540, lon: stop.lon + east / (111_320 * cos(stop.lat * .pi / 180)))
    }
    private func platform(_ refs: [String], _ from: Double, _ to: Double, east: Double = 3, edge: Bool? = nil) -> StationPlatform {
        StationPlatform(refs: refs, coordinate: at((from + to) / 2, east), ends: [at(from, east), at(to, east)], isEdge: edge)
    }
    private func leg(_ mode: String, from: LatLon, to: LatLon, track: String? = nil, fromTrack: String? = nil) throws -> Leg {
        func place(_ p: LatLon, _ track: String?) -> String {
            "{\"name\":\"S\",\"lat\":\(p.lat),\"lon\":\(p.lon)" + (track.map { ",\"track\":\"\($0)\"" } ?? "") + "}"
        }
        let t = DateParsing.format(Date(timeIntervalSince1970: 1_798_900_000))
        let shape = EncodedPolyline(coordinates: [from, to], precision: 6)
        let points = String(decoding: try JSONEncoder().encode(shape.points), as: UTF8.self)
        let json = """
        {"mode":"\(mode)","from":\(place(from, fromTrack)),"to":\(place(to, track)),"duration":600,"startTime":"\(t)","endTime":"\(t)",
         "scheduledStartTime":"\(t)","scheduledEndTime":"\(t)","realTime":false,"legGeometry":{"points":\(points),"precision":6,"length":2}}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }
    private func outlines(_ track: String?, _ platforms: [StationPlatform]) throws -> [PlatformOutline] {
        PlatformWalk.outlines(at: try leg("REGIONAL_RAIL", from: at(-900), to: stop, track: track).to, in: platforms)
    }

    func testThePartIsMeasuredFromTheMiddleOfThePlatform() throws {
        let ride = try leg("REGIONAL_RAIL", from: at(-900), to: stop, track: "2")
        let own = try outlines("2", [platform(["2"], 0, 300)])
        XCTAssertEqual(ExitAdvice.part(arriving: ride, towards: at(20), platforms: own), .back, "ahead of the stop point, at the back of the train")
        XCTAssertEqual(ExitAdvice.part(arriving: ride, towards: at(150), platforms: own), .middle)
        XCTAssertEqual(ExitAdvice.part(arriving: ride, towards: at(280), platforms: own), .front)
        XCTAssertNil(ExitAdvice.part(arriving: ride, towards: at(215), platforms: own), "between middle and front")
        XCTAssertNil(ExitAdvice.part(arriving: ride, towards: at(20)), "no platform known")
        let metro = try leg("SUBWAY", from: at(-900), to: stop)
        XCTAssertEqual(ExitAdvice.part(arriving: metro, towards: at(60)), .front, "a metro fills its platform")
    }

    func testThePlatformOfTheTrack() throws {
        let station = [platform(["1"], -20, 200, east: -8), platform(["2A"], 0, 150), platform(["2B"], 150, 300), platform([], -10, 90, east: 2)]
        XCTAssertEqual(try outlines("2", station), [PlatformOutline(ends: [at(0, 3), at(150, 3), at(150, 3), at(300, 3)])], "both sections")
        XCTAssertEqual(try outlines("2a", station), [PlatformOutline(ends: [at(0, 3), at(150, 3)])], "its own section")
        XCTAssertEqual(try outlines("2 A-B", station), [], "sections nobody can place")
        XCTAssertEqual(try outlines("7", station), [PlatformOutline(ends: [at(-10, 2), at(90, 2)])], "signed with other tracks: not its platform")
        XCTAssertEqual(try outlines(nil, station).count, 3, "no track: everything beside the stop, sections of a track together")
        XCTAssertEqual(try outlines("1", [platform(["1"], 0, 200, east: 90)]), [], "another station's track 1")
        XCTAssertEqual(try outlines("1", [platform(["1", "2"], -50, 250), platform(["1"], 0, 200, edge: true)]),
                       [PlatformOutline(ends: [at(0, 3), at(200, 3)])], "the edge of the track is more exact")
    }

    func testWithoutATrackOnlyWhatHoldsForEveryPlatformIsSaid() throws {
        let ride = try leg("REGIONAL_RAIL", from: at(-900), to: stop)
        let both = try outlines(nil, [platform(["1"], 0, 300, east: -5), platform(["2"], -300, 0, east: 5)])
        XCTAssertNil(ExitAdvice.part(arriving: ride, towards: at(0, 20), platforms: both), "back on one, front on the other")
        XCTAssertEqual(ExitAdvice.part(arriving: ride, towards: at(310), platforms: both), .front)
        let across = PlatformOutline(ends: [at(0, -100), at(0, 100)])
        XCTAssertNil(ExitAdvice.part(arriving: ride, towards: at(60), platforms: [across]), "a platform across the line is not this train's")
        XCTAssertNil(ExitAdvice.part(arriving: ride, towards: at(60), platforms: [PlatformOutline(ends: [at(0), at(30)])]), "a fragment")
    }

    func testAChangeWithoutStairsAimsAtTheMiddleOfTheNextPlatform() throws {
        let ride = try leg("REGIONAL_RAIL", from: at(-900), to: stop, track: "2")
        let next = try leg("REGIONAL_RAIL", from: at(0, 10), to: at(900, 10), fromTrack: "3")
        func part(_ third: StationPlatform?) -> ExitAdvice.Part? {
            let known = [platform(["2"], 0, 300)] + [third].compactMap { $0 }
            return ExitAdvice.forRide(0, in: [ride, next], exits: exits(), platforms: { PlatformWalk.outlines(at: $0, in: known) })?.part
        }
        XCTAssertNil(part(platform(["3"], 0, 300, east: 10)), "across the platform: every door is as good")
        XCTAssertEqual(part(platform(["3"], 260, 360, east: 10)), nil, "60 m off the stop point: not its platform")
        XCTAssertEqual(part(platform(["3"], -50, 60, east: 10)), .back)
        XCTAssertNil(part(nil), "where the next train stands is not known")
    }

    // MARK: Overpass

    func testOutlinesFromOverpass() throws {
        let json = #"""
        {"elements":[
         {"type":"way","id":1,"bounds":{"minlat":50.0,"minlon":10.0,"maxlat":50.002,"maxlon":10.0002},"tags":{"railway":"platform_edge","ref":"2A"},
          "geometry":[{"lat":50.0,"lon":10.0},{"lat":50.001,"lon":10.0001},{"lat":50.002,"lon":10.0002}]},
         {"type":"relation","id":2,"bounds":{"minlat":50.0,"minlon":10.0,"maxlat":50.004,"maxlon":10.0},"tags":{"railway":"platform"},
          "members":[{"type":"way","ref":3,"role":"outer","geometry":[{"lat":50.0,"lon":10.0},null,{"lat":50.004,"lon":10.0}]}]},
         {"type":"node","id":4,"lat":50.0,"lon":10.0,"tags":{"public_transport":"platform","ref":"5"}},
         {"type":"node","id":5,"lat":50.0,"lon":10.0,"tags":{"public_transport":"platform"}}]}
        """#
        let p = try StationPlatforms.parse(Data(json.utf8))
        XCTAssertEqual(p.count, 3, "a point without tracks says nothing")
        XCTAssertEqual(p[0].coordinate.lat, 50.001, accuracy: 1e-9, "the middle of its bounds, as before")
        XCTAssertEqual(p[0].ends, [LatLon(lat: 50, lon: 10), LatLon(lat: 50.002, lon: 10.0002)])
        XCTAssertEqual(p[0].isEdge, true)
        XCTAssertEqual(p[1].ends, [LatLon(lat: 50, lon: 10), LatLon(lat: 50.004, lon: 10)])
        XCTAssertNil(p[2].ends)
        XCTAssertNil(PlatformWalk.platform(track: "2A", near: stop, in: p), "edges do not change the way counted at a change (#427)")
        let query = StationPlatforms.query(around: stop)
        XCTAssertTrue(query.contains("platform(_edge)?") && query.hasSuffix("out geom;"), query)
    }

    func testPlatformsAreLookedUpWhereAHintNeedsThem() throws {
        let krems = try XCTUnwrap(try recorded().first { $0.0.name == "krems" }).0
        XCTAssertEqual(StationPlatforms.wanted(krems.legs, exits: exits()), [krems.legs[0].to.coordinate], "stairs after the train")
        let metro = try leg("SUBWAY", from: at(-900), to: stop)
        XCTAssertEqual(StationPlatforms.wanted([metro, krems.legs[1]], exits: exits()), [], "a metro does without")
        XCTAssertEqual(StationPlatforms.wanted([krems.legs[0]], exits: exits()), [], "the walk is missing: no hint")
        let store = StationPlatforms()
        store.store([platform(["2"], 0, 300)], near: at(150))
        XCTAssertEqual(store.platforms(around: stop)?.count, 1, "looked up for another point of the station")
        XCTAssertNil(store.platforms(around: at(900)))
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// Where to ride in the train, per trip ("Board at the front").
final class ExitAdviceTests: XCTestCase {
    private func munich() throws -> Itinerary {
        let res = try TransitousClient.makeDecoder().decode(PlanResponse.self, from: Fixtures.data("plan_walk_steps"))
        return try XCTUnwrap(res.itineraries.first)
    }

    private func defaults() -> UserDefaults {
        let name = "ExitAdviceTests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    /// `metres` from `p` towards `bearing` (flat earth, fine at station scale).
    private func offset(_ p: LatLon, metres: Double, bearing: Double) -> LatLon {
        let r = bearing * .pi / 180
        return LatLon(lat: p.lat + metres * cos(r) / 110_540,
                      lon: p.lon + metres * sin(r) / (111_320 * cos(p.lat * .pi / 180)))
    }

    private func heading(_ ride: Leg) throws -> Double {
        let path = ride.legGeometry.coordinates
        let length = PathGeometry.length(path)
        let before = try XCTUnwrap(PathGeometry.point(at: max(0, length - 120), on: path))
        return PathGeometry.bearing(before, try XCTUnwrap(path.last))
    }

    func testAChangeAimsAtTheNextTrainTheLastRideAtTheWayOut() throws {
        let it = try munich()
        let advice = ExitAdvice.all(it.legs, exits: StationExits(defaults: defaults()))
        XCTAssertEqual(Set(advice.keys), [1, 3], "only the rides")
        let change = try XCTUnwrap(advice[1])
        XCTAssertTrue(change.forChange)
        XCTAssertNotNil(change.part, "the walk to the next platform says which end of the train")
        XCTAssertEqual(change.reason, "Closest to your next train")
        let out = try XCTUnwrap(advice[3])
        XCTAssertFalse(out.forChange)
        XCTAssertEqual(out.reason, "Closest to the way out")
        XCTAssertNotNil(out.boardText)
    }

    func testPartOfTheTrainAlongTheDirectionOfTravel() throws {
        let ride = try munich().legs[3]
        let h = try heading(ride)
        let stop = ride.to.coordinate
        XCTAssertEqual(ExitAdvice.part(arriving: ride, towards: offset(stop, metres: 60, bearing: h)), .front)
        XCTAssertEqual(ExitAdvice.part(arriving: ride, towards: offset(stop, metres: 60, bearing: h + 180)), .back)
        XCTAssertEqual(ExitAdvice.part(arriving: ride, towards: offset(stop, metres: 40, bearing: h + 90)), .middle, "stairs beside the middle")
        XCTAssertNil(ExitAdvice.part(arriving: ride, towards: offset(stop, metres: 5, bearing: h)), "right where it stops")
        XCTAssertNil(ExitAdvice.part(arriving: ride, towards: offset(stop, metres: 30, bearing: h + 45)), "neither end nor middle")
        XCTAssertNil(ExitAdvice.part(arriving: ride, towards: offset(stop, metres: 900, bearing: h)), "another station")
    }

    /// Some rail shapes (NS) run on past the stop and jump back to it: front and back must not turn around (Publit#289).
    func testAShapeThatRunsOnPastTheStopKeepsFrontAndBack() throws {
        var ride = try munich().legs[3]
        let h = try heading(ride)
        let stop = ride.to.coordinate
        var path = ride.legGeometry.coordinates
        path.removeLast()
        path.append(offset(stop, metres: 15, bearing: h + 90))
        path.append(offset(stop, metres: 90, bearing: h))
        path.append(stop)
        ride.legGeometry = EncodedPolyline(coordinates: path, precision: ride.legGeometry.precision)
        XCTAssertEqual(ExitAdvice.part(arriving: ride, towards: offset(stop, metres: 60, bearing: h)), .front)
        XCTAssertEqual(ExitAdvice.part(arriving: ride, towards: offset(stop, metres: 60, bearing: h + 180)), .back)
        let pass = try XCTUnwrap(PathGeometry.firstPass(stop, on: path))
        XCTAssertLessThan(pass, PathGeometry.length(path) - 100, "the first pass, not the jump back")
    }

    func testTheWatchGetsTheAdviceWithoutTheDirections() throws {
        let it = try munich()
        let exits = StationExits(defaults: defaults())
        let phone = ExitAdvice.all(it.legs, exits: exits)
        let slim = it.forWatch()
        XCTAssertNil(slim.legs[4].steps)
        XCTAssertEqual(slim.legs[1].exitAdvice, phone[1])
        XCTAssertEqual(ExitAdvice.forRide(3, in: slim.legs, exits: exits), phone[3])
        XCTAssertNil(slim.legs[0].exitAdvice, "walks carry none")
        // Through the watch's codec and back.
        let data = try JSONFile<Leg>.encoder.encode(slim.legs[3])
        XCTAssertEqual(try TransitousClient.makeDecoder().decode(Leg.self, from: data).exitAdvice, phone[3])
    }

    func testBusesAndTramsGetNone() throws {
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixtures.data("plan_walk_steps")) as? [String: Any])
        var its = try XCTUnwrap(root["itineraries"] as? [[String: Any]])
        var legs = try XCTUnwrap(its[0]["legs"] as? [[String: Any]])
        for i in legs.indices where legs[i]["mode"] as? String == "SUBWAY" { legs[i]["mode"] = "TRAM" }
        its[0]["legs"] = legs
        root["itineraries"] = its
        let it = try XCTUnwrap(TransitousClient.makeDecoder().decode(PlanResponse.self, from: JSONSerialization.data(withJSONObject: root)).itineraries.first)
        XCTAssertTrue(ExitAdvice.all(it.legs, exits: StationExits(defaults: defaults())).isEmpty)
    }

    func testNotRightIsRememberedForStationLineAndDirectionOnThisDevice() throws {
        let it = try munich()
        let store = defaults()
        let exits = StationExits(defaults: store)
        let said = try XCTUnwrap(ExitAdvice.forRide(1, in: it.legs, exits: exits)?.part)
        let right: ExitAdvice.Part = said == .back ? .front : .back
        ExitAdvice.correct(1, in: it.legs, to: right, exits: exits)
        // Shown from now on, also by another instance (next launch), and only for this ride.
        let a = try XCTUnwrap(ExitAdvice.forRide(1, in: it.legs, exits: StationExits(defaults: store)))
        XCTAssertEqual(a.part, right)
        XCTAssertTrue(a.partSaved)
        XCTAssertTrue(a.forChange)
        XCTAssertFalse(ExitAdvice.forRide(3, in: it.legs, exits: exits)?.partSaved ?? false)
        XCTAssertEqual(ExitAdvice.forRide(1, in: it.legs, exits: exits, corrected: false)?.part, said)
        // Going back to Publit's suggestion forgets it.
        ExitAdvice.correct(1, in: it.legs, to: nil, exits: exits)
        XCTAssertEqual(ExitAdvice.forRide(1, in: it.legs, exits: exits)?.partSaved, false)
    }

    func testTheRouteListShowsThePartForTheFirstChange() throws {
        let it = try munich()
        let exits = StationExits(defaults: defaults())
        XCTAssertEqual(ExitAdvice.firstChange(it.legs, exits: exits), ExitAdvice.forRide(1, in: it.legs, exits: exits))
        XCTAssertNil(ExitAdvice.firstChange(Array(it.legs.prefix(2)), exits: exits), "no change, nothing to say")
    }

    func testOlderAdviceFromThePhoneStillDecodes() throws {
        let old = try JSONDecoder().decode(ExitAdvice.self, from: Data(#"{"part":"back","doorSaved":false,"forChange":true}"#.utf8))
        XCTAssertEqual(old, ExitAdvice(part: .back, forChange: true))
    }
}

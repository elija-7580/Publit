// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// "I'm already on board": the runs passing where you are, likeliest first. Before 15.12.2026 only vehicles whose
/// timetable spot was within 400 m counted, so a train a minute late (no live times, Austria) was never offered.
final class AboardTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let here = LatLon(lat: 48.1500, lon: 11.5800)

    /// A segment going north through `lon` from 48.14 to 48.16 (`here` halfway), by the timetable from `dep` to
    /// `arr` minutes after `t0`. `shape: false` leaves the polyline out (a straight hop from stop to stop).
    private func segment(_ trip: String, dep: Double, arr: Double, lon: Double = 11.5800, realTime: Bool = false,
                         line: String = "S50", to: String = "After", mode: String = "SUBURBAN",
                         from: Double = 48.14, until: Double = 48.16, shape: Bool = true) throws -> TripSegment {
        func iso(_ m: Double) -> String { DateParsing.format(t0.addingTimeInterval(m * 60)) }
        // A polyline may hold a backslash, which JSON needs escaped.
        let poly = shape ? Polyline.encode([LatLon(lat: from, lon: lon), LatLon(lat: until, lon: lon)], precision: 5)
            .replacingOccurrences(of: "\\", with: "\\\\") : ""
        let json = """
        {"trips":[{"tripId":"\(trip)","displayName":"\(line)","routeShortName":"\(line)"}],"mode":"\(mode)","distance":2200,
         "from":{"name":"Before","stopId":"at:before","lat":\(from),"lon":\(lon)},"to":{"name":"\(to)","lat":\(until),"lon":\(lon)},
         "departure":"\(iso(dep))","arrival":"\(iso(arr))","scheduledDeparture":"\(iso(dep))",
         "scheduledArrival":"\(iso(arr))","realTime":\(realTime),"polyline":"\(poly)"}
        """
        return try TransitousClient.makeDecoder().decode(TripSegment.self, from: Data(json.utf8))
    }

    func testLateTrainIsStillOffered() throws {
        // Due here 2 minutes ago by the timetable, no live times: before, it was a kilometre behind its drawn spot.
        let list = Aboard.candidates(try [segment("late", dep: -3, arr: -1)], here: here, now: t0)
        XCTAssertEqual(list.map(\.id), ["late"])
        XCTAssertEqual(list[0].late, 120, accuracy: 5)
        XCTAssertEqual(list[0].scheduledHere.timeIntervalSince(t0), -120, accuracy: 5)
        XCTAssertEqual(list[0].vehicle.nextStop, "After")
        XCTAssertEqual(list[0].vehicle.name, "S50")
        XCTAssertEqual(list[0].ride.stopName, "Before")
        XCTAssertEqual(list[0].ride.stopId, "at:before")
        XCTAssertEqual(list[0].ride.scheduled, t0.addingTimeInterval(-180))
    }

    func testDueNowFirstThenSlightlyEarlyThenLate() throws {
        let segments = try [
            segment("late", dep: -10, arr: -8),       // due 9 min ago
            segment("due-now", dep: -1, arr: 1),
            segment("not-yet", dep: 2.5, arr: 4.5),   // due in 3.5 min
        ]
        XCTAssertEqual(Aboard.candidates(segments, here: here, now: t0).map(\.id), ["due-now", "not-yet", "late"])
    }

    func testRunsThatCannotBeYoursAreLeftOut() throws {
        let segments = try [
            segment("long-gone", dep: -50, arr: -48),
            segment("far-off", dep: 8, arr: 10),
            segment("elsewhere", dep: -1, arr: 1, lon: 11.6100),
            segment("plane", dep: -1, arr: 1, mode: "AIRPLANE"),
            segment("live-gone", dep: -20, arr: -18, realTime: true),
            // A straight hop of 11 km past you: not the route.
            segment("straight", dep: -1, arr: 1, from: 48.10, until: 48.20, shape: false),
            segment("mine", dep: -1, arr: 1),
        ]
        XCTAssertEqual(Aboard.candidates(segments, here: here, now: t0).map(\.id), ["mine"])
    }

    func testCourseLeavesOutTheOtherDirection() throws {
        let north = try [segment("north", dep: -1, arr: 1)]
        XCTAssertEqual(Aboard.candidates(north, here: here, now: t0, course: 10).map(\.id), ["north"])
        XCTAssertTrue(Aboard.candidates(north, here: here, now: t0, course: 185).isEmpty)
        XCTAssertEqual(Aboard.angle(350, 10), 20, accuracy: 1e-9)
    }

    func testReachGrowsWithPoorGps() throws {
        XCTAssertEqual(Aboard.reach(accuracy: 10), 150)
        XCTAssertEqual(Aboard.reach(accuracy: 200), 300)
        XCTAssertEqual(Aboard.reach(accuracy: 2000), 400)
        // 250 m off the line: only with poor GPS.
        let off = try [segment("mine", dep: -1, arr: 1, lon: 11.5834)]
        XCTAssertTrue(Aboard.candidates(off, here: here, now: t0, reach: Aboard.reach(accuracy: 10)).isEmpty)
        XCTAssertEqual(Aboard.candidates(off, here: here, now: t0, reach: Aboard.reach(accuracy: 200)).count, 1)
    }

    func testAtMostTwoRunsOfALineAndTenRows() throws {
        let same = try (0..<4).map { try segment("s\($0)", dep: -Double($0) - 1, arr: -Double($0) + 1) }
        XCTAssertEqual(Aboard.shown(Aboard.candidates(same, here: here, now: t0)).map(\.id), ["s0", "s1"])
        let lines = try (0..<14).map { try segment("l\($0)", dep: -1, arr: 1, line: "L\($0)") }
        XCTAssertEqual(Aboard.shown(Aboard.candidates(lines, here: here, now: t0)).count, Aboard.maxShown)
    }

    func testFoundDelayMakesTheLateRunTheLikeliest() throws {
        let segments = try [segment("late", dep: -10, arr: -8), segment("other", dep: -1.5, arr: 0.5, line: "S60")]
        let late = try XCTUnwrap(Aboard.candidates(segments, here: here, now: t0).first { $0.id == "late" })
        // The extra source says it left the stop before 9 minutes late.
        let known = try XCTUnwrap(Aboard.known(late, LiveFix(departure: t0.addingTimeInterval(-60), source: "ÖBB")))
        XCTAssertEqual(known.source, "ÖBB")
        let list = Aboard.candidates(segments, here: here, now: t0, known: ["late": known])
        XCTAssertEqual(list.map(\.id), ["late", "other"])
        XCTAssertEqual(list[0].vehicle.delayMinutes, 9)
        XCTAssertTrue(list[0].vehicle.realTime)
        XCTAssertNil(Aboard.estimated(list[0]))
        // A source without a time adds nothing.
        XCTAssertNil(Aboard.known(late, LiveFix(cancelled: true, source: "ÖBB")))
    }

    func testBoardingLookupKeepsPlatformChangeAndCancellation() throws {
        let runs = Aboard.candidates(try [segment("late", dep: -3, arr: -1)], here: here, now: t0)
        let fix = LiveFix(departure: t0, cancelled: true, track: "4", plannedTrack: "11", source: "ÖBB")
        let known = try XCTUnwrap(Aboard.known(try XCTUnwrap(runs.first), fix))
        XCTAssertEqual(known.track, "4")
        XCTAssertEqual(known.scheduledTrack, "11")
        XCTAssertTrue(known.cancelled)
    }

    func testPickingALateRunEstimatesItsDelay() throws {
        let list = Aboard.candidates(try [segment("late", dep: -10, arr: -8), segment("now", dep: -1, arr: 1, line: "S60")],
                                     here: here, now: t0)
        let late = try XCTUnwrap(list.first { $0.id == "late" })
        let k = try XCTUnwrap(Aboard.estimated(late))
        XCTAssertEqual(k.stopName, "Before")
        XCTAssertEqual(k.scheduled, t0.addingTimeInterval(-600))
        XCTAssertEqual(k.expected, t0.addingTimeInterval(-60))
        XCTAssertNil(Aboard.estimated(try XCTUnwrap(list.first { $0.id == "now" })))
    }

    func testBoxIsWiderInLongitude() {
        let box = Aboard.box(around: here, meters: 600)
        XCTAssertEqual(box.max.lat - here.lat, 600 / 111_000, accuracy: 1e-9)
        XCTAssertGreaterThan(box.max.lon - here.lon, box.max.lat - here.lat)
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Wish #34 (publit.eu/wuensche): the route list shows when the first ride itself leaves, not only
/// when to start walking.
final class RideDepartureTests: XCTestCase {
    private let t0 = 1_791_360_000.0   // Wednesday 7 Oct 2026, 10:00 in Vienna
    private let tz = "Europe/Vienna"

    private func time(_ minutes: Int) -> Date { Date(timeIntervalSince1970: t0 + Double(minutes) * 60) }

    private func leg(_ mode: String, _ from: String, _ to: String, start: Int, end: Int, delay: Int = 0,
                     realTime: Bool = false, track: String? = nil, cancelled: Bool = false) throws -> Leg {
        func iso(_ m: Int) -> String { DateParsing.format(time(m)) }
        let trackJSON = track.map { ",\"track\":\"\($0)\"" } ?? ""
        func place(_ name: String, _ extra: String = "") -> String {
            "{\"name\":\"\(name)\",\"stopId\":\"\(name)\",\"lat\":48.1,\"lon\":11.5,\"tz\":\"\(tz)\"\(extra)}"
        }
        let json = """
        {"mode":"\(mode)","from":\(place(from, mode == "WALK" ? "" : trackJSON)),"to":\(place(to)),
         "duration":\((end - start) * 60),"startTime":"\(iso(start + delay))","endTime":"\(iso(end + delay))",
         "scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))","realTime":\(realTime),
         "cancelled":\(cancelled),"tripId":"\(mode)-\(from)-\(start)","legGeometry":{"points":"","precision":6,"length":0}}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    private func route(_ legs: [Leg]) -> Itinerary {
        Itinerary(id: "r", duration: Int(legs[legs.count - 1].endTime.timeIntervalSince(legs[0].startTime)),
                  startTime: legs[0].startTime, endTime: legs[legs.count - 1].endTime,
                  transfers: max(0, legs.filter(\.isTransit).count - 1), legs: legs)
    }

    /// Walk 6 min to Marienplatz, then the S-Bahn from platform 2.
    private func walkThenRide(walk: Int = 6, delay: Int = 0, realTime: Bool = false, cancelled: Bool = false) throws -> Itinerary {
        route([try leg("WALK", "Home", "Marienplatz", start: 0, end: walk),
               try leg("SUBURBAN", "Marienplatz", "Pasing", start: walk + 2, end: walk + 20, delay: delay,
                       realTime: realTime, track: "2", cancelled: cancelled)])
    }

    func testShowsTheRideDepartureAfterAWalk() throws {
        let departure = try XCTUnwrap(RideDeparture.make(walkThenRide()))
        XCTAssertEqual(departure.time, Fmt.time(time(8), tz: tz))
        XCTAssertEqual(departure.scheduledTime, departure.time)
        XCTAssertFalse(departure.isLive)
        XCTAssertNil(departure.delayMark)
        XCTAssertEqual(departure.spoken, L10n.f("Departs at %@", Fmt.time(time(8), tz: tz)))
    }

    func testNothingWithoutAWalkWorthSaying() throws {
        // A minute across the platform: the route's start is the departure.
        XCTAssertNil(RideDeparture.make(try walkThenRide(walk: 1)))
        // Starting with the ride (on board, or at the stop).
        let ride = route([try leg("BUS", "A", "B", start: 0, end: 10)])
        XCTAssertNil(RideDeparture.make(ride))
        // Walk only.
        XCTAssertNil(RideDeparture.make(route([try leg("WALK", "A", "B", start: 0, end: 20)])))
        XCTAssertNil(RideDeparture.boardingSpoken(route([try leg("WALK", "A", "B", start: 0, end: 20)])))
        // Exactly two minutes counts.
        XCTAssertNotNil(RideDeparture.make(try walkThenRide(walk: 2)))
    }

    func testLiveDelayShowsTheExpectedTimeAndAMark() throws {
        let departure = try XCTUnwrap(RideDeparture.make(walkThenRide(delay: 3, realTime: true)))
        XCTAssertEqual(departure.time, Fmt.time(time(11), tz: tz))
        XCTAssertEqual(departure.scheduledTime, Fmt.time(time(8), tz: tz))
        XCTAssertTrue(departure.isLive)
        XCTAssertEqual(departure.delayMinutes, 3)
        XCTAssertEqual(departure.delayMark, "+3")
        XCTAssertEqual(departure.spoken, [L10n.f("Departs at %@", Fmt.time(time(11), tz: tz)),
                                          L10n.f("live, %lld minutes late", 3)].joined(separator: ", "))
    }

    func testOnTimeLiveAndEarlyAreNotLate() throws {
        let onTime = try XCTUnwrap(RideDeparture.make(walkThenRide(realTime: true)))
        XCTAssertTrue(onTime.isLive)
        XCTAssertNil(onTime.delayMark)
        XCTAssertTrue(onTime.spoken.hasSuffix(L10n.t("live, on time")))
        let early = try XCTUnwrap(RideDeparture.make(walkThenRide(delay: -1, realTime: true)))
        XCTAssertEqual(early.delayMinutes, 0)
        XCTAssertNil(early.delayMark)
    }

    func testOfflineDoesNotClaimLive() throws {
        let departure = try XCTUnwrap(RideDeparture.make(walkThenRide(delay: 3, realTime: true), live: false))
        XCTAssertFalse(departure.isLive)
        XCTAssertEqual(departure.delayMinutes, 0)
        XCTAssertEqual(departure.spoken, L10n.f("Departs at %@", departure.time))
    }

    func testCancelledRide() throws {
        let departure = try XCTUnwrap(RideDeparture.make(walkThenRide(delay: 3, realTime: true, cancelled: true)))
        XCTAssertTrue(departure.isCancelled)
        XCTAssertNil(departure.delayMark)
        XCTAssertEqual(departure.spoken, [L10n.f("Departs at %@", departure.time), L10n.t("cancelled")].joined(separator: ", "))
    }

    func testVoiceOverReadsTheWholeBoardingFact() throws {
        let spoken = try XCTUnwrap(RideDeparture.boardingSpoken(walkThenRide(realTime: true)))
        XCTAssertEqual(spoken, [L10n.f("Walk to %@", "Marienplatz"), L10n.f("platform %@", "2"),
                                Fmt.duration(seconds: 6 * 60), L10n.f("Departs at %@", Fmt.time(time(8), tz: tz)),
                                L10n.t("live, on time")].joined(separator: ", "))
        // A short walk: boarding there, no departure (it is the route's start time already shown).
        let short = try XCTUnwrap(RideDeparture.boardingSpoken(walkThenRide(walk: 1)))
        XCTAssertEqual(short, [L10n.f("Board at %@", "Marienplatz"), L10n.f("platform %@", "2")].joined(separator: ", "))
    }
}

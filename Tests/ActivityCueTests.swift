// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// The Live Activity's countdown moves on to the next time it carries when the app does not update it.
final class ActivityCueTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    func at(_ min: Double) -> Date { t0.addingTimeInterval(min * 60) }

    func testLeaveThenDepartureThenArrival() {
        // Leave at +5, the bus leaves at +12, the trip ends at +40.
        func pick(_ now: Double) -> (ActivityCue, Date)? {
            ActivityCue.pick(phase: "beforeLeaving", nextEvent: at(5), legTime: at(12), boarding: true,
                             arrival: at(40), now: at(now)).map { ($0.cue, $0.at) }
        }
        XCTAssertEqual(pick(0)?.0, .leave)
        XCTAssertEqual(pick(0)?.1, at(5))
        // Not updated after leaving: no longer stuck at 0:00, counts to the departure.
        XCTAssertEqual(pick(6)?.0, .departs)
        XCTAssertEqual(pick(6)?.1, at(12))
        XCTAssertEqual(pick(13)?.0, .arrive)
        XCTAssertEqual(pick(13)?.1, at(40))
        XCTAssertNil(pick(41))
    }

    func testRidingCountsToGetOffThenArrival() {
        let c = ActivityCue.pick(phase: "riding", nextEvent: at(8), legTime: at(8), boarding: false, arrival: at(20), now: at(1))
        XCTAssertEqual(c?.cue, .getOff)
        let later = ActivityCue.pick(phase: "riding", nextEvent: at(8), legTime: at(8), boarding: false, arrival: at(20), now: at(9))
        XCTAssertEqual(later?.cue, .arrive)
    }

    func testWalkToDestinationSaysArrive() {
        let c = ActivityCue.pick(phase: "walking", nextEvent: at(10), legTime: nil, boarding: false, arrival: at(10), now: at(2))
        XCTAssertEqual(c?.cue, .arrive)
        XCTAssertNil(ActivityCue.pick(phase: "arrived", nextEvent: at(10), legTime: nil, boarding: false, arrival: at(10), now: at(2)))
    }

    func testStaleDateFollowsTheNextTime() {
        XCTAssertEqual(ActivityCue.staleDate(nextEvent: at(5), legTime: at(12), arrival: at(40), now: at(0)),
                       at(5).addingTimeInterval(20))
        XCTAssertEqual(ActivityCue.staleDate(nextEvent: at(5), legTime: at(12), arrival: at(40), now: at(6)),
                       at(12).addingTimeInterval(20))
        XCTAssertNil(ActivityCue.staleDate(nextEvent: at(5), legTime: nil, arrival: at(10), now: at(11)))
    }

    func testCancelledActivityDoesNotShowAScheduledArrivalInTheIsland() {
        XCTAssertEqual(ActivityCue.display(phase: "cancelled", nextEvent: at(1), legTime: nil, boarding: false,
                                           arrival: at(10), stopsLeft: nil, now: at(0)), .cancelled)
    }

    #if canImport(ActivityKit)
    func testActivityLinksPreserveTheEntireSavedTripID() {
        let id = "route/part%2F2?#"
        let attributes = TripActivityAttributes(tripId: id, title: "Work", hasTicket: true)
        XCTAssertEqual(DeepLink(url: attributes.tripURL), .trip(id))
        XCTAssertEqual(DeepLink(url: attributes.ticketsURL), .tripTickets(id))
    }
    #endif

    func testStopsLeftExpireWhenTheRideEnds() {
        func value(_ minute: Double) -> ActivityCue.Display {
            ActivityCue.display(phase: "riding", nextEvent: at(5), legTime: at(5), boarding: false,
                                arrival: at(10), stopsLeft: 2, now: at(minute))
        }
        XCTAssertEqual(value(4), .stops(2))
        XCTAssertEqual(value(5), .timer(.arrive, at(10)))
        XCTAssertEqual(value(11), .clock(at(10)))
    }
}

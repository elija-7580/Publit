import XCTest
@testable import Publit

final class SmartRoutingTests: XCTestCase {
    private func leg(_ mode: String, _ from: String, _ to: String, start: Int, end: Int, realTime: Bool = false,
                     trip: String? = nil, cancelled: Bool = false) throws -> Leg {
        let t0 = 1_791_360_000.0
        func iso(_ m: Int) -> String { DateParsing.format(Date(timeIntervalSince1970: t0 + Double(m) * 60)) }
        let tripId = trip ?? "\(mode)-\(from)-\(start)"
        let json = """
        {"mode":"\(mode)","from":{"name":"\(from)","lat":48,"lon":11},"to":{"name":"\(to)","lat":48,"lon":11},
         "duration":\((end - start) * 60),"startTime":"\(iso(start))","endTime":"\(iso(end))",
         "scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))",
         "realTime":\(realTime),"tripId":"\(tripId)","cancelled":\(cancelled),"legGeometry":{"points":"","precision":6,"length":0}}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    /// Subway A → B (arrives 15), walk 2 min to the bus at B, bus leaves `spare` minutes after the walk.
    private func changeTrip(spare: Int, busCancelled: Bool = false, sameTrip: Bool = false) throws -> Itinerary {
        itinerary([try leg("SUBWAY", "A", "B", start: 0, end: 15, trip: sameTrip ? "t" : nil),
                   try leg("WALK", "B", "B", start: 15, end: 17),
                   try leg("BUS", "B", "C", start: 17 + spare, end: 28 + spare, trip: sameTrip ? "t" : nil, cancelled: busCancelled)])
    }

    private func itinerary(_ legs: [Leg]) -> Itinerary {
        Itinerary(id: UUID().uuidString, duration: Int(legs.last!.endTime.timeIntervalSince(legs.first!.startTime)),
                  startTime: legs.first!.startTime, endTime: legs.last!.endTime,
                  transfers: max(0, legs.filter(\.isTransit).count - 1), legs: legs)
    }

    private let w = SmartRouting.Weights()

    func testChangeStateComesFromTheMinutesAndTheLegs() throws {
        func state(_ spare: Int, cancelled: Bool = false) throws -> SmartRouting.ChangeState {
            let c = try XCTUnwrap(SmartRouting.changes(try changeTrip(spare: spare, busCancelled: cancelled), walkModel: .prior, extraSeconds: 0).first)
            return c.state
        }
        XCTAssertEqual(try state(5), .ok)
        XCTAssertEqual(try state(1), .tight)
        XCTAssertEqual(try state(-1), .missed)
        XCTAssertEqual(try state(5, cancelled: true), .cancelled)
    }

    func testThroughRunHasNoMinutesToChange() throws {
        let it = try changeTrip(spare: 5, sameTrip: true)
        let c = try XCTUnwrap(SmartRouting.changes(it, walkModel: .prior, extraSeconds: 0).first)
        XCTAssertEqual(c.source, .throughRun)
        XCTAssertEqual(c.state, .throughRun)
        XCTAssertEqual(c.factText, L10n.t("Stay on board"))
    }

    func testChangeWordsShowTheMinutesOnly() throws {
        let c = try XCTUnwrap(SmartRouting.changes(try changeTrip(spare: 5), walkModel: .prior, extraSeconds: 0).first)
        XCTAssertEqual(c.spareMinutes, 5, accuracy: 0.01)
        // 5 min left after a 2 min walk: 7 min from the arrival to the departure.
        XCTAssertEqual(c.factText, L10n.f("%lld min to change", 7) + " · " + L10n.f("%lld min walk", 2))
        let words = [SmartRouting.ChangeState.ok, .tight, .missed, .cancelled, .throughRun].map {
            SmartRouting.changeText($0, gapMinutes: 1, walkSeconds: 120)
        }
        for w in words { XCTAssertFalse(w.contains("%"), w) }
        XCTAssertEqual(SmartRouting.changeText(.missed, gapMinutes: -1, walkSeconds: 120), L10n.t("Missed: arrives after the next one leaves"))
        XCTAssertEqual(SmartRouting.changeText(.cancelled, gapMinutes: 5, walkSeconds: 0), L10n.t("Cancelled"))
    }

    func testTheRidersExtraMinutesMoveTheState() throws {
        let it = try changeTrip(spare: 5)
        let plain = try XCTUnwrap(SmartRouting.changes(it, walkModel: .prior, extraSeconds: 0).first)
        let extra = try XCTUnwrap(SmartRouting.changes(it, walkModel: .prior, extraSeconds: 300).first)
        XCTAssertEqual(plain.spareMinutes - extra.spareMinutes, 5, accuracy: 0.01)
        XCTAssertEqual(plain.state, .ok)
        XCTAssertEqual(extra.state, .tight)
    }

    func testChangesCarryTheMinutesLeft() throws {
        let it = itinerary([try leg("WALK", "Home", "A", start: 0, end: 5),
                            try leg("SUBWAY", "A", "B", start: 5, end: 15),
                            try leg("WALK", "B", "B", start: 15, end: 17),
                            try leg("BUS", "B", "C", start: 19, end: 30)])
        let changes = SmartRouting.changes(it, walkModel: .prior, extraSeconds: 0)
        XCTAssertEqual(changes.count, 1)
        XCTAssertEqual(changes[0].stopName, "B")
        XCTAssertEqual(changes[0].spareMinutes, 2, accuracy: 0.01)
        XCTAssertEqual(changes[0].outgoingIndex, 3)
        XCTAssertEqual(changes[0].state, .ok)
    }

    func testTheRouteWithTheMoreTimeToChangeIsSaidSo() throws {
        let fast = itinerary([try leg("SUBWAY", "A", "B", start: 0, end: 15),
                              try leg("WALK", "B", "B", start: 15, end: 17),
                              try leg("BUS", "B", "C", start: 18, end: 30)])        // 1 min to change: tight
        let roomy = itinerary([try leg("SUBWAY", "A", "B", start: 0, end: 15),
                               try leg("WALK", "B", "B", start: 15, end: 17),
                               try leg("BUS", "B", "C", start: 23, end: 35)])       // 6 min to change
        XCTAssertEqual(SmartRouting.reason(for: roomy, in: [fast, roomy]), L10n.t("More time to change"))
    }

    func testRecommendsTheDirectRideOverASlightlyFasterOneWithAChange() throws {
        let direct = itinerary([try leg("BUS", "A", "C", start: 0, end: 34)])
        let change = itinerary([try leg("SUBWAY", "A", "B", start: 0, end: 12),
                                try leg("SUBWAY", "B", "C", start: 14, end: 30)])
        XCTAssertEqual(SmartRouting.recommended([change, direct], weights: w)?.routeKey, direct.routeKey)
        // Much faster with the change: then the change is worth it.
        let quick = itinerary([try leg("SUBWAY", "A", "B", start: 0, end: 6),
                               try leg("SUBWAY", "B", "C", start: 10, end: 14)])
        XCTAssertEqual(SmartRouting.recommended([quick, direct], weights: w)?.routeKey, quick.routeKey)
        XCTAssertEqual(SmartRouting.reason(for: direct, in: [change, direct]), L10n.t("One change fewer"))
        let badges = SmartRouting.badges([change, direct], weights: w)
        XCTAssertEqual(badges[direct.routeKey], [.recommended, .fewestChanges])
        XCTAssertEqual(badges[change.routeKey], [.fastest])
    }

    func testPrunedDropsRoutesBeatenOnEverything() throws {
        let early = itinerary([try leg("SUBWAY", "A", "C", start: 0, end: 42)])
        let later = itinerary([try leg("SUBWAY", "A", "C", start: 12, end: 42)])
        let walk = itinerary([try leg("WALK", "A", "C", start: 0, end: 50)])
        let kept = SmartRouting.pruned([early, later, walk])
        XCTAssertEqual(kept.map(\.routeKey), [later.routeKey, walk.routeKey])
    }

    func testTwinsOnTheSameMainRideKeepTheOneWithFewerChanges() throws {
        // Vienna → Bolzano, 29 Nov 2026: one night train, the same times, listed twice with an extra change.
        let fewer = itinerary([try leg("BUS", "Home", "A", start: 0, end: 20),
                               try leg("REGIONAL_RAIL", "A", "B", start: 30, end: 600),
                               try leg("BUS", "B", "C", start: 610, end: 700)])
        let more = itinerary([try leg("BUS", "Home", "A", start: 0, end: 20),
                              try leg("REGIONAL_RAIL", "A", "B", start: 30, end: 600),
                              try leg("BUS", "B", "X", start: 610, end: 650),
                              try leg("BUS", "X", "C", start: 655, end: 700)])
        XCTAssertEqual(SmartRouting.withoutTwins([more, fewer]).map(\.routeKey), [fewer.routeKey])
        // Another main ride is not a twin, even with the same times.
        let other = itinerary([try leg("BUS", "Home", "A", start: 0, end: 20),
                               try leg("REGIONAL_RAIL", "A", "B", start: 31, end: 600),
                               try leg("BUS", "B", "X", start: 610, end: 650),
                               try leg("BUS", "X", "C", start: 655, end: 700)])
        XCTAssertEqual(SmartRouting.withoutTwins([fewer, other]).count, 2)
    }

    func testALaterArrivalWithAnExtraChangeGoesWhenTheWalkSavesMoreThanItCosts() throws {
        // Krems, 2026-11-28: the same two buses, then 23 min on foot (arrive 145) or another bus (arrive 171).
        let walkOn = itinerary([try leg("WALK", "Home", "A", start: 0, end: 6),
                                try leg("BUS", "A", "B", start: 6, end: 53),
                                try leg("BUS", "B", "C", start: 70, end: 121),
                                try leg("WALK", "C", "D", start: 122, end: 145)])
        let rideOn = itinerary([try leg("WALK", "Home", "A", start: 0, end: 6),
                                try leg("BUS", "A", "B", start: 6, end: 53),
                                try leg("BUS", "B", "C", start: 70, end: 121),
                                try leg("BUS", "C", "D", start: 165, end: 169),
                                try leg("WALK", "D", "D", start: 169, end: 171)])
        XCTAssertEqual(SmartRouting.pruned([walkOn, rideOn]).map(\.routeKey), [walkOn.routeKey])
        // Arriving only 5 min earlier for 20 min more walking: both stay.
        let close = itinerary([try leg("WALK", "Home", "A", start: 0, end: 6),
                               try leg("BUS", "A", "B", start: 6, end: 53),
                               try leg("BUS", "B", "C", start: 70, end: 121),
                               try leg("BUS", "C", "D", start: 140, end: 148),
                               try leg("WALK", "D", "D", start: 148, end: 150)])
        XCTAssertEqual(SmartRouting.pruned([walkOn, close]).count, 2)
    }

    func testBackupIsTheNextVehicleThatStillWorks() throws {
        var ride = try leg("BUS", "B", "C", start: 20, end: 30)
        let earlier = [try leg("WALK", "B", "B", start: 14, end: 15), try leg("BUS", "B", "C", start: 15, end: 25), try leg("WALK", "C", "C", start: 25, end: 26)]
        let later = [try leg("WALK", "B", "B", start: 25, end: 27), try leg("TRAM", "B", "C", start: 27, end: 38), try leg("WALK", "C", "C", start: 38, end: 40)]
        ride.alternatives = [earlier, later]
        let backup = try XCTUnwrap(SmartRouting.backup(for: ride))
        XCTAssertEqual(backup.leg.mode, "TRAM")
        XCTAssertEqual(backup.arrival, later[2].endTime)
        ride.alternatives = [earlier]
        XCTAssertNil(SmartRouting.backup(for: ride))
    }

    func testPickingFewerChangesRaisesTheirWeight() throws {
        let change = itinerary([try leg("SUBWAY", "A", "B", start: 0, end: 6),
                                try leg("SUBWAY", "B", "C", start: 10, end: 14)])
        let direct = itinerary([try leg("BUS", "A", "C", start: 0, end: 34)])
        let learned = SmartRouting.learned(chosen: direct, offered: [change, direct], arriveBy: false, weights: w)
        XCTAssertEqual(learned.transferMinutes, w.transferMinutes + 2)
        let same = SmartRouting.learned(chosen: change, offered: [change, direct], arriveBy: false, weights: w)
        XCTAssertEqual(same, w)
    }

    func testRequestAddsItsParametersOnlyWhenOn() {
        XCTAssertTrue(SmartRouting.Request().queryItems.isEmpty)
        let on = SmartRouting.Request(enabled: true, pedestrianSpeed: 1.25, extraTransferMinutes: 5, flatWalks: true)
        let d = Dictionary(uniqueKeysWithValues: on.queryItems.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(d["numLegAlternatives"], "2")
        XCTAssertEqual(d["pedestrianSpeed"], "1.25")
        XCTAssertEqual(d["additionalTransferTime"], "5")
        XCTAssertEqual(d["elevationCosts"], "LOW")
        XCTAssertNotEqual(on.key, SmartRouting.Request().key)
    }

    func testOldSavedTripsDecodeWithoutAlternatives() throws {
        let plan = try TransitousClient.makeDecoder().decode(PlanResponse.self, from: Fixtures.data("plan"))
        XCTAssertTrue(plan.itineraries.allSatisfy { $0.legs.allSatisfy { ($0.alternatives ?? []).isEmpty } })
    }
}

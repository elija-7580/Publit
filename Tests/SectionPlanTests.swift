// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Build your own connection, part 5 (#144): a journey laid out section by section.
final class SectionPlanTests: XCTestCase {
    private static let t0 = 1_791_360_000.0   // Wednesday 7 Oct 2026, 10:00 in Vienna

    private static func time(_ minutes: Int) -> Date { Date(timeIntervalSince1970: t0 + Double(minutes) * 60) }
    private func time(_ minutes: Int) -> Date { Self.time(minutes) }

    /// Stops lie on a line, 0.01° of latitude apart, by their number.
    private static func coordinate(_ n: Int) -> LatLon { LatLon(lat: 48 + Double(n) * 0.01, lon: 16) }

    private static func leg(_ mode: String, _ from: Int, _ to: Int, start: Int, end: Int) throws -> Leg {
        func iso(_ m: Int) -> String { DateParsing.format(time(m)) }
        func place(_ n: Int) -> String { "{\"name\":\"S\(n)\",\"stopId\":\"s\(n)\",\"lat\":\(48 + Double(n) * 0.01),\"lon\":16}" }
        let street = ["WALK", "BIKE", "CAR"].contains(mode)
        let ride = street ? "" : ",\"tripId\":\"\(mode)-\(from)-\(start)\""
        let json = """
        {"mode":"\(mode)","from":\(place(from)),"to":\(place(to)),"duration":\((end - start) * 60),
         "startTime":"\(iso(start))","endTime":"\(iso(end))",
         "scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))","realTime":false\(ride),
         "legGeometry":{"points":"","precision":6,"length":0}}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    private static func route(_ id: String, _ legs: [Leg]) -> Itinerary {
        Itinerary(id: id, duration: Int(legs[legs.count - 1].endTime.timeIntervalSince(legs[0].startTime)),
                  startTime: legs[0].startTime, endTime: legs[legs.count - 1].endTime,
                  transfers: 0, legs: legs)
    }

    private func place(_ n: Int) -> Endpoint {
        .place(SavedPlace(id: "p\(n)", name: "S\(n)", subtitle: nil, lat: 48 + Double(n) * 0.01, lon: 16, stopId: nil))
    }

    /// The stop number of a point on the line.
    private static func stop(_ p: LatLon) -> Int { Int(((p.lat - 48) / 0.01).rounded()) }

    /// Rounds down to a multiple of `step`, also below zero.
    private static func floor(_ n: Int, _ step: Int) -> Int { Int((Double(n) / Double(step)).rounded(.down)) * step }

    /// A timetable on the line: by car 10 minutes per stop whenever asked; a train from every stop
    /// every 20 minutes (:00, :20, :40), 5 minutes per stop. "Arrive by" gives the three last trains in time.
    private static let timetable: SectionPlanModel.Search = { q in
        let a = stop(q.from), b = stop(q.to)
        let asked = Int((q.time.timeIntervalSince1970 - t0) / 60)
        if let street = q.mode.streetMode {
            let d = 10 * abs(b - a)
            let start = q.arriveBy ? asked - d : asked
            return [route("", [try leg(street, a, b, start: start, end: start + d)])]
        }
        let ride = 5 * abs(b - a)
        let starts: [Int]
        if q.arriveBy {
            let last = floor(asked - ride, 20)
            starts = [last - 40, last - 20, last]
        } else {
            let first = -floor(-asked, 20)
            // One that left before the time asked for, as routers sometimes hand back.
            starts = [first - 20, first, first + 20]
        }
        return try starts.map { start in
            route("T\(a)-\(start)", [try leg("RAIL", a, b, start: start, end: start + ride)])
        }
    }

    /// "1 min by car" for a 15 min drive (12.12.2026): the last known position can still be at the destination.
    @MainActor
    func testASectionFromHereStartsWhereThePhoneIsNow() async throws {
        let model = SectionPlanModel(from: .currentLocation, to: place(2), date: time(0), search: Self.timetable)
        model.leavesNow = false
        model.setMode(.car, at: 0)
        var asked = 0
        let locate: @MainActor () async -> LatLon? = {
            asked += 1
            XCTAssertEqual(model.sections[0].state, .loading, "the wait for a position is shown")
            return Self.coordinate(0)
        }

        await model.plan(locate: locate)
        XCTAssertEqual(model.sections[0].route?.duration, 20 * 60)

        // Nothing left to search from here: no wait for another position.
        await model.plan(locate: locate)
        XCTAssertEqual(asked, 1)
    }

    @MainActor
    func testWithoutAPositionTheSectionDoesNotKeepLoading() async throws {
        let model = SectionPlanModel(from: .currentLocation, to: place(2), date: time(0), search: Self.timetable)
        await model.plan(locate: { nil })
        XCTAssertEqual(model.sections[0].state, .idle)
    }

    @MainActor
    func testSectionsChainWithTheStayAtThePlaceBetween() async throws {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(3), search: Self.timetable)
        model.leavesNow = false
        model.addStop()
        model.setPlace(place(1), at: 1)
        model.setMode(.car, at: 0)
        model.setStay(10, at: 1)
        XCTAssertNil(model.route)
        await model.plan(current: nil, now: time(0))

        // By car 10:03 – 10:13, 10 minutes to park, then the 10:40 train (10:20 has gone at 10:23).
        XCTAssertEqual(model.sections.map(\.state), [.found, .found])
        XCTAssertEqual(model.sections[0].route?.endTime, time(13))
        XCTAssertEqual(model.earliest(for: 1), time(23))
        XCTAssertEqual(model.sections[1].options.map(\.startTime), [time(40), time(60)])
        let route = try XCTUnwrap(model.route)
        XCTAssertEqual(route.legs.map(\.mode), ["CAR", "RAIL"])
        XCTAssertEqual(route.startTime, time(3))
        XCTAssertEqual(route.endTime, time(55))
        XCTAssertEqual(RouteBuilder.refreshIds(of: route), ["T1-40"], "the drive has no live times to ask for")
    }

    @MainActor
    func testAnotherChoiceOrModeSearchesWhatFollowsAgain() async throws {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: Self.timetable)
        model.leavesNow = false
        model.addStop()
        model.setPlace(place(2), at: 1)
        model.setStay(0, at: 1)
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.route?.endTime, time(30))   // 10:00 – 10:10, then 10:20 – 10:30

        // A later first train: the second section is searched again from its arrival.
        model.choose(1, at: 0)
        XCTAssertEqual(model.sections.map(\.state), [.found, .idle])
        XCTAssertNil(model.route)
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.sections[0].route?.startTime, time(20))
        XCTAssertEqual(model.route?.endTime, time(50))   // 10:20 – 10:30, then 10:40 – 10:50

        // Without the place between, it is one section again.
        model.removeStop(at: 1)
        XCTAssertEqual(model.stops.count, 2)
        XCTAssertEqual(model.sections.count, 1)
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.route?.legs.count, 1)
        XCTAssertEqual(model.route?.endTime, time(20))
    }

    @MainActor
    func testAMissingPlaceOrAFailedSearchLeavesNoRoute() async {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0)) { _ in throw URLError(.timedOut) }
        model.addStop()
        XCTAssertFalse(model.isComplete)
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.sections.map(\.state), [.idle, .idle], "nothing is searched towards a place not chosen yet")
        model.setPlace(place(2), at: 1)
        XCTAssertTrue(model.isComplete)
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.sections.map(\.state), [.failed, .idle])
        XCTAssertNil(model.route)
    }

    func testOnlyWhatLeavesInTimeIsUsableAndRidesOnlyForPublicTransport() throws {
        let walk = Self.route("", [try Self.leg("WALK", 0, 1, start: 5, end: 20)])
        let early = Self.route("E", [try Self.leg("BUS", 0, 1, start: 0, end: 8)])
        let late = Self.route("L", [try Self.leg("BUS", 0, 1, start: 10, end: 18)])
        let later = Self.route("M", [try Self.leg("BUS", 0, 1, start: 6, end: 19)])
        let usable = SectionPlanModel.usable([walk, later, early, late, late], notBefore: time(5), mode: .transit)
        XCTAssertEqual(usable.map(\.id), ["L", "M"])
        XCTAssertEqual(SectionPlanModel.usable([walk], notBefore: time(5), mode: .walk).count, 1)
    }

    func testAChainThatDoesNotMeetIsRefused() throws {
        let a = Self.route("A", [try Self.leg("BUS", 0, 1, start: 0, end: 10)])
        let tooEarly = Self.route("B", [try Self.leg("BUS", 1, 2, start: 5, end: 15)])
        let elsewhere = Self.route("C", [try Self.leg("BUS", 3, 4, start: 20, end: 30)])
        XCTAssertNil(RouteBuilder.chain([a, tooEarly]))
        XCTAssertNil(RouteBuilder.chain([a, elsewhere]))
        XCTAssertNil(RouteBuilder.chain([]))
    }

    /// Places can be dragged into another order; each keeps its stay, and the route is searched again.
    @MainActor
    func testPlacesMoveIntoAnotherOrder() async throws {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(3), search: Self.timetable)
        model.leavesNow = false
        model.addStop()
        model.setPlace(place(1), at: 1)
        model.setStay(30, at: 1)
        model.addStop()
        model.setPlace(place(2), at: 2)
        await model.plan(current: nil, now: time(0))
        XCTAssertNotNil(model.route)
        let revision = model.revision

        // S2 before S1 (drag the third place up to the second position).
        model.moveStops(from: IndexSet(integer: 2), to: 1)
        XCTAssertEqual(model.stops.map { $0.place?.title }, ["S0", "S2", "S1", "S4"])
        XCTAssertEqual(model.stops[2].stay, 30, "a place keeps its stay")
        XCTAssertGreaterThan(model.revision, revision)
        XCTAssertEqual(model.sections.map(\.state), [.idle, .idle, .idle])
        XCTAssertNil(model.route)
        await model.plan(current: nil, now: time(0))
        XCTAssertNotNil(model.route)

        // Dropped where it already is: nothing changes.
        let still = model.revision
        model.moveStops(from: IndexSet(integer: 1), to: 2)
        XCTAssertEqual(model.revision, still)

        // The destination to the front.
        model.moveStops(from: IndexSet(integer: 3), to: 0)
        XCTAssertEqual(model.stops.map { $0.place?.title }, ["S4", "S0", "S2", "S1"])
        XCTAssertEqual(model.sections.count, 3)
    }

    // MARK: Around a ticket (#24) and change points (#10)

    @MainActor
    func testAroundATicketTheWayThereArrivesInTimeForItsRide() async throws {
        // Ticket S1 → S3 for the train at 10:40; from S0, on to S4.
        let model = SectionPlanModel.aroundTicket(start: place(0), origin: place(1), destinationOfTicket: place(3),
                                                  destination: place(4), departure: time(40), now: time(0), search: Self.timetable)
        XCTAssertEqual(model.anchor, SectionPlanModel.Anchor(index: 1, time: time(40)))
        XCTAssertEqual(model.stops.count, 4)
        XCTAssertEqual(model.stops[1].stay, 0)
        await model.plan(current: nil, now: time(0))
        let there = try XCTUnwrap(model.sections[0].route)
        // Trains from S0 leave at :00, :20, :40 and take 5 min to S1: the 10:20 is the latest in time.
        XCTAssertEqual(there.startTime, time(20))
        XCTAssertLessThanOrEqual(there.endTime, time(40))
        let ride = try XCTUnwrap(model.sections[1].route)
        XCTAssertEqual(ride.startTime, time(40))
        XCTAssertNotNil(model.route)
    }

    @MainActor
    func testATicketWithoutATimeIsPlannedFromNow() async {
        let model = SectionPlanModel.aroundTicket(start: place(0), origin: place(1), destinationOfTicket: place(3),
                                                  destination: nil, departure: nil, now: time(0), search: Self.timetable)
        XCTAssertNil(model.anchor)
        XCTAssertFalse(model.isComplete, "the destination after the ticket is still to be chosen")
    }

    @MainActor
    func testSplittingASectionAtAChangePoint() async throws {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: Self.timetable)
        model.leavesNow = false
        await model.plan(current: nil, now: time(0))
        let route = try XCTUnwrap(model.sections[0].route)
        let s2 = try XCTUnwrap(route.legs.first?.from)
        model.split(0, at: s2)
        XCTAssertEqual(model.stops.count, 3)
        XCTAssertEqual(model.stops[1].place?.title, s2.name)
        XCTAssertEqual(model.stops[1].stay, 0)
        XCTAssertEqual(model.sections.count, 2)
        XCTAssertEqual(model.sections.map(\.state), [.idle, .idle])
    }

    func testChangePointsAreTheStopsOnTheWay() throws {
        let a = try Self.leg("RAIL", 0, 2, start: 0, end: 10)
        let b = try Self.leg("RAIL", 2, 4, start: 15, end: 25)
        let names = SectionPlanModel.changePoints(Self.route("x", [a, b])).map(\.name)
        XCTAssertEqual(names, ["S2"], "the change, not the ends")
        XCTAssertTrue(SectionPlanModel.changePoints(Self.route("y", [try Self.leg("WALK", 0, 1, start: 0, end: 5)])).isEmpty)
    }

    // MARK: Leave at a set time, the journey at a glance (Plan polish, Dec 2026)

    @MainActor
    func testAPlaceInBetweenCanBeLeftAtASetTime() async throws {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(3), search: Self.timetable)
        model.leavesNow = false
        model.addStop()
        model.setPlace(place(1), at: 1)
        model.setMode(.car, at: 0)
        // Arrives 10:13; leave at 10:50 instead of after the stay: the 11:00 train.
        model.setLeaveAt(time(50), at: 1)
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.earliest(for: 1), time(50))
        XCTAssertEqual(model.sections[1].route?.startTime, time(60))
        // Arriving after the set time: on as soon as it is there.
        model.setLeaveAt(time(5), at: 1)
        XCTAssertEqual(model.sections[1].state, .idle, "the section after is searched again")
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.earliest(for: 1), time(13))
        XCTAssertEqual(model.sections[1].route?.startTime, time(20))
        // Back to the stay.
        model.setLeaveAt(nil, at: 1)
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.earliest(for: 1), time(13 + SectionPlanModel.defaultStay))
    }

    @MainActor
    func testTheJourneyAtAGlance() async throws {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: Self.timetable)
        model.leavesNow = false
        model.addStop()
        model.setPlace(place(2), at: 1)
        model.setStay(15, at: 1)
        XCTAssertNil(model.summary)
        await model.plan(current: nil, now: time(0))
        // 10:00 – 10:10 to S2, 15 min there, the 10:40 train to S4 (10:50).
        let summary = try XCTUnwrap(model.summary)
        XCTAssertEqual(summary.start, time(0))
        XCTAssertEqual(summary.end, time(50))
        XCTAssertEqual(summary.duration, 50 * 60)
        XCTAssertEqual(summary.rides, 2)
        XCTAssertEqual(summary.changes, 1)
        XCTAssertEqual(summary.stayed, 30 * 60)
    }

    @MainActor
    func testASectionSaysWhatItWaitsFor() async {
        let empty: SectionPlanModel.Search = { _ in [] }
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: empty)
        model.addStop()
        XCTAssertEqual(model.waiting(0), .place)
        model.setPlace(place(2), at: 1)
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.sections[0].state, .empty)
        XCTAssertEqual(model.waiting(1), .sectionBefore)
        XCTAssertNil(model.waiting(0), "a section that found nothing says so itself")
    }

    @MainActor
    func testThePlanFormsStopsInBetweenBecomeSections() async {
        let linz = SavedPlace(id: "linz", name: "Linz Hbf", subtitle: nil, lat: 48.29, lon: 14.29, stopId: "x:linz")
        let wels = SavedPlace(id: "wels", name: "Wels Hbf", subtitle: nil, lat: 48.17, lon: 14.03, stopId: "x:wels")
        let model = SectionPlanModel.fromPlan(from: place(0), vias: [PlanVia(place: linz, stopId: "x:linz", stayMinutes: 30),
                                                                      PlanVia(place: wels, stopId: "x:wels")],
                                              to: place(4), date: time(0), search: Self.timetable)
        XCTAssertEqual(model.stops.map { $0.place?.title }, ["S0", "Linz Hbf", "Wels Hbf", "S4"])
        XCTAssertEqual(model.stops[1].stay, 30)
        XCTAssertEqual(model.stops[2].stay, 0)
        XCTAssertEqual(model.sections.count, 3)
        XCTAssertFalse(model.leavesNow)
    }

    /// Wish #502. Follow the actual next-stop choices from Plan into the section editor.
    @MainActor
    func testNextStopPreservesTheWholeJourneyAndEachStay() async throws {
        func via(_ n: Int) -> PlanVia {
            let p = Self.coordinate(n)
            return PlanVia(place: SavedPlace(id: "p\(n)", name: "S\(n)", subtitle: nil, lat: p.lat, lon: p.lon,
                                             stopId: "s\(n)"), stopId: "s\(n)")
        }
        let plan = PlanModel()
        plan.from = place(0)
        plan.to = place(3)
        XCTAssertFalse(plan.nextStopEntry.inSections)
        XCTAssertEqual(plan.nextStopEntry.title, "Add stop")
        plan.addVia(via(1))
        plan.setViaStay(15, at: 0)
        XCTAssertFalse(plan.nextStopEntry.inSections)
        XCTAssertEqual(plan.nextStopEntry.title, "Stop in between 2")
        plan.addVia(via(2))
        plan.setViaStay(30, at: 1)
        XCTAssertTrue(plan.nextStopEntry.inSections)
        XCTAssertEqual(plan.nextStopEntry.title, "Add stop")

        func request() -> [String: String] {
            let stops = PlanStops(from: plan.from.stopId, to: plan.to?.stopId, vias: plan.vias.map(\.stop))
            let items = TransitousClient.planQuery(from: Self.coordinate(0), to: Self.coordinate(3),
                                                    time: time(0), arriveBy: false, stops: stops)
            return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        }
        let query = request()
        XCTAssertEqual(query["via"], "s1,s2")
        XCTAssertEqual(query["viaMinimumStay"], "15,30")

        let sections = SectionPlanModel.fromPlan(from: plan.from, vias: plan.vias, to: plan.to,
                                                  date: time(0), search: Self.timetable)
        await sections.plan(current: nil, now: time(0))
        let route = try XCTUnwrap(sections.route)
        XCTAssertEqual(route.legs.map(\.from.name), ["S0", "S1", "S2"])
        XCTAssertEqual(route.legs.last?.to.name, "S3")
        XCTAssertEqual(route.legs.map(\.startTime), [time(0), time(20), time(60)])
        for via in plan.vias {
            let window = try XCTUnwrap(via.window(in: route))
            let arrival = try XCTUnwrap(window.arrival)
            let departure = try XCTUnwrap(window.departure)
            XCTAssertGreaterThanOrEqual(departure.timeIntervalSince(arrival), Double(via.stayMinutes * 60))
        }

        // A third stop goes before the destination. Editing and removing it must rebuild the full route.
        sections.addStop()
        sections.setPlace(place(4), at: 3)
        await sections.plan(current: nil, now: time(0))
        XCTAssertEqual(sections.route?.legs.map(\.to.name), ["S1", "S2", "S4", "S3"])
        sections.setPlace(place(5), at: 3)
        XCTAssertNil(sections.route)
        await sections.plan(current: nil, now: time(0))
        XCTAssertEqual(sections.route?.legs.map(\.to.name), ["S1", "S2", "S5", "S3"])
        sections.removeStop(at: 3)
        await sections.plan(current: nil, now: time(0))
        XCTAssertEqual(sections.route?.legs.map(\.to.name), ["S1", "S2", "S3"])
        XCTAssertEqual(sections.route?.endTime, route.endTime)

        plan.moveVia(at: 1, by: -1)
        plan.replaceVia(at: 1, with: via(4))
        XCTAssertEqual(request()["via"], "s2,s4")
        XCTAssertEqual(request()["viaMinimumStay"], "30,15")
        plan.removeVia(at: 0)
        XCTAssertEqual(request()["via"], "s4")
        XCTAssertEqual(request()["viaMinimumStay"], "15")
        XCTAssertFalse(plan.nextStopEntry.inSections)
        XCTAssertEqual(plan.nextStopEntry.title, "Stop in between 2")
    }

    // MARK: Stops in between in the Plan form (MOTIS via, at most two)

    func testStopsInBetweenGoToTheServerInOrderWithTheirStays() {
        let from = LatLon(lat: 48.185, lon: 16.376), to = LatLon(lat: 47.813, lon: 13.045)
        func query(_ stops: PlanStops) -> [String: String] {
            Dictionary(uniqueKeysWithValues: TransitousClient.planQuery(from: from, to: to, time: nil, arriveBy: false, stops: stops)
                .map { ($0.name, $0.value ?? "") })
        }
        let stops = PlanStops(from: nil, to: nil, vias: [.init(stopId: "a", stay: 10), .init(stopId: "b", stay: 0)])
        XCTAssertEqual(query(stops)["via"], "a,b")
        XCTAssertEqual(query(stops)["viaMinimumStay"], "10,0")
        // More than the server takes: the first two.
        let three = PlanStops(from: nil, to: nil, vias: [.init(stopId: "a"), .init(stopId: "b"), .init(stopId: "c", stay: 5)])
        XCTAssertEqual(query(three)["via"], "a,b")
        XCTAssertEqual(query(three)["viaMinimumStay"], "0,0")
        XCTAssertEqual(stops.viaOnly.vias, stops.vias)
        XCTAssertEqual(stops.forFirstMile(.car).vias, stops.vias)
        XCTAssertEqual(stops.via, "a")
    }

    @MainActor
    func testStopsInBetweenAddMoveAndSwap() async {
        func via(_ id: String) -> PlanVia {
            PlanVia(place: SavedPlace(id: id, name: id, subtitle: nil, lat: 48, lon: 16, stopId: id), stopId: id)
        }
        let m = PlanModel()
        m.to = place(4)
        m.addVia(via("a"))
        m.addVia(via("a"))
        XCTAssertEqual(m.vias.map(\.stopId), ["a"], "the same station once")
        m.addVia(via("b"))
        m.addVia(via("c"))
        XCTAssertEqual(m.vias.map(\.stopId), ["a", "b"], "at most two, what the server takes")
        XCTAssertFalse(m.canAddVia)
        m.setViaStay(15, at: 1)
        let key = m.queryKey
        m.moveVia(at: 0, by: 1)
        XCTAssertEqual(m.vias.map(\.stopId), ["b", "a"])
        XCTAssertEqual(m.vias[0].stayMinutes, 15, "the stay moves with its stop")
        XCTAssertNotEqual(m.queryKey, key, "another order is another search")
        m.moveVia(at: 1, by: 1)
        XCTAssertEqual(m.vias.map(\.stopId), ["b", "a"])
        m.replaceVia(at: 0, with: via("c"))
        XCTAssertEqual(m.vias.map(\.stopId), ["c", "a"])
        XCTAssertEqual(m.vias[0].stayMinutes, 15, "another place keeps the stay")
        m.replaceVia(at: 0, with: via("a"))
        XCTAssertEqual(m.vias.map(\.stopId), ["c", "a"], "not twice")
        // The way back passes them the other way round.
        m.swap()
        XCTAssertEqual(m.vias.map(\.stopId), ["a", "c"])
        m.removeVia(at: 0)
        XCTAssertEqual(m.vias.map(\.stopId), ["c"])
        XCTAssertTrue(m.canAddVia)
    }

    func testARouteShowsTheStopsInBetweenItPasses() throws {
        // S0 → S2 by train, change, S2 → S4: S2 is passed (a change), S3 too (a stop of the second ride? no: no
        // intermediate stops given), S9 is not.
        let it = Self.route("r", [try Self.leg("RAIL", 0, 2, start: 0, end: 10), try Self.leg("RAIL", 2, 4, start: 15, end: 25)])
        func via(_ n: Int, id: String? = nil) -> PlanVia {
            PlanVia(place: SavedPlace(id: "v\(n)", name: "S\(n)", subtitle: nil, lat: 48, lon: 16, stopId: id), stopId: id ?? "s\(n)")
        }
        XCTAssertEqual(via(2).passage(in: it)?.name, "S2")
        XCTAssertNil(via(9).passage(in: it))
        // Matched by name when the IDs differ (another feed's platform).
        XCTAssertEqual(via(4, id: "other:4").passage(in: it)?.name, "S4")
        XCTAssertEqual(PlanVia.line([via(2), via(9)], on: it), "Via S2")
        XCTAssertNil(PlanVia.line([via(9)], on: it))
        // Arriving at S2 at minute 10 and leaving again at 15: both times, in order, for the row.
        let w = try XCTUnwrap(via(2).window(in: it))
        XCTAssertEqual(w.arrival, it.legs[0].endTime)
        XCTAssertEqual(w.departure, it.legs[1].startTime)
        XCTAssertNil(via(9).window(in: it))
        let line = try XCTUnwrap(PlanVia.timedLine([via(2), via(9)], on: it))
        XCTAssertTrue(line.hasPrefix("S2 "), line)
        XCTAssertTrue(line.contains(" – "), "a stay shows arriving and leaving: \(line)")
    }
}

// MARK: A full section planner (Dec 2026)

extension SectionPlanTests {
    private static let vienna = TimeZone(identifier: "Europe/Vienna")!

    /// Remembers what was asked of the router.
    private final class Asked: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [SectionPlanModel.Query] = []
        var queries: [SectionPlanModel.Query] { lock.lock(); defer { lock.unlock() }; return list }
        func add(_ q: SectionPlanModel.Query) { lock.lock(); list.append(q); lock.unlock() }
    }

    private static func recording(_ asked: Asked) -> SectionPlanModel.Search {
        { q in asked.add(q); return try await timetable(q) }
    }

    @MainActor
    func testBeThereByTakesTheLatestWayInTime() async throws {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: Self.timetable)
        model.leavesNow = false
        // A meeting at S4 at 11:00: the 10:40 train (arrives 11:00), not the 10:00 one.
        model.setArriveBy(time(60), at: 1)
        await model.plan(current: nil, now: time(-30))
        XCTAssertEqual(model.sections[0].route?.startTime, time(40))
        XCTAssertEqual(model.sections[0].route?.endTime, time(60))
        XCTAssertNil(model.lateness(at: 1))
        XCTAssertEqual(model.sections[0].options.count, 3, "the earlier ones in time stay to choose from")
        XCTAssertNil(model.fix(forLateArrivalAt: 1, now: time(-30)))
    }

    @MainActor
    func testTooLateSaysByHowMuchAndLeavingEarlierFixesIt() async throws {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: Self.timetable)
        model.leavesNow = false
        // Be there by 10:15: the 10:00 train arrives 10:20.
        model.setArriveBy(time(15), at: 1)
        await model.plan(current: nil, now: time(-30))
        XCTAssertEqual(model.sections[0].route?.endTime, time(20))
        XCTAssertEqual(model.lateness(at: 1), 5 * 60)
        XCTAssertEqual(model.lateStops, [1])
        XCTAssertNotNil(model.route, "a late plan is still a plan")
        // The 9:40 train arrives at 10:00: leave 20 minutes earlier.
        let fix = try XCTUnwrap(model.fix(forLateArrivalAt: 1, now: time(-30)))
        XCTAssertEqual(fix, .startEarlier(time(-20)))
        XCTAssertNil(model.fix(forLateArrivalAt: 1, now: time(0)), "not into the past")
        model.apply(fix, now: time(-30))
        await model.plan(current: nil, now: time(-30))
        XCTAssertEqual(model.sections[0].route?.startTime, time(-20))
        XCTAssertNil(model.lateness(at: 1))
    }

    @MainActor
    func testASetDepartureThatMakesItLateIsMovedEarlier() async throws {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: Self.timetable)
        model.leavesNow = false
        model.addStop()
        model.setPlace(place(1), at: 1)
        model.setMode(.car, at: 0)
        // By car to S1 (10:00 – 10:10), leave there at 10:50, be at S4 by 11:00.
        model.setLeaveAt(time(50), at: 1)
        model.setArriveBy(time(60), at: 2)
        await model.plan(current: nil, now: time(-30))
        XCTAssertEqual(model.sections[1].route?.startTime, time(60))
        XCTAssertEqual(model.lateness(at: 2), 15 * 60)
        // The 10:40 train arrives at 10:55: leave S1 at 10:40.
        let fix = try XCTUnwrap(model.fix(forLateArrivalAt: 2, now: time(-30)))
        XCTAssertEqual(fix, .leaveEarlier(stop: 1, time(40)))
        model.apply(fix)
        XCTAssertEqual(model.sections[0].state, .found, "the drive there stays")
        await model.plan(current: nil, now: time(-30))
        XCTAssertEqual(model.sections[1].route?.startTime, time(40))
        XCTAssertNil(model.lateness(at: 2))
    }

    @MainActor
    func testThePlanFormsArriveByBecomesBeThereByAtTheDestination() async {
        let model = SectionPlanModel.fromPlan(from: place(0), vias: [], to: place(4), date: time(0), arriveBy: time(60),
                                              search: Self.timetable)
        XCTAssertEqual(model.stops[1].arriveBy, time(60))
        XCTAssertNil(model.stops[0].arriveBy)
    }

    @MainActor
    func testAnOvernightStayGoesOnTheNextMorningOverTwoDays() async throws {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: Self.timetable)
        model.timeZone = Self.vienna
        model.leavesNow = false
        model.addStop()
        model.setPlace(place(1), at: 1)
        model.setOvernight(true, at: 1)
        await model.plan(current: nil, now: time(0))
        // 10:00 – 10:05 to S1, the night there, on at 9:00 the next day (23 h after 10:00).
        let morning = time(23 * 60)
        XCTAssertEqual(model.earliest(for: 1), morning)
        XCTAssertEqual(model.sections[1].route?.startTime, morning)
        let summary = try XCTUnwrap(model.summary)
        XCTAssertEqual(summary.days, 2)
        XCTAssertEqual(summary.stayed, (23 * 60 - 5) * 60)
        XCTAssertEqual(model.newDay(atSection: 0), time(0), "a journey over days starts with its day")
        XCTAssertEqual(model.newDay(atSection: 1), morning)
        // The whole journey keeps both rides and the night between them.
        let route = try XCTUnwrap(model.route)
        XCTAssertEqual(route.legs.count, 2)
        XCTAssertEqual(route.legs[0].endTime, time(5))
        XCTAssertEqual(route.legs[1].startTime, morning)
        // A time of its own the next day.
        model.setLeaveAt(time(25 * 60), at: 1)
        XCTAssertTrue(model.stops[1].overnight)
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.sections[1].route?.startTime, time(25 * 60))
        // Off again: the stay counts.
        model.setOvernight(false, at: 1)
        XCTAssertNil(model.stops[1].leaveAt)
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.summary?.days, 1)
        XCTAssertNil(model.newDay(atSection: 0))
        XCTAssertNil(model.newDay(atSection: 1))
    }

    func testNextMorningAndDayCount() {
        // 23:30 in Vienna on 7 Oct: 9:00 on 8 Oct.
        let late = Self.time(13 * 60 + 30)
        XCTAssertEqual(SectionPlanModel.nextMorning(after: late, timeZone: Self.vienna), Self.time(23 * 60))
        XCTAssertEqual(SectionPlanModel.dayCount(from: Self.time(0), to: late, timeZone: Self.vienna), 1)
        XCTAssertEqual(SectionPlanModel.dayCount(from: Self.time(0), to: Self.time(14 * 60 + 1), timeZone: Self.vienna), 2)
    }

    @MainActor
    func testSectionOptionsGoToTheSearchOfThatSectionOnly() async throws {
        let asked = Asked()
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: Self.recording(asked))
        model.leavesNow = false
        model.addStop()
        model.setPlace(place(2), at: 1)
        let options = SectionOptions(noLongDistanceTrains: true, stepFree: true, maxTransfers: 0)
        model.setOptions(options, at: 1)
        XCTAssertEqual(model.sections[1].searchOptions, options)
        await model.plan(current: nil, now: time(0))
        let queries = asked.queries
        XCTAssertEqual(queries.count, 2)
        XCTAssertTrue(queries[0].options.isDefault)
        XCTAssertEqual(queries[1].options, options)
        let applied = options.applied(to: RouteOptions())
        XCTAssertTrue(applied.regionalOnly)
        XCTAssertTrue(applied.wheelchair)
        XCTAssertEqual(applied.maxTransfers, 0)
        XCTAssertFalse(applied.noCoaches)
        XCTAssertEqual(options.summary, "Without long-distance trains · Direct only · Step-free")
        XCTAssertNil(SectionOptions().summary)
        // What the route options already leave out stays out.
        var base = RouteOptions()
        base.noCoaches = true
        XCTAssertTrue(SectionOptions().applied(to: base).noCoaches)
        // Stored without newer keys: defaults.
        let old = try JSONDecoder().decode(SectionOptions.self, from: Data("{\"bikeAlong\":true}".utf8))
        XCTAssertEqual(old, SectionOptions(bikeAlong: true))
    }

    @MainActor
    func testAKeptConnectionStaysAndSaysWhenItIsMissed() async throws {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: Self.timetable)
        model.leavesNow = false
        model.addStop()
        model.setPlace(place(2), at: 1)
        model.setStay(0, at: 1)
        await model.plan(current: nil, now: time(0))
        // 10:00 – 10:10 to S2, then 10:20 – 10:30.
        XCTAssertEqual(model.sections[1].route?.startTime, time(20))
        model.setPinned(true, at: 1)
        XCTAssertTrue(model.sections[1].pinned)
        XCTAssertFalse(model.isMissed(1))
        XCTAssertEqual(model.change(at: 1), SectionPlanModel.Change(arrival: time(10), departure: time(20), minimum: 180))

        // Leaving later: the first section is searched again, the kept one stays (and is missed now).
        model.setDate(time(15), now: time(0))
        XCTAssertEqual(model.sections[0].state, .idle)
        XCTAssertEqual(model.sections[1].state, .found)
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.sections[0].route?.startTime, time(20))
        XCTAssertEqual(model.sections[1].route?.startTime, time(20))
        XCTAssertTrue(model.isMissed(1))
        XCTAssertEqual(model.missedSections, [1])

        // "Plan again": from the arrival on.
        model.planAgain(1)
        XCTAssertFalse(model.sections[1].pinned)
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.sections[1].route?.startTime, time(40))
        XCTAssertFalse(model.isMissed(1))

        // Another way to travel there is another section: no longer kept.
        model.setPinned(true, at: 1)
        model.setMode(.car, at: 1)
        XCTAssertFalse(model.sections[1].pinned)
        XCTAssertNil(model.sections[1].route)
        model.setPinned(true, at: 1)
        XCTAssertFalse(model.sections[1].pinned, "nothing to keep yet")
    }

    @MainActor
    func testAKeptFirstSectionIsMissedOnceTheStartIsLater() async {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: Self.timetable)
        model.leavesNow = false
        await model.plan(current: nil, now: time(0))
        model.setPinned(true, at: 0)
        model.setDate(time(10), now: time(0))
        XCTAssertTrue(model.isMissed(0))
    }

    func testTheTimeNeededToChange() throws {
        let arrive = try Self.leg("RAIL", 0, 2, start: 0, end: 10)
        let a = Self.route("a", [arrive])
        let b = Self.route("b", [try Self.leg("RAIL", 2, 4, start: 12, end: 22)])
        XCTAssertEqual(SectionPlanModel.minimumChange(from: a, to: b), 180)
        let change = SectionPlanModel.Change(arrival: a.endTime, departure: b.startTime, minimum: 180)
        XCTAssertEqual(change.buffer, 120)
        XCTAssertTrue(change.isTight)
        // Another station about 1.1 km away: the walk there too.
        let elsewhere = Self.route("c", [try Self.leg("RAIL", 3, 4, start: 30, end: 35)])
        XCTAssertGreaterThan(SectionPlanModel.minimumChange(from: a, to: elsewhere), 180 + 1000)
        // On foot from the train: nothing to catch.
        let walk = Self.route("", [try Self.leg("WALK", 2, 3, start: 10, end: 20)])
        XCTAssertEqual(SectionPlanModel.minimumChange(from: a, to: walk), 0)
    }

    @MainActor
    func testEarlierAndLaterDeparturesAreAddedAndTheChoiceStays() async {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: Self.timetable)
        model.leavesNow = false
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.sections[0].options.map(\.startTime), [time(0), time(20)])
        model.choose(1, at: 0)
        let later = await model.loadMore(.later, at: 0, current: nil, now: time(0))
        XCTAssertEqual(later, 2)
        XCTAssertEqual(model.sections[0].options.map(\.startTime), [time(0), time(20), time(40), time(60)])
        XCTAssertEqual(model.sections[0].route?.startTime, time(20), "the chosen one stays chosen")
        XCTAssertNil(model.sections[0].loadingMore)
        let earlier = await model.loadMore(.earlier, at: 0, current: nil, now: time(0))
        XCTAssertEqual(earlier, 3)
        XCTAssertEqual(model.sections[0].options.first?.startTime, time(-60))
        XCTAssertEqual(model.sections[0].route?.startTime, time(20))

        // Leaving now: nothing that has gone already.
        let now = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: Self.timetable)
        await now.plan(current: nil, now: time(0))
        let none = await now.loadMore(.earlier, at: 0, current: nil, now: time(0))
        XCTAssertEqual(none, 0)
    }

    @MainActor
    func testEarlierDeparturesOfALaterSectionWaitForTheOneBefore() async {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: Self.timetable)
        model.leavesNow = false
        model.addStop()
        model.setPlace(place(2), at: 1)
        model.setStay(0, at: 1)
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.sections[1].options.map(\.startTime), [time(20), time(40)])
        let added = await model.loadMore(.earlier, at: 1, current: nil, now: time(0))
        XCTAssertEqual(added, 0, "the trains before 10:10 leave before the section in front arrives")
    }

    @MainActor
    func testAPlaceCanBeInsertedAnywhere() async {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: Self.timetable)
        model.setMode(.bike, at: 0)
        model.insertStop(at: 1)
        model.setPlace(place(2), at: 1)
        model.insertStop(at: 1)
        XCTAssertEqual(model.stops.map { $0.place?.title }, ["S0", nil, "S2", "S4"])
        XCTAssertEqual(model.sections.map(\.mode), [.bike, .bike, .bike], "both parts keep the way to travel")
        model.insertStop(at: 0)
        model.insertStop(at: 4)
        XCTAssertEqual(model.stops.count, 4, "not before the start or after the destination")

        // Around a ticket: a place before its ride moves the ride on; one inside it drops it.
        let ticket = SectionPlanModel.aroundTicket(start: place(0), origin: place(1), destinationOfTicket: place(3),
                                                   destination: place(4), departure: time(40), now: time(0), search: Self.timetable)
        ticket.insertStop(at: 1)
        XCTAssertEqual(ticket.anchor?.index, 2)
        ticket.insertStop(at: 3)
        XCTAssertNil(ticket.anchor)
    }

    @MainActor
    func testReversingKeepsTheStaysAndTheWaysToTravel() async {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: Self.timetable)
        model.addStop()
        model.setPlace(place(2), at: 1)
        model.setStay(30, at: 1)
        model.addStop()
        model.setPlace(place(3), at: 2)
        model.setOvernight(true, at: 2)
        model.setMode(.car, at: 0)
        model.setArriveBy(time(90), at: 3)
        model.setLeaveAt(time(50), at: 1)
        model.reverse()
        XCTAssertEqual(model.stops.map { $0.place?.title }, ["S4", "S3", "S2", "S0"])
        XCTAssertEqual(model.stops[2].stay, 30)
        XCTAssertTrue(model.stops[1].overnight)
        XCTAssertNil(model.stops[2].leaveAt, "set times belong to the way there")
        XCTAssertTrue(model.stops.allSatisfy { $0.arriveBy == nil })
        XCTAssertEqual(model.sections.map(\.mode), [.transit, .transit, .car])
    }

    @MainActor
    func testADraftIsKeptAndOpenedAgain() async throws {
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(60), search: Self.timetable)
        model.leavesNow = false
        XCTAssertFalse(model.isWorthKeeping, "plain A to B is what Plan does")
        model.addStop()
        XCTAssertTrue(model.isWorthKeeping)
        model.setPlace(place(2), at: 1)
        model.setStay(15, at: 1)
        model.setOvernight(true, at: 1)
        model.setMode(.bike, at: 0)
        model.setOptions(SectionOptions(noCoaches: true), at: 1)
        model.setArriveBy(time(30 * 60), at: 2)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sectionDrafts-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SectionPlanDrafts(directory: dir)
        store.save(model.draft(now: time(0)))
        store.save(model.draft(now: time(1)))
        XCTAssertEqual(store.drafts.count, 1, "the same plan once")
        let reloaded = SectionPlanDrafts(directory: dir)
        let draft = try XCTUnwrap(reloaded.drafts.first)
        XCTAssertEqual(draft.title, "S0 → S2 → S4")
        XCTAssertEqual(draft.nights, 1)

        let opened = SectionPlanModel.restore(draft, now: time(0), search: Self.timetable)
        XCTAssertEqual(opened.draftId, model.draftId)
        XCTAssertEqual(opened.stops.map { $0.place?.title }, ["S0", "S2", "S4"])
        XCTAssertEqual(opened.stops[1].stay, 15)
        XCTAssertTrue(opened.stops[1].overnight)
        XCTAssertEqual(opened.stops[2].arriveBy, time(30 * 60))
        XCTAssertEqual(opened.sections.map(\.mode), [.bike, .transit])
        XCTAssertEqual(opened.sections[1].searchOptions, SectionOptions(noCoaches: true))
        XCTAssertEqual(opened.date, time(60))
        XCTAssertFalse(opened.leavesNow)

        // Opened after its times: it leaves now, without times that have passed.
        let late = SectionPlanModel.restore(draft, now: time(40 * 60), search: Self.timetable)
        XCTAssertTrue(late.leavesNow)
        XCTAssertNil(late.stops[2].arriveBy)

        // The last five.
        for _ in 0..<6 { reloaded.save(SectionPlanModel(from: place(0), to: place(1), search: Self.timetable).draft(now: time(2))) }
        XCTAssertEqual(reloaded.drafts.count, SectionPlanDrafts.limit)
        reloaded.remove(reloaded.drafts[0].id)
        XCTAssertEqual(reloaded.drafts.count, SectionPlanDrafts.limit - 1)
    }

    func testTheFaresOfTheSectionsAddUp() {
        let eur = { (n: Decimal) in FareEstimate(amount: n, currency: "EUR") }
        XCTAssertEqual(SectionPlanModel.sum([eur(2.5), eur(3)]), eur(5.5))
        XCTAssertNil(SectionPlanModel.sum([eur(2.5), nil]), "a section without a fare: no total")
        XCTAssertNil(SectionPlanModel.sum([eur(2.5), FareEstimate(amount: 3, currency: "CHF")]))
        XCTAssertNil(SectionPlanModel.sum([]))
    }

    /// Dec 2026, "Plan in sections is slow": a section leaving at a set time is searched ahead, side by side with
    /// the one in front, and that answer is used (asked once); a guess that turns out wrong is searched again.
    @MainActor
    func testASectionLeavingAtASetTimeIsSearchedAheadOnce() async throws {
        let asked = Asked()
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(3), search: Self.recording(asked))
        model.leavesNow = false
        model.addStop()
        model.setPlace(place(1), at: 1)
        model.setMode(.car, at: 0)
        model.setLeaveAt(time(50), at: 1)
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.sections[1].route?.startTime, time(60))
        XCTAssertEqual(asked.queries.count, 2, "each section asked once")
        XCTAssertEqual(asked.queries.filter { $0.time == time(50) }.count, 1)
        // Arriving after the set time: the guess is not used, the section is searched from the arrival.
        model.setLeaveAt(time(5), at: 1)
        await model.plan(current: nil, now: time(0))
        XCTAssertEqual(model.sections[1].route?.startTime, time(20))
        XCTAssertTrue(asked.queries.contains { $0.time == time(13) && $0.mode == .transit })
    }

    /// A section towards a "Be there by" place is searched ahead too (backwards from the deadline).
    @MainActor
    func testBeThereByAtAPlaceInBetweenIsSearchedAhead() async throws {
        let asked = Asked()
        let model = SectionPlanModel(from: place(0), to: place(4), date: time(0), search: Self.recording(asked))
        model.leavesNow = false
        model.addStop()
        model.setPlace(place(2), at: 1)
        model.setArriveBy(time(120), at: 2)
        await model.plan(current: nil, now: time(-30))
        XCTAssertEqual(model.sections[1].route?.endTime, time(110), "the latest train in time")
        XCTAssertEqual(asked.queries.filter(\.arriveBy).count, 1, "the search towards the deadline is asked once")
    }

    /// The router is asked without Park & Ride or shared bikes for a section by public transport.
    func testSectionsWalkToTheirFirstStop() {
        var o = RouteOptions()
        o.firstMile = .car
        o.sharing = true
        XCTAssertTrue(o.isSlowSearch)
        XCTAssertFalse(SectionPlanModel.sectionBase(o).isSlowSearch)
    }
}

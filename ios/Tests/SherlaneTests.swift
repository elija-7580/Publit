// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// The pure parts of the Sherlane features: prices, leg times, the journey sync, usual-route timing, the tracking rules, the
/// one-time Transitous clean-up and the version notice. No network and no device state beyond a private `UserDefaults` suite.
final class SherlaneTests: XCTestCase {
    private var zagreb: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zagreb") ?? .gmt
        return calendar
    }

    private func zagrebDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
        try XCTUnwrap(zagreb.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
    }

    private func leg(
        mode: String = "BUS", start: String = "2026-12-07T06:30:00Z", end: String = "2026-12-07T07:00:00Z",
        tripId: String? = nil, fromStopId: String? = nil, toStopId: String? = nil, fromTz: String? = "Europe/Zagreb"
    ) -> SherlaneLeg {
        SherlaneLeg(
            operatorGlobalId: "gt-agency-1", mode: mode, isTransit: mode != "WALK", startTime: start, endTime: end,
            fromLat: 45.8, fromLon: 15.9, toLat: 45.81, toLon: 15.98, routeShortName: "6", routeLongName: nil,
            tripShortName: nil, fromName: "A", toName: "B", fromStopName: "A", toStopName: "B",
            fromStationGlobalId: nil, toStationGlobalId: nil, fromCountry: "HR", toCountry: "HR",
            fromTimeZone: fromTz, toTimeZone: fromTz, scheduledStartTime: nil, scheduledEndTime: nil,
            tripId: tripId, fromStopId: fromStopId, toStopId: toStopId, path: "{\"line\":\"x\"}", rentalStationId: 7)
    }

    // MARK: - Prices

    private func priceResponse(_ json: String) throws -> SherlanePriceResponse {
        try JSONDecoder().decode(SherlanePriceResponse.self, from: Data(json.utf8))
    }

    func testPriceSummaryKeepsServerTotalsAndNeverCompletesAPartialOne() throws {
        let complete = try priceResponse("""
        {"legs":[{"index":0,"state":"Covered","ticketIndex":0},{"index":1,"state":"NoTicketNeeded"}],
         "tickets":[{"index":0,"nameEn":"Zone ticket","priceState":"Priced","amount":2.20,"currency":"EUR",
           "priceAsOf":"2026-12-01","isStale":false,"purchaseOptions":[{"channel":"App"}]}],
         "totals":[{"currency":"EUR","amount":2.20}],"unknownPriceCount":0}
        """)
        XCTAssertTrue(SherlanePriceSummary.isComplete(complete))
        XCTAssertEqual(SherlanePriceSummary.totals(complete).map(\.amount), [Decimal(string: "2.20")!])
        XCTAssertEqual(SherlanePriceSummary.earliestAsOf(complete), "2026-12-01")
        XCTAssertEqual(SherlanePriceSummary.ticketLines(complete).first?.channels, ["App"])

        let partial = try priceResponse("""
        {"legs":[{"index":0,"state":"Covered"},{"index":1,"state":"NoTicketFound"}],
         "tickets":[{"index":0,"nameEn":"Zone","priceState":"Priced","amount":2.2,"currency":"EUR","priceAsOf":"2026-12-01"}],
         "totals":[{"currency":"EUR","amount":2.2}],"unknownPriceCount":1}
        """)
        XCTAssertFalse(SherlanePriceSummary.isComplete(partial), "a leg with no ticket makes the total partial")
        XCTAssertEqual(SherlanePriceSummary.legsWithoutPrice(partial), [1])
        XCTAssertEqual(SherlanePriceSummary.unknownCount(partial), 1)
    }

    func testPriceSummaryOfAnEmptyAnswerIsUnknownNotZero() throws {
        let empty = try priceResponse("{}")
        XCTAssertTrue(SherlanePriceSummary.totals(empty).isEmpty)
        XCTAssertFalse(SherlanePriceSummary.isComplete(empty))
        XCTAssertNil(SherlanePriceSummary.earliestAsOf(empty))
    }

    func testLookupFailedTicketMakesTheTotalPartialAndStaysUnpriced() throws {
        let response = try priceResponse("""
        {"legs":[{"index":0,"state":"Covered"}],
         "tickets":[{"index":0,"nameEn":"Bus","priceState":"LookupFailed"}],"totals":[],"unknownPriceCount":0}
        """)
        XCTAssertFalse(SherlanePriceSummary.isComplete(response))
        let line = try XCTUnwrap(SherlanePriceSummary.ticketLines(response).first)
        XCTAssertEqual(line.state, .lookupFailed)
        XCTAssertNil(line.amount, "a failed lookup is never a substitute price")
    }

    // MARK: - Leg times and the wire shape

    func testPlannerTimesAreWrittenAsUTCWithZ() {
        XCTAssertEqual(SherlaneDates.utc("2026-12-07T10:00:00+01:00"), "2026-12-07T09:00:00Z")
        XCTAssertEqual(SherlaneDates.utc("2026-12-07T09:00:00.500Z"), "2026-12-07T09:00:00Z")
        XCTAssertEqual(SherlaneDates.utc("not a date"), "not a date", "an unreadable time is kept as it was")
        let normalised = leg(start: "2026-12-07T10:00:00+01:00", end: "2026-12-07T10:20:00+01:00").normalised()
        XCTAssertEqual(normalised.startTime, "2026-12-07T09:00:00Z")
        XCTAssertEqual(normalised.endDate, SherlaneDates.parse("2026-12-07T09:20:00Z"))
    }

    func testPricingBodyLeavesOutThePlannerIds() throws {
        let body = try JSONEncoder().encode(leg(tripId: "trip-1", fromStopId: "s1", toStopId: "s2").forPricing)
        let text = try XCTUnwrap(String(data: body, encoding: .utf8))
        XCTAssertFalse(text.contains("tripId"))
        XCTAssertFalse(text.contains("fromStopId"))
        XCTAssertFalse(text.contains("\"path\""))
        XCTAssertFalse(text.contains("rentalStationId"))
        XCTAssertTrue(text.contains("\"operatorGlobalId\":\"gt-agency-1\""))
    }

    func testHandoffLegsParseAndAMalformedListFails() throws {
        let json = """
        [{"mode":"BUS","isTransit":true,"startTime":"2026-12-07T10:00:00+01:00","endTime":"2026-12-07T10:20:00+01:00",
          "fromLat":45.8,"fromLon":15.9,"toLat":45.81,"toLon":15.98,"fromName":"A","toName":"B","tripId":"t1"}]
        """
        let legs = try SherlaneHandoff.legs(fromJSON: json)
        XCTAssertEqual(legs.count, 1)
        XCTAssertEqual(legs.first?.startTime, "2026-12-07T09:00:00Z")
        XCTAssertEqual(legs.first?.tripId, "t1")
        XCTAssertThrowsError(try SherlaneHandoff.legs(fromJSON: "[{\"mode\":\"BUS\"}]"))
        XCTAssertThrowsError(try SherlaneHandoff.legs(fromJSON: "not json"))
    }

    // MARK: - Journey sync

    private func journey(id: Int, clientId: String?, legs: Bool = true, kind: Int = 0) -> SherlaneJourney {
        SherlaneJourney(id: id, clientId: clientId, name: "Trip \(id)", notes: nil, status: 0, startsAt: nil, endsAt: nil,
                        routeLegs: legs ? [leg()] : [], kind: kind, usualSchedule: nil, createdAt: nil, updatedAt: nil)
    }

    func testSyncPushesOnceAdoptsNewAndNeverOverwrites() {
        let mine = "6F9619FF-8B86-D011-B42D-00C04FC964FF"
        let onServer = "11111111-2222-3333-4444-555555555555"
        let plan = SherlaneJourneySync.plan(
            local: [.init(id: mine, hasLegs: true), .init(id: onServer, hasLegs: true), .init(id: "not-a-uuid", hasLegs: true)],
            server: [journey(id: 5, clientId: onServer.lowercased()), journey(id: 6, clientId: nil),
                     journey(id: 7, clientId: "99999999-9999-9999-9999-999999999999", legs: false)],
            deletedLocally: [])
        XCTAssertEqual(plan.create, [mine], "only the trip the server lacks is pushed, once")
        XCTAssertEqual(plan.adopt, [6], "a server trip with legs and no device copy is added; one without legs is not")
        XCTAssertEqual(plan.deleteRemote, [])
        XCTAssertEqual(plan.unlinked, ["not-a-uuid"])
    }

    func testSyncDeletesTheServerCopyOfATripDeletedHere() {
        let gone = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
        let plan = SherlaneJourneySync.plan(
            local: [], server: [journey(id: 9, clientId: gone.lowercased())], deletedLocally: [gone])
        XCTAssertEqual(plan.deleteRemote, [9])
        XCTAssertEqual(plan.adopt, [], "a trip deleted here is not added back")
        XCTAssertEqual(plan.create, [])
    }

    func testSyncIgnoresUsualRoutesForDatedTrips() {
        let plan = SherlaneJourneySync.plan(
            local: [], server: [journey(id: 3, clientId: nil, kind: SherlaneJourneyKind.usual)], deletedLocally: [])
        XCTAssertEqual(plan.adopt, [], "usual routes are never added to the dated trips")
        XCTAssertEqual(plan.create, [])
    }

    // MARK: - Usual routes

    private func schedule(days: Int = 1, leaveAt: String = "07:30", lead: Int = 60, notify: Bool = true) -> SherlaneUsualSchedule {
        SherlaneUsualSchedule(days: days, leaveAt: leaveAt, leadMinutes: lead, notify: notify)
    }

    func testWeekdayBitsRunMondayToSunday() {
        XCTAssertEqual(SherlaneUsualSchedule.bit(forCalendarWeekday: 2), 1, "Monday")
        XCTAssertEqual(SherlaneUsualSchedule.bit(forCalendarWeekday: 7), 32, "Saturday")
        XCTAssertEqual(SherlaneUsualSchedule.bit(forCalendarWeekday: 1), 64, "Sunday")
        XCTAssertTrue(schedule(days: 127).runs(onCalendarWeekday: 1))
    }

    func testScheduleValidityMatchesTheServerRules() {
        XCTAssertTrue(schedule().isValid)
        XCTAssertFalse(schedule(days: 0).isValid)
        XCTAssertFalse(schedule(days: 128).isValid)
        XCTAssertFalse(schedule(leaveAt: "7:30").isValid)
        XCTAssertFalse(schedule(leaveAt: "25:00").isValid)
        XCTAssertFalse(schedule(lead: 45).isValid, "the lead is 30, 60 or 120 minutes")
    }

    func testChecksAreTheLeadAndTheEveningBeforeOnRunDays() throws {
        // Sunday afternoon: the route runs on Monday only, leaves 07:30, lead 60.
        let now = try zagrebDate(2026, 12, 6, 12, 0)
        let checks = SherlaneUsualTiming.checks(for: schedule(days: 1), from: now, calendar: zagreb)
        XCTAssertEqual(checks.map(\.kind), [.eveningBefore, .beforeLeave])
        XCTAssertEqual(checks[0].fireAt, try zagrebDate(2026, 12, 6, 20, 0), "20:00 the evening before")
        XCTAssertEqual(checks[1].fireAt, try zagrebDate(2026, 12, 7, 6, 30), "leave time minus the lead")
        XCTAssertEqual(checks[1].leaveAt, try zagrebDate(2026, 12, 7, 7, 30))
    }

    func testChecksAlreadyPastAreDropped() throws {
        // Monday 07:00: this Monday's lead (06:30) and the Sunday evening (20:00) have passed; next Monday's are still ahead.
        let now = try zagrebDate(2026, 12, 7, 7, 0)
        let checks = SherlaneUsualTiming.checks(for: schedule(days: 1), from: now, calendar: zagreb)
        let nextEvening = try zagrebDate(2026, 12, 13, 20, 0)
        let nextLead = try zagrebDate(2026, 12, 14, 6, 30)
        XCTAssertEqual(checks.map(\.fireAt), [nextEvening, nextLead])
        XCTAssertTrue(SherlaneUsualTiming.checks(for: schedule(days: 0), from: now, calendar: zagreb).isEmpty)
    }

    func testEachChangeIsNotifiedOnce() throws {
        let suite = try XCTUnwrap(UserDefaults(suiteName: "SherlaneTests.\(UUID().uuidString)"))
        XCTAssertTrue(SherlaneUsualChangeLedger.markIfNew(routeID: 4, signature: "line-6-cancelled", defaults: suite))
        XCTAssertFalse(SherlaneUsualChangeLedger.markIfNew(routeID: 4, signature: "line-6-cancelled", defaults: suite))
        XCTAssertTrue(SherlaneUsualChangeLedger.markIfNew(routeID: 5, signature: "line-6-cancelled", defaults: suite))
    }

    // MARK: - Tracking rules

    func testOnlyACityRideNearItsDepartureMayBeReplacedByItself() {
        XCTAssertEqual(SherlaneTracking.rideKind(mode: "BUS", departsIn: 5 * 60), .city)
        XCTAssertEqual(SherlaneTracking.rideKind(mode: "BUS", departsIn: 40 * 60), .fixed)
        XCTAssertEqual(SherlaneTracking.rideKind(mode: "RAIL", departsIn: 0), .fixed)
        XCTAssertEqual(SherlaneTracking.rideKind(mode: "FERRY", departsIn: 0), .fixed)
        XCTAssertEqual(SherlaneTracking.rideKind(mode: "AIRPLANE", departsIn: 0), .fixed)
        XCTAssertFalse(SherlaneTracking.mayReplaceAutomatically(.fixed))
        XCTAssertTrue(SherlaneTracking.mayReplaceAutomatically(.city))
    }

    func testTrackingStopsTwoHoursAfterPlannedArrivalWithoutArriving() throws {
        let arrival = try zagrebDate(2026, 12, 7, 10, 0)
        XCTAssertFalse(SherlaneTracking.isTrackingStopped(plannedArrival: arrival, now: arrival.addingTimeInterval(119 * 60)))
        XCTAssertTrue(SherlaneTracking.isTrackingStopped(plannedArrival: arrival, now: arrival.addingTimeInterval(2 * 60 * 60)))
    }

    func testAFixedRideIsMissedOnlyAfterTheGraceOrWhenWalkedAway() throws {
        let due = try zagrebDate(2026, 12, 7, 10, 0)
        XCTAssertEqual(SherlaneTracking.fixedRideState(due: due, hasLiveData: false, walkedAway: false,
                                                       now: due.addingTimeInterval(60)), .dueWithoutLiveData)
        XCTAssertEqual(SherlaneTracking.fixedRideState(due: due, hasLiveData: false, walkedAway: false,
                                                       now: due.addingTimeInterval(16 * 60)), .missed)
        XCTAssertEqual(SherlaneTracking.fixedRideState(due: due, hasLiveData: false, walkedAway: true,
                                                       now: due.addingTimeInterval(60)), .missed)
        XCTAssertEqual(SherlaneTracking.fixedRideState(due: due, hasLiveData: true, walkedAway: true,
                                                       now: due.addingTimeInterval(60 * 60)), .onTime)
        XCTAssertEqual(SherlaneTracking.fixedRideState(due: due, hasLiveData: false, walkedAway: true,
                                                       now: due.addingTimeInterval(-60)), .onTime)
    }

    func testGetOffReminderIsOncePerRideAndOnlyAtTheAlightingStop() {
        XCTAssertTrue(SherlaneTracking.shouldSendGetOffReminder(nextStopIsAlighting: true, alreadySent: false, enabled: true))
        XCTAssertFalse(SherlaneTracking.shouldSendGetOffReminder(nextStopIsAlighting: true, alreadySent: true, enabled: true))
        XCTAssertFalse(SherlaneTracking.shouldSendGetOffReminder(nextStopIsAlighting: false, alreadySent: false, enabled: true))
        XCTAssertFalse(SherlaneTracking.shouldSendGetOffReminder(nextStopIsAlighting: true, alreadySent: false, enabled: false))
    }

    // MARK: - Transitous clean-up (P8)

    func testOnlyOurIdsSurviveTheCleanUp() {
        XCTAssertTrue(SherlaneTransitousMigration.isOurID("123"), "a map station id is all digits")
        XCTAssertTrue(SherlaneTransitousMigration.isOurID("veh:feed-7:vehicle-3"), "a live vehicle trip id")
        XCTAssertFalse(SherlaneTransitousMigration.isOurID("de-DELFI_de:09162:6"))
        XCTAssertTrue(SherlaneTransitousMigration.isOurID("gt-st-12"))
        XCTAssertTrue(SherlaneTransitousMigration.isOurID("sl-st-7"))
        XCTAssertFalse(SherlaneTransitousMigration.isOurID("de-DELFI_de:09162:6"))
        XCTAssertFalse(SherlaneTransitousMigration.isTransitousID(nil), "a place with coordinates only is kept")
    }

    func testPlacesAndConnectionsWithTransitousStopsAreDropped() {
        func place(_ id: String, _ stop: String?) -> SavedPlace {
            SavedPlace(id: id, name: id, subtitle: nil, lat: 45.8, lon: 15.9, stopId: stop)
        }
        let kept = place("kept-coords", nil)
        let oursStop = place("kept-ours", "gt-st-1")
        let transitous = place("dropped", "de-DELFI_de:09162:6")
        let connection = SavedConnection(from: transitous, to: oursStop)
        let drop = SherlaneTransitousMigration.plan(
            places: [kept, oursStop, transitous], lines: [], connections: [connection], trips: [])
        XCTAssertEqual(drop.placeIDs, ["dropped"])
        XCTAssertEqual(drop.connectionIDs, [connection.id], "a connection with one Transitous end is dropped")
        XCTAssertEqual(drop.count, 2)
    }

    func testTripsWithATransitousLegAreDroppedAndOthersKept() throws {
        let json = { (mode: String, tripId: String?, stopId: String?) -> String in
            let tripPart = tripId.map { ",\"tripId\":\"\($0)\"" } ?? ""
            let stopPart = stopId.map { ",\"stopId\":\"\($0)\"" } ?? ""
            let start = DateParsing.format(Date(timeIntervalSince1970: 1_791_360_000))
            let end = DateParsing.format(Date(timeIntervalSince1970: 1_791_360_600))
            return """
            {"mode":"\(mode)","from":{"name":"A","lat":45.8,"lon":15.9\(stopPart)},"to":{"name":"B","lat":45.81,"lon":15.98},
             "duration":10,"startTime":"\(start)","endTime":"\(end)","scheduledStartTime":"\(start)","scheduledEndTime":"\(end)",
             "realTime":false,"routeShortName":"1","legGeometry":{"points":"","precision":6,"length":0}\(tripPart)}
            """
        }
        func legObject(_ mode: String, _ tripId: String?, _ stopId: String?) throws -> Leg {
            try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json(mode, tripId, stopId).utf8))
        }
        func trip(_ id: String, _ legs: [Leg]) -> SavedTrip {
            let itinerary = Itinerary(id: id, duration: 600, startTime: legs[0].startTime, endTime: legs[0].endTime,
                                      transfers: 0, legs: legs)
            return SavedTrip(id: id, itinerary: itinerary, fromName: "A", toName: "B", savedAt: legs[0].startTime)
        }
        let transitTrip = trip("transitous", [try legObject("BUS", "de-DELFI:trip:1", "de-DELFI:stop:1")])
        let walkOnly = trip("walk", [try legObject("WALK", nil, nil)])
        let oursTrip = trip("ours", [try legObject("BUS", nil, "gt-st-9")])
        let drop = SherlaneTransitousMigration.plan(places: [], lines: [], connections: [], trips: [transitTrip, walkOnly, oursTrip])
        XCTAssertEqual(drop.tripIDs, ["transitous"])
    }

    // MARK: - Saved trip fragment and usual-route check

    func testTripFragmentIsBase64URLOfTheSavedLegs() throws {
        let fragment = SherlaneTripFragment.build([leg(tripId: "trip-1")])
        XCTAssertTrue(fragment.hasPrefix("#gttrip="))
        let encoded = String(fragment.dropFirst("#gttrip=".count))
        XCTAssertFalse(encoded.contains("+") || encoded.contains("/") || encoded.contains("="))
        var base64 = encoded.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        let data = try XCTUnwrap(Data(base64Encoded: base64))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let legs = try XCTUnwrap(object["legs"] as? [[String: Any]])
        XCTAssertEqual(legs.first?["operatorGlobalId"] as? String, "gt-agency-1")
        XCTAssertEqual(legs.first?["routeShortName"] as? String, "6")
        XCTAssertNotNil(legs.first?["path"], "a valid stored path is kept")
        XCTAssertEqual((legs.first?["from"] as? [String: Any])?["timeZone"] as? String, "Europe/Zagreb")
    }

    func testUsualStatusRequestNeedsAnAgencyIdOnEveryTransitLeg() throws {
        let route = SherlaneJourney(id: 1, clientId: nil, name: "Work", notes: nil, status: 0, startsAt: nil, endsAt: nil,
                                    routeLegs: [leg()], kind: 1, usualSchedule: nil, createdAt: nil, updatedAt: nil)
        let from = Date(timeIntervalSince1970: 1_791_360_000)
        let request = try XCTUnwrap(SherlaneUsualStatus.request(for: route, from: from, to: from.addingTimeInterval(3600)))
        XCTAssertEqual(request.legs.count, 1)
        XCTAssertEqual(request.legs.first?.operatorGlobalId, "gt-agency-1")

        var noAgency = leg()
        noAgency.operatorGlobalId = nil
        let unasked = SherlaneJourney(id: 2, clientId: nil, name: "Old", notes: nil, status: 0, startsAt: nil, endsAt: nil,
                                      routeLegs: [noAgency], kind: 1, usualSchedule: nil, createdAt: nil, updatedAt: nil)
        XCTAssertNil(SherlaneUsualStatus.request(for: unasked, from: from, to: from))
    }

    func testChangeSignatureIsEmptyWhenAllIsAsPlanned() throws {
        let calm = try JSONDecoder().decode(SherlaneUsualStatusReply.self, from: Data("""
        {"legs":[{"lineState":"Found","fromStation":{"state":"Active"},"toStation":{"state":"Active"}}]}
        """.utf8))
        XCTAssertEqual(SherlaneUsualStatus.changeSignature(calm), "")
        let changed = try JSONDecoder().decode(SherlaneUsualStatusReply.self, from: Data("""
        {"legs":[{"lineState":"NotFound","fromStation":{"state":"Replaced","successorGlobalId":"gt-st-9"},
          "toStation":{"state":"Active"}}]}
        """.utf8))
        XCTAssertEqual(SherlaneUsualStatus.changeSignature(changed), "0:line:NotFound|0:from:Replaced:gt-st-9")
    }

    // MARK: - Shop switches and orders

    func testShopOrderStatusNamesFromTheNumber() throws {
        let order = try JSONDecoder().decode(SherlaneShop.Order.self, from: Data("""
        {"id":7,"status":4,"sandbox":true,"amount":12.5,"currency":"EUR","bookingReference":"ABC"}
        """.utf8))
        XCTAssertEqual(order.statusName, "Issued")
        XCTAssertEqual(order.bookingReference, "ABC")
        let unknown = try JSONDecoder().decode(SherlaneShop.Order.self, from: Data("""
        {"id":8,"status":99}
        """.utf8))
        XCTAssertEqual(unknown.statusName, "Unknown")
    }

    // MARK: - Version notice

    func testUpdateNoticeComparesBuildNumbers() {
        let reply = SherlaneAppVersionReply(latestBuild: 60, minimumBuild: 50)
        XCTAssertEqual(SherlaneAppVersion.notice(for: reply, currentBuild: 49), .required)
        XCTAssertEqual(SherlaneAppVersion.notice(for: reply, currentBuild: 55), .available)
        XCTAssertNil(SherlaneAppVersion.notice(for: reply, currentBuild: 60))
        XCTAssertNil(SherlaneAppVersion.notice(for: SherlaneAppVersionReply(latestBuild: 0, minimumBuild: 0), currentBuild: 1))
    }
}

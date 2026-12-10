// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// The map's crowding, reliability and trip facts (Android RideFactsTest): reading the wire shapes, the wording rules (Live,
/// Usual, NoData, the AI badge) and the choice between the map's recorded figure for a change and the "≈" rule of thumb.
final class RideFactsTests: XCTestCase {
    private var decoder: JSONDecoder { TransitousClient.makeDecoder() }

    private func legJSON(_ mode: String, _ from: String, _ to: String, _ start: String, _ end: String, trip: String?,
                         extra: String = "") -> String {
        let transit = trip != nil
        let ids = transit ? #""operatorGlobalId": "gt-ag-zet", "tripGtfsId": "\#(trip!)", "routeShortName": "\#(trip!.uppercased())","# : ""
        return """
        { "mode": "\(mode)", "startTime": "2026-12-10T\(start):00Z", "endTime": "2026-12-10T\(end):00Z", "isTransit": \(transit),
          "from": { "name": "\(from)", "lat": 45.8, "lon": 15.97, "stopId": "s-\(from)" },
          "to": { "name": "\(to)", "lat": 45.81, "lon": 15.98, "stopId": "s-\(to)" }, \(ids) \(extra)
          "fromTimeZone": "Europe/Zagreb", "toTimeZone": "Europe/Zagreb", "geometry": "", "alerts": [] }
        """
    }

    /// Tram, walk, bus: the two rides are asked (indices 0 and 2).
    private func route() throws -> Itinerary {
        let legs = [legJSON("TRAM", "A", "B", "08:00", "08:10", trip: "t6"),
                    legJSON("WALK", "B", "B2", "08:10", "08:12", trip: nil),
                    legJSON("BUS", "B2", "C", "08:15", "08:30", trip: "b109")]
        let json = #"[{ "durationSeconds": 1800, "startTime": "2026-12-10T08:00:00Z", "endTime": "2026-12-10T08:30:00Z", "legs": ["#
            + legs.joined(separator: ",") + "] }]"
        return try XCTUnwrap(TransitGraphMapping.itineraries(Data(json.utf8), decoder: decoder).first)
    }

    private let statusJSON = """
    {"legs":[
      {"tripStatusKnown":true,"cancelled":false,"estimatedDepartureUtc":"2026-12-10T08:02:00Z","estimatedArrivalUtc":"2026-12-10T08:12:00Z",
       "delayMeasured":true,"skippedAtBoard":false,"skippedAtAlight":false,"reduced":true,"reducedSource":"AiNotice",
       "liveState":"Live","liveAsOfUtc":"2026-12-10T07:59:30Z","alerts":[],"timesChanged":false,
       "crowding":{"kind":"Live","level":"FewSeats","sourceName":"ZET","asOfUtc":"2026-12-10T07:59:00Z"},
       "readNotices":[{"operatorGlobalId":"gt-ag-zet","operatorName":"ZET","officialName":"ZET d.o.o.","kind":"notice","effect":"reduced",
         "scope":"listed","modes":[],"header":"Fewer trams on line 6","quotes":["Line 6 runs every 20 minutes"],"periods":[],"lines":["6"],
         "stops":[],"trains":[],"url":"https://zet.hr/n/1","ai":true,"noticeUrl":"https://zet.hr/n/1","readByAi":true,"textHidden":false,
         "noticeDate":"2026-12-09","trips":[]}],
       "generalWarnings":[{"level":"general","origin":"hak","ai":false,"category":"Road","sentence":"Road closed near B2.","header":"Roadworks"}],
       "liveObservations":[]},
      {"tripStatusKnown":true,"cancelled":true,"cancelReason":"Line 109 does not run today","cancelSource":"AiNotice",
       "delayMeasured":true,"skippedAtBoard":false,"skippedAtAlight":false,"reduced":false,"alerts":[
         {"ai":false,"header":"Detour via Savska","description":"Works","severity":"WARNING","sourceName":"ZET"}],
       "readNotices":[],"generalWarnings":[],"liveObservations":[]}],
     "reliability":{"badge":"Risky","chance":0.42,"onTimeChance":0.4,"actionable":true,"leaveEarlierSeconds":300,"spareSeconds":120,
       "recoveryUnknown":false,"firstLegHeadwayMinutes":10,
       "legs":[{"legIndex":0,"routeShortName":"6","operatorName":"ZET","state":"Habit","delay":"Late","minutesLow":2,"minutesHigh":4,
         "observations":31,"basis":"StopHour","delayBasis":"StopHour","notable":false,"cancelledOneIn":12}],
       "reasons":[{"kind":"TightTransfer","legIndex":1,"stopName":"B2","percent":61,"minutes":3,"basis":"StopHour"}],
       "transfers":[{"fromLegIndex":0,"toLegIndex":1,"stopName":"B2","marginSeconds":180,"walkSeconds":120,"state":"Read",
         "atLeastPercent":85,"risky":false,"basis":"StopHour","inboundLive":false,"outboundLive":false,
         "inboundLateMinutes":3,"inboundLateCount":4,"inboundTotal":40,"outboundEarlyCount":0,"outboundTotal":38}]}}
    """

    func testJourneyStatusGivesCrowdingFactsNotesAndTheReliabilityReadByRouteIndex() throws {
        let it = try route()
        let asked = TransitousClient.askedLegs(it)
        XCTAssertEqual(asked, [0, 2])
        let updated = try TransitGraphMapping.applyStatus(Data(statusJSON.utf8), to: it, asked: asked, decoder: decoder)

        let tram = updated.legs[0]
        XCTAssertEqual(tram.crowding?.kind, MapCrowding.live)
        XCTAssertEqual(tram.crowding?.level, "FewSeats")
        XCTAssertEqual(tram.crowding?.asOf, ISO8601DateFormatter().date(from: "2026-12-10T07:59:00Z"))
        let facts = try XCTUnwrap(tram.facts)
        XCTAssertTrue(facts.reduced && facts.reducedByAi)
        XCTAssertEqual(facts.liveState, "Live")
        let reading = try XCTUnwrap(facts.notes.first { $0.kind == RideNote.reading })
        XCTAssertTrue(reading.ai)
        XCTAssertEqual(reading.title, "Fewer trams on line 6")
        XCTAssertEqual(reading.text, "\u{201C}Line 6 runs every 20 minutes\u{201D}")
        XCTAssertEqual(reading.url, "https://zet.hr/n/1")
        XCTAssertEqual(reading.date, "2026-12-09")
        let warning = try XCTUnwrap(facts.notes.first { $0.kind == RideNote.warning })
        XCTAssertFalse(warning.ai)
        XCTAssertEqual(warning.title, "Roadworks")

        let bus = updated.legs[2]
        XCTAssertEqual(bus.cancelled, true)
        XCTAssertEqual(bus.facts?.cancelByAi, true)
        XCTAssertEqual(bus.facts?.cancelReason, "Line 109 does not run today")
        // The agency's own alert goes to the leg's alerts, not the AI notes.
        XCTAssertTrue((bus.alerts ?? []).contains { $0.headerText == "Detour via Savska" })
        XCTAssertNil(updated.legs[1].facts)

        let r = try XCTUnwrap(updated.reliability)
        XCTAssertEqual(r.badge, "Risky")
        XCTAssertTrue(r.actionable)
        XCTAssertEqual(r.habit(of: 0)?.legIndex, 0)
        XCTAssertEqual(r.reasons.first?.legIndex, 2)
        let t = try XCTUnwrap(r.transfer(into: 2))
        XCTAssertEqual(t.fromLeg, 0)
        XCTAssertEqual(t.atLeastPercent, 85)
    }

    func testVehicleTripFactsSaySkipsAssumedDatesOldLiveDataAndApproximateTimes() throws {
        let trip = Data("""
        {"found":true,"routeShortName":"6","routeType":"Tram","hasRealtime":true,"cancelled":false,"timeZone":"Europe/Zagreb",
         "serviceDateCertain":false,"serviceDaysUnconfirmed":false,"realtimeExpired":true,"alertsLoaded":true,"reduced":false,
         "crowding":{"kind":"Live","level":"StandingRoom","sourceName":"ZET"},
         "alerts":[{"ai":true,"header":"Stop closed","description":"Closed for works","noticeUrl":"http://zet.hr/n/2"}],
         "readNotices":[],
         "stops":[
          {"stationId":1,"name":"A","sequence":1,"scheduledArrivalUtc":"2026-12-10T08:00:00Z","scheduledDepartureUtc":"2026-12-10T08:00:00Z",
           "delaySeconds":120,"skipped":false},
          {"stationId":2,"name":"B","sequence":2,"scheduledArrivalUtc":"2026-12-10T08:05:00Z","scheduledDepartureUtc":"2026-12-10T08:05:00Z",
           "skipped":true,"skipSource":"AiNotice"},
          {"stationId":3,"name":"C","sequence":3,"scheduledArrivalUtc":"2026-12-10T08:10:00Z","scheduledDepartureUtc":"2026-12-10T08:10:00Z",
           "scheduleIsApproximate":true,"estimatedArrivalUtc":"2026-12-10T08:13:00Z","skipped":false}]}
        """.utf8)
        var stations: [Int: TransitGraphMapping.StationWire] = [:]
        for (id, name) in [(1, "A"), (2, "B"), (3, "C")] {
            stations[id] = try decoder.decode(TransitGraphMapping.StationWire.self,
                                              from: Data(#"{"id":\#(id),"name":"\#(name)","latitude":45.8,"longitude":15.97}"#.utf8))
        }
        let leg = try XCTUnwrap(TransitGraphMapping.vehicleTrip(trip, id: "veh:zet:v1", stations: stations, decoder: decoder).legs.first)
        XCTAssertEqual(leg.crowding?.level, "StandingRoom")
        let facts = try XCTUnwrap(leg.facts)
        XCTAssertTrue(facts.dateAssumed)
        XCTAssertTrue(facts.realtimeExpired)
        XCTAssertEqual(facts.skippedStopsByAi, ["B"])
        XCTAssertTrue(facts.skippedStops.isEmpty)
        // The AI alert is a note with the badge; an http link is never offered.
        XCTAssertEqual(facts.notes.count, 1)
        XCTAssertTrue(facts.notes[0].ai)
        XCTAssertNil(facts.notes[0].url)
        // Old live data: the times are the timetable's, and the approximate time is marked.
        XCTAssertEqual(leg.endTime, ISO8601DateFormatter().date(from: "2026-12-10T08:10:00Z"))
        XCTAssertEqual(leg.startTime, ISO8601DateFormatter().date(from: "2026-12-10T08:00:00Z"))
        XCTAssertEqual(leg.to.approximate, true)
        XCTAssertFalse(leg.realTime)
    }

    func testBoardRowsAndVehiclesCarryCrowdingAndAnAiCancellation() throws {
        let rows = try decoder.decode([TransitGraphMapping.DepartureWire].self, from: Data("""
        [{"tripId":"t","routeName":"6","direction":"Borongaj","scheduledDepartureUtc":"2026-12-10T08:00:00Z","isCancelled":true,
          "cancelReason":"Fewer trams","cancelSource":"AiNotice","skippedHere":false,"delayMeasured":true,"alerts":[],
          "crowding":{"kind":"Usual","level":"Full","sourceName":"ZET","dayKind":"Weekday","localHour":8,"timeZone":"Europe/Zagreb",
            "daysRecorded":20,"daysWithLevel":14,"lookbackDays":28},
          "readNotices":[]}]
        """.utf8))
        let station = try decoder.decode(TransitGraphMapping.StationWire.self, from: Data("""
        { "id": 7, "name": "A", "latitude": 45.8, "longitude": 15.97 }
        """.utf8))
        let row = try XCTUnwrap(TransitGraphMapping.board(rows, station: station, zone: "Europe/Zagreb", decoder: decoder).stopTimes.first)
        XCTAssertEqual(row.crowding?.kind, MapCrowding.usual)
        XCTAssertEqual(row.crowding?.daysWithLevel, 14)
        XCTAssertEqual(row.facts?.cancelByAi, true)
        XCTAssertEqual(row.facts?.cancelReason, "Fewer trams")

        let vehicles = try TransitGraphMapping.liveVehicles(Data("""
        [{"feedId":"zet","vehicleId":"v1","routeType":"Tram","routeShortName":"6","isRealtime":true,"latitude":45.8,"longitude":15.97,
          "crowding":{"kind":"Live","level":"ManySeats","sourceName":"ZET"}}]
        """.utf8), decoder: decoder)
        XCTAssertEqual(vehicles.first?.crowding?.level, "ManySeats")
    }

    func testPlanAnswerReadsBothShapesAndPutsActingReadingsOnTheirAgencysRides() throws {
        let leg = legJSON("TRAM", "A", "B", "08:00", "08:10", trip: "t6",
                          extra: #""isCancelled": true, "cancelReason": "Line 6 not running", "cancelSource": "AiNotice", "reduced": false,"#)
        let itinerary = #"{"durationSeconds":600,"startTime":"2026-12-10T08:00:00Z","endTime":"2026-12-10T08:10:00Z","legs":["# + leg + "]}"
        let bare = try TransitGraphMapping.itineraries(Data("[\(itinerary)]".utf8), decoder: decoder)
        XCTAssertEqual(bare.count, 1)
        XCTAssertEqual(bare.first?.legs.first?.facts?.cancelByAi, true)
        let object = #"{"itineraries":["# + itinerary + #"],"aiActedNotices":[
            {"operatorGlobalId":"gt-ag-zet","operatorName":"ZET","officialName":"","kind":"notice","effect":"line-not-running",
             "header":"Line 6 not running","quotes":["No trams on line 6"],"url":"https://zet.hr/n/3","ai":true},
            {"operatorGlobalId":"gt-ag-other","operatorName":"Other","kind":"notice","effect":"detour","header":"Elsewhere","quotes":[],"ai":true}]}"#
        let withNotices = try TransitGraphMapping.itineraries(Data(object.utf8), decoder: decoder)
        let notes = try XCTUnwrap(withNotices.first?.legs.first?.facts?.notes)
        XCTAssertEqual(notes.map(\.title), ["Line 6 not running"])
        XCTAssertEqual(notes.first?.url, "https://zet.hr/n/3")
    }

    // MARK: Wording

    func testCrowdingWordsNameTheirSourceAndNeverAPercentage() {
        XCTAssertEqual(RideWords.crowding(MapCrowding(kind: "Live", level: "FewSeats", sourceName: "ZET")), "Few seats free (ZET's live data)")
        XCTAssertEqual(RideWords.crowding(MapCrowding(kind: "Usual", level: "Full", sourceName: "ZET", daysRecorded: 20, daysWithLevel: 14)),
                       "Usually very full at this hour (14 of 20 days, ZET)")
        // A Usual without its day counts, or a level this build does not know, says nothing.
        XCTAssertNil(RideWords.crowding(MapCrowding(kind: "Usual", level: "Full", sourceName: "ZET")))
        XCTAssertNil(RideWords.crowding(MapCrowding(kind: "Live", level: "Overflowing", sourceName: "ZET")))
        XCTAssertFalse(RideWords.crowding(MapCrowding(kind: "Live", level: "Full", sourceName: "ZET"))!.contains("%"))
    }

    func testHabitsAreRecordedFactsAndNoDataIsSaidAsSuch() {
        let habit = LegDelayFact(legIndex: 0, delay: "Late", minutesLow: 2, minutesHigh: 4, observations: 31, cancelledOneIn: 12,
                                 operatorName: "ZET")
        XCTAssertEqual(RideWords.habit(habit), ["Usually 2–4 min late (31 runs)", "Cancelled about 1 in 12 (ZET's live data)"])
        XCTAssertEqual(RideWords.habit(LegDelayFact(legIndex: 0, state: "NotEnoughHistory")), ["Not enough history yet"])
        XCTAssertEqual(RideWords.badge(DelayFacts(badge: "NoData")), "Not enough history yet")
        // Not actionable: no badge and no reasons (the server's one decision).
        XCTAssertNil(RideWords.badge(DelayFacts(badge: "Risky", actionable: false)))
        XCTAssertTrue(RideWords.reasons(DelayFacts(badge: "Risky", actionable: false, reasons: [ReliabilityReason(kind: "ThinData")])).isEmpty)
    }

    func testAiNotesCarryTheBadgeTheWarningAndOnlyAnHttpsLink() {
        XCTAssertEqual(RideWords.aiBadge, "AI")
        XCTAssertEqual(RideWords.aiWarning, "Read by AI and may be wrong")
        let reading = RideNote(kind: RideNote.reading, title: "Fewer trams", ai: true, source: "ZET")
        XCTAssertEqual(RideWords.aiWarning(reading, formattedDate: nil), "Read by AI from ZET's notice, may be wrong:")
        XCTAssertEqual(RideWords.aiWarning(reading, formattedDate: "9 Dec 2026"), "Read by AI from ZET's notice of 9 Dec 2026, may be wrong:")
        XCTAssertEqual(RideWords.aiWarning(RideNote(kind: RideNote.alert, title: "x", ai: true), formattedDate: nil), "Read by AI and may be wrong")
        XCTAssertNil(RideWords.safeLink("http://zet.hr/n"))
        XCTAssertEqual(RideWords.safeLink(" https://zet.hr/n ")?.absoluteString, "https://zet.hr/n")
        let lines = RideWords.legFacts(LegFacts(cancelReason: "No trams", cancelByAi: true, dateAssumed: true))
        XCTAssertEqual(lines.first?.ai, true)
        XCTAssertEqual(lines.last?.ai, false)
    }

    // MARK: The chance of a change

    private func changes(_ it: Itinerary) -> [SmartRouting.Change] {
        SmartRouting.changes(it, at: it.startTime.addingTimeInterval(-600), walkModel: .prior, extraSeconds: 0, learned: nil,
                             traffic: { _ in nil })
    }

    func testAChangeTakesTheMapsRecordedFigureWhenItReadOne() throws {
        var it = try route()
        it.reliability = DelayFacts(badge: "UsuallyOk", transfers: [TransferFact(fromLeg: 0, toLeg: 2, state: "Read", atLeastPercent: 85)])
        let c = try XCTUnwrap(changes(it).first)
        XCTAssertTrue(c.isMeasured)
        XCTAssertFalse(c.isEstimate)
        XCTAssertEqual(c.percent, 85)
    }

    func testAChangeKeepsTheRuleOfThumbWithoutAFigure() throws {
        // No read at all, and a read with no chance (Frequent): the "≈" estimate stands, the fact is kept for its words.
        XCTAssertEqual(try changes(route()).first?.isEstimate, true)
        var it = try route()
        let frequent = TransferFact(fromLeg: 0, toLeg: 2, state: "Frequent", headwayMinutes: 5)
        it.reliability = DelayFacts(badge: "Reliable", transfers: [frequent])
        let c = try XCTUnwrap(changes(it).first)
        XCTAssertTrue(c.isEstimate)
        XCTAssertEqual(c.fact, frequent)
        XCTAssertEqual(RideWords.transfer(frequent), ["Runs every 5 min: a missed one is soon followed by the next"])
    }

    func testACancelledRideIsNeverGivenTheMapsFigure() throws {
        var it = try route()
        it.legs[2].cancelled = true
        it.reliability = DelayFacts(badge: "Risky", transfers: [TransferFact(fromLeg: 0, toLeg: 2, state: "Read", atLeastPercent: 90)])
        let c = try XCTUnwrap(changes(it).first)
        XCTAssertTrue(c.isEstimate)
        XCTAssertEqual(c.percent, 1)
    }

    func testAiActsIsSentOnTheMapCallsThatTakeIt() {
        XCTAssertEqual(TransitousClient.aiActs, URLQueryItem(name: "aiacts", value: "1"))
    }
}

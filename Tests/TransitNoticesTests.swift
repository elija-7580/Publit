// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// The map's notices as the app reads them (Android TransitNoticesTest): a station's notices by agency, an agency's whole list,
/// the general events around a point, and the trips and periods of an AI reading. Absence stays absence: a stale source is
/// kept (it says it could not check), a group with nothing to say is left out, an unread date is no date.
final class TransitNoticesTests: XCTestCase {
    private var decoder: JSONDecoder { TransitousClient.makeDecoder() }

    private let stationJSON = """
    [{"operatorGlobalId":"gt-ag-zet","operatorName":"ZET","officialName":"ZET d.o.o.","sourceName":"zet.hr",
      "lastSuccessAt":"2026-12-10T07:00:00Z","isStale":false,"timeZone":"Europe/Zagreb","credit":"Notices: zet.hr",
      "readNotices":[{"operatorGlobalId":"gt-ag-zet","operatorName":"ZET","officialName":"ZET d.o.o.","kind":"notice",
        "effect":"extra-service","scope":"listed","modes":[],"header":"Extra trams for the market","quotes":["Line 5 runs extra"],
        "periods":[{"startUtc":"2026-12-12T07:00:00Z","endUtc":"2026-12-12T19:00:00Z","allDay":false}],
        "openFrom":[{"startUtc":"2026-12-20T23:00:00Z","allDay":true}],"timeZone":"Europe/Zagreb",
        "lines":["5"],"stops":[],"trains":[],"ai":true,"readByAi":true,"textHidden":false,"level":"line",
        "noticeUrl":"https://zet.hr/n/9","noticeDate":"2026-12-09","noticeId":"42",
        "trips":[{"lineName":"5","headsign":"Dubrava","mode":"Tram","hereStopName":"Trg","hereDepartureUtc":"2026-12-12T09:05:00Z",
                  "hereTimeGiven":true,"timeZone":"Europe/Zagreb","moreDays":2},
                 {"lineName":"5","headsign":"Prečko","mode":"Tram","hereStopName":"Trg","hereTimeGiven":false,
                  "timeZone":"Europe/Zagreb","moreDays":0}]}],
      "textHidden":false,"hiddenNoticeCount":0,
      "items":[{"header":"Works on Savska","description":"Short","fullText":"Trams 4 and 9 run via Vodnikova.",
                "url":"https://zet.hr/works","publishedAt":"2026-12-08T23:00:00Z","notTiedToOneAgency":false,
                "readEffects":["detour","detour"],"level":"agency","origin":"website","ai":false},
               {"header":"Works on Savska","description":"Short","publishedAt":"2026-12-08T23:00:00Z","ai":false},
               {"header":"  ","description":"","ai":false}]},
     {"operatorGlobalId":"gt-ag-hzpp","operatorName":"HŽPP","sourceName":"hzpp.hr","isStale":true,"items":[],"readNotices":[]},
     {"operatorGlobalId":"gt-ag-empty","operatorName":"Quiet","sourceName":"quiet.hr","isStale":false,"items":[],"readNotices":[]}]
    """

    func testStationNoticesKeepTheAgencysWordsTheAiReadingsAndStaleSources() throws {
        let wire = try decoder.decode([TransitGraphMapping.AgencyNoticesWire].self, from: Data(stationJSON.utf8))
        let groups = TransitGraphMapping.noticeGroups(wire)
        // The quiet source has nothing to say and is left out; the stale one stays.
        XCTAssertEqual(groups.map(\.operatorGlobalId), ["gt-ag-zet", "gt-ag-hzpp"])

        let zet = groups[0]
        XCTAssertEqual(zet.sourceName, "zet.hr")
        XCTAssertEqual(zet.credit, "Notices: zet.hr")
        // The same notice twice (title alone, then with its text) is one, with the longer text; a notice with no words goes.
        XCTAssertEqual(zet.notices.count, 1)
        let notice = zet.notices[0]
        XCTAssertEqual(notice.kind, RideNote.notice)
        XCTAssertFalse(notice.ai)
        XCTAssertEqual(notice.title, "Works on Savska")
        XCTAssertEqual(notice.text, "Trams 4 and 9 run via Vodnikova.")
        XCTAssertEqual(notice.url, "https://zet.hr/works")
        XCTAssertEqual(notice.level, "agency")
        // 23:00 UTC on the 8th is 00:00 on the 9th in Zagreb: the printed day is the 9th.
        XCTAssertEqual(notice.date, "2026-12-09")
        XCTAssertEqual(notice.effects, ["detour", "detour"])
        XCTAssertEqual(RideWords.readEffects(notice.effects), "Read by AI as: Detour")

        let reading = try XCTUnwrap(zet.readings.first)
        XCTAssertTrue(reading.ai)
        XCTAssertEqual(reading.kind, RideNote.reading)
        XCTAssertEqual(reading.title, "Extra trams for the market")
        XCTAssertEqual(reading.level, "line")
        XCTAssertEqual(reading.operatorGlobalId, "gt-ag-zet")
        XCTAssertEqual(reading.timeZone, "Europe/Zagreb")
        let periods = try XCTUnwrap(reading.periods)
        XCTAssertEqual(periods.count, 2)
        XCTAssertNotNil(periods[0].end)
        XCTAssertNil(periods[1].end, "a period the notice gives no end for stays open")
        XCTAssertTrue(periods[1].allDay)
        let trips = try XCTUnwrap(reading.trips)
        XCTAssertEqual(trips.count, 2)
        XCTAssertTrue(trips[0].timeGiven)
        XCTAssertEqual(trips[0].departure, ISO8601DateFormatter().date(from: "2026-12-12T09:05:00Z"))
        XCTAssertEqual(trips[0].moreDays, 2)
        XCTAssertFalse(trips[1].timeGiven)
        XCTAssertNil(trips[1].departure, "no time is filled in where the notice gives none")

        let stale = groups[1]
        XCTAssertTrue(stale.isStale)
        XCTAssertTrue(stale.notices.isEmpty)
        XCTAssertEqual(RideWords.staleGroup(hasNotices: false), "Couldn't check this agency's notices lately.")
    }

    func testAnAddedTripWithoutATimeSaysSo() {
        let given = NoticeTrip(line: "5", headsign: "Dubrava", stopName: "Trg", departure: Date(timeIntervalSince1970: 0),
                               timeGiven: true, timeZone: "Europe/Zagreb", moreDays: 2)
        XCTAssertEqual(RideWords.noticeTrip(given, time: "10:05"), "Added trip: 5 → Dubrava, 10:05 at Trg (and on 2 more days)")
        let missing = NoticeTrip(line: "5", headsign: nil, stopName: nil, departure: nil, timeGiven: false, timeZone: nil, moreDays: 0)
        XCTAssertEqual(RideWords.noticeTrip(missing, time: nil), "Added trip: 5, time not given")
        XCTAssertNil(RideWords.tripTime(missing))
        // A time is never shown for a trip whose notice gives none, even if one is passed.
        XCTAssertEqual(RideWords.noticeTrip(missing, time: "10:05"), "Added trip: 5, time not given")
    }

    func testAPeriodNamesAZoneOtherThanThePhonesAndAnOpenOneSaysFrom() throws {
        let zagreb = try XCTUnwrap(TimeZone(identifier: "Europe/Zagreb"))
        let lisbon = try XCTUnwrap(TimeZone(identifier: "Europe/Lisbon"))
        // 12 Dec 2026 07:00 UTC = 08:00 in Zagreb (CET, GMT+1).
        let start = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-12T07:00:00Z"))
        let open = NoticePeriod(start: start, end: nil, allDay: false)
        let away = RideWords.periodText(open, zone: "Europe/Zagreb", device: lisbon)
        XCTAssertTrue(away.hasSuffix("(GMT+1)"), away)
        XCTAssertTrue(away.hasPrefix("In force from "), away)
        let home = RideWords.periodText(open, zone: "Europe/Zagreb", device: zagreb)
        XCTAssertFalse(home.contains("GMT"), home)
        // No zone: the phone's is used and its offset is named, never a silent guess.
        let unknown = RideWords.periodText(open, zone: nil, device: zagreb)
        XCTAssertTrue(unknown.hasSuffix("(GMT+1)"), unknown)
        // A whole day ends exclusive at the next midnight: one day is that day alone.
        let dayStart = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-11T23:00:00Z"))
        let oneDay = NoticePeriod(start: dayStart, end: dayStart.addingTimeInterval(86_400), allDay: true)
        XCTAssertEqual(RideWords.periodText(oneDay, zone: "Europe/Zagreb", device: zagreb), Fmt.dayLabel(dayStart, tz: "Europe/Zagreb"))
    }

    func testAgencyListSaysWhetherItsNoticesAreReadAtAll() throws {
        let none = #"{"operatorGlobalId":"gt-ag-x","operatorName":"X","officialName":"X Ltd","hasSource":false,"truncated":false,"groups":[]}"#
        let w = try decoder.decode(TransitGraphMapping.AgencyNoticeListWire.self, from: Data(none.utf8))
        let list = TransitGraphMapping.agencyNoticeList(w, asked: "gt-ag-x")
        XCTAssertFalse(list.hasSource)
        XCTAssertTrue(list.groups.isEmpty)
        XCTAssertEqual(list.officialName, "X Ltd")

        let full = "{\"operatorGlobalId\":\"gt-ag-zet\",\"operatorName\":\"ZET\",\"hasSource\":true,\"truncated\":true,\"groups\":"
            + stationJSON + "}"
        let all = TransitGraphMapping.agencyNoticeList(
            try decoder.decode(TransitGraphMapping.AgencyNoticeListWire.self, from: Data(full.utf8)), asked: "gt-ag-zet")
        XCTAssertTrue(all.hasSource && all.truncated)
        XCTAssertEqual(all.groups.count, 2)
    }

    func testGeneralEventsAreWarningsNamingTheirKindAndTheAiMark() throws {
        let json = """
        {"events":[
          {"warning":{"level":"general","origin":"general","ai":true,"noticeId":7,"noticeUrl":"https://hak.hr/e/7","category":"Road",
                      "sentence":"Road closed on DC56 at Lozovac, until 15 Dec, may cause delays","header":"Roadworks DC56"},
           "latitude":43.8,"longitude":15.9},
          {"warning":{"level":"general","origin":"general","ai":false,"noticeId":8,"noticeUrl":"http://hak.hr/e/8","category":"Weather",
                      "sentence":"Strong wind may cause delays"}},
          {"warning":{"level":"general","origin":"general","ai":false,"noticeId":9,"category":"Other","sentence":"  "}}]}
        """
        let notes = TransitGraphMapping.generalEventNotes(
            try decoder.decode(TransitGraphMapping.GeneralEventsWire.self, from: Data(json.utf8)))
        XCTAssertEqual(notes.count, 2)
        XCTAssertEqual(notes[0].kind, RideNote.warning)
        XCTAssertTrue(notes[0].ai)
        XCTAssertEqual(notes[0].title, "Roadworks DC56")
        XCTAssertEqual(notes[0].text, "Road closed on DC56 at Lozovac, until 15 Dec, may cause delays")
        XCTAssertEqual(notes[0].source, "Roads")
        XCTAssertEqual(notes[0].url, "https://hak.hr/e/7")
        XCTAssertFalse(notes[1].ai)
        XCTAssertEqual(notes[1].title, "Strong wind may cause delays")
        XCTAssertNil(notes[1].url, "only an https link is kept")
        XCTAssertEqual(notes[1].source, "Weather")
    }

    func testInstantsWithoutAnOffsetAreUtcAndUnreadableOnesAreNil() {
        XCTAssertEqual(TransitGraphMapping.instant("2026-12-10T08:00:00"), ISO8601DateFormatter().date(from: "2026-12-10T08:00:00Z"))
        XCTAssertEqual(TransitGraphMapping.instant("2026-12-10T09:00:00+01:00"), ISO8601DateFormatter().date(from: "2026-12-10T08:00:00Z"))
        XCTAssertNil(TransitGraphMapping.instant("soon"))
        XCTAssertNil(TransitGraphMapping.instant(nil))
        XCTAssertNil(TransitGraphMapping.publishedDay("not a date", zone: "Europe/Zagreb"))
        XCTAssertEqual(TransitGraphMapping.publishedDay("2026-12-09T00:00:00Z", zone: nil), "2026-12-09")
    }
}

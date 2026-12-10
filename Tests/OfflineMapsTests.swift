// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
#if canImport(SQLite3)
import SQLite3
#endif
@testable import Publit

/// Offline maps (10.12.2026): the catalogue, updates, download checks, the offline decision and the offline timetable.
final class OfflineMapsTests: XCTestCase {
    private let catalogue = """
    [{"id":"hr","displayName":"Croatia","sizeBytes":1000,"builtUtc":"2026-12-01T03:00:00","packVersion":1,"mapEnabled":true,
      "hasRouting":true,"scheduleEnabled":true,"scheduleSizeBytes":200,"scheduleBuiltUtc":"2026-12-02T04:00:00Z",
      "scheduleSha256":"ABCDEF","countryId":3,"somethingNew":1},
     {"id":"si","displayName":"Slovenia","sizeBytes":0,"builtUtc":"0001-01-01T00:00:00","packVersion":1,"mapEnabled":true,
      "scheduleEnabled":false,"scheduleSizeBytes":null,"scheduleBuiltUtc":null,"scheduleSha256":""},
     {"id":"../x","displayName":"Bad","sizeBytes":5,"builtUtc":"2026-12-01T00:00:00Z","packVersion":1,"mapEnabled":true}]
    """

    private func iso(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    func testCatalogueParsesLeniently() throws {
        let list = try MapPacks.parseCatalogue(Data(catalogue.utf8))
        XCTAssertEqual(list.map(\.id), ["hr", "si"])
        // No zone means UTC; the year 1 is "never built".
        XCTAssertEqual(list[0].mapBuilt, iso("2026-12-01T03:00:00Z"))
        XCTAssertEqual(list[0].scheduleBuilt, iso("2026-12-02T04:00:00Z"))
        XCTAssertTrue(list[0].mapDownloadable && list[0].scheduleDownloadable)
        XCTAssertNil(list[1].mapBuilt)
        XCTAssertFalse(list[1].mapDownloadable || list[1].scheduleDownloadable)
        XCTAssertThrowsError(try MapPacks.parseCatalogue(Data("{}".utf8)))
    }

    private func entry(mapBuilt: String = "2026-12-01T00:00:00Z", scheduleBuilt: String = "2026-12-01T00:00:00Z", sha: String? = "aa") -> MapPackEntry {
        MapPackEntry(id: "hr", displayName: "Croatia", sizeBytes: 1000, builtUtc: mapBuilt, packVersion: 1, mapEnabled: true,
                     scheduleEnabled: true, scheduleSizeBytes: 200, scheduleBuiltUtc: scheduleBuilt, scheduleSha256: sha)
    }

    func testUpdatesFollowTheCatalogue() {
        let e = entry()
        // The iPhone downloads timetables only.
        XCTAssertEqual(MapPacks.partsToDownload(e, installed: nil), [.schedule])
        XCTAssertEqual(MapPacks.partsToDownload(e, installed: nil, wantsMap: true), [.map, .schedule])
        XCTAssertEqual(MapPacks.status(e, installed: nil), .available)
        let have = MapPacks.installed(e, old: nil, parts: [.schedule])
        XCTAssertEqual(MapPacks.status(e, installed: have), .installed)
        XCTAssertEqual(MapPacks.partsToDownload(entry(sha: "bb"), installed: have), [.schedule])
        XCTAssertEqual(MapPacks.partsToDownload(entry(sha: "AA"), installed: have), [])
        let noHash = MapPacks.installed(entry(sha: nil), old: nil, parts: [.schedule])
        XCTAssertEqual(MapPacks.partsToDownload(entry(scheduleBuilt: "2026-12-03T00:00:00Z", sha: nil), installed: noHash), [.schedule])
        XCTAssertEqual(MapPacks.status(entry(sha: "bb"), installed: have), .updateAvailable)
        XCTAssertEqual(MapPacks.status(nil, installed: have), .installed)
        XCTAssertEqual(MapPacks.downloadBytes(e, parts: [.schedule]), 200)
    }

    func testDownloadsAreChecked() {
        XCTAssertEqual(MapPackValidation.size(1000, expected: 1000), .ok)
        XCTAssertEqual(MapPackValidation.size(999, expected: 1000), .incomplete)
        let hash = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824" // SHA-256 of "hello"
        XCTAssertEqual(MapPackValidation.sha256(hash, expected: hash.uppercased()), .ok)
        XCTAssertEqual(MapPackValidation.sha256(hash, expected: "00"), .damaged)
        XCTAssertEqual(MapPackValidation.sha256(hash, expected: ""), .ok)
        XCTAssertEqual(MapPackValidation.hex([UInt8]([0x00, 0xab, 0xff])), "00abff")
    }

    func testOfflineOnlyWhenReallyOffline() {
        XCTAssertEqual(OfflineDecision.board(failedWithoutAnswer: true, deviceOffline: false, packHolds: true), .showError)
        XCTAssertEqual(OfflineDecision.board(failedWithoutAnswer: false, deviceOffline: true, packHolds: true), .showError)
        XCTAssertEqual(OfflineDecision.board(failedWithoutAnswer: true, deviceOffline: true, packHolds: true), .usePack)
        XCTAssertEqual(OfflineDecision.board(failedWithoutAnswer: true, deviceOffline: true, packHolds: false), .noPack)
    }

    private let zagreb = TimeZone(identifier: "Europe/Zagreb")!

    private func boarding(_ trip: Int64, _ start: Int, seq: Int = 0, first: Int = 0, last: Int = 3, loop: Bool = false, exact: Bool = true) -> ScheduleBoarding {
        ScheduleBoarding(tripId: trip, serviceId: 1, startTime: start, depOffset: 0, seq: seq, firstSeq: first, lastSeq: last,
                         routeShortName: "6", routeLongName: "Črnomerec – Sopot", routeType: 0, headsign: "Sopot",
                         firstName: "Črnomerec", lastName: "Sopot", loop: loop, exactTime: exact)
    }

    func testTimetableBoardInThePlacesZone() {
        // Wednesday 9 Dec 2026, 22:30 in Zagreb.
        let from = iso("2026-12-09T21:30:00Z")
        let weekdays = ScheduleService(id: 1, mask: 0b0011111, startDate: 20261201, endDate: 20261231)
        let rows = [boarding(1, 22 * 3600 + 40 * 60), boarding(2, 24 * 3600 + 30 * 60), boarding(3, 22 * 3600 + 45 * 60, seq: 3), boarding(4, 10 * 3600)]
        let out = ScheduleBoard.departures(rows, services: [1: weekdays], exceptions: [:], zone: zagreb, from: from,
                                           until: from.addingTimeInterval(4 * 3600), limit: 10)
        XCTAssertEqual(out.map(\.tripId), [1, 2])
        XCTAssertEqual(out[0].at, iso("2026-12-09T21:40:00Z"))
        XCTAssertEqual(out[1].at, iso("2026-12-09T23:30:00Z"))
        XCTAssertEqual(out[0].direction, "Črnomerec → Sopot")
    }

    func testCalendarAndClockChange() {
        let weekdays = ScheduleService(id: 1, mask: 0b0011111, startDate: 20261201, endDate: 20261231)
        let saturday = ServiceDay(year: 2026, month: 12, day: 12)
        XCTAssertFalse(ScheduleBoard.runsOn(weekdays, day: saturday, exceptions: [:]))
        XCTAssertTrue(ScheduleBoard.runsOn(weekdays, day: saturday, exceptions: [1: [20261212: true]]))
        XCTAssertFalse(ScheduleBoard.runsOn(weekdays, day: ServiceDay(year: 2026, month: 12, day: 25), exceptions: [1: [20261225: false]]))
        // 29 Mar 2026, clocks forward: the service day starts at noon (summer time) less 12 h, 22:00 UTC the day before.
        XCTAssertEqual(ScheduleBoard.serviceDayStart(ServiceDay(year: 2026, month: 3, day: 29), zone: zagreb), iso("2026-03-28T22:00:00Z"))
        XCTAssertEqual(ScheduleBoard.direction(boarding(1, 0, loop: true)), "Črnomerec ↻")
        XCTAssertEqual(ScheduleBoard.direction(boarding(1, 0, first: 0, last: 0)), "Sopot")
    }

    func testPackStates() {
        let meta = SchedulePackMeta(values: ["schema_version": "1", "window_start": "2026-12-01", "window_end": "2026-12-31", "time_zone": "Europe/Zagreb"])
        XCTAssertEqual(ScheduleBoard.state(meta, today: ServiceDay(year: 2027, month: 1, day: 1)), .ok)
        XCTAssertEqual(ScheduleBoard.state(meta, today: ServiceDay(year: 2027, month: 1, day: 2)), .expired)
        var noZone = meta; noZone.timeZone = nil
        XCTAssertEqual(ScheduleBoard.state(noZone, today: nil), .needsUpdate)
        var newer = meta; newer.schemaVersion = "2"
        XCTAssertEqual(ScheduleBoard.state(newer, today: nil), .unreadable)
    }

    #if canImport(SQLite3)
    /// The reader against a tiny `schedule.sqlite` in schema 1, built here as TransitGraph's schedule pack builder writes it.
    func testReaderOnATinyPack() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-schedule-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        let sql = """
        CREATE TABLE pack_meta(key TEXT PRIMARY KEY, value TEXT);
        CREATE TABLE station(id INTEGER PRIMARY KEY, onestop_id TEXT, name TEXT, lat REAL, lon REAL);
        CREATE TABLE place_label(id INTEGER PRIMARY KEY, name TEXT);
        CREATE TABLE route(id INTEGER PRIMARY KEY, short_name TEXT, long_name TEXT, route_type INTEGER);
        CREATE TABLE pattern(id INTEGER PRIMARY KEY, route_id INTEGER, headsign TEXT, stop_count INTEGER);
        CREATE TABLE pattern_stop(pattern_id INTEGER, seq INTEGER, place_id INTEGER, is_station INTEGER, arr_offset INTEGER,
          dep_offset INTEGER, pickup INTEGER, dropoff INTEGER, timepoint INTEGER NOT NULL DEFAULT 1, PRIMARY KEY(pattern_id, seq)) WITHOUT ROWID;
        CREATE TABLE service(id INTEGER PRIMARY KEY, mask INTEGER, start_date INTEGER, end_date INTEGER);
        CREATE TABLE service_exception(service_id INTEGER, date INTEGER, added INTEGER);
        CREATE TABLE trip(id INTEGER PRIMARY KEY, pattern_id INTEGER, service_id INTEGER, start_time INTEGER, unconfirmed INTEGER DEFAULT 0);
        INSERT INTO pack_meta VALUES ('schema_version','1'),('country_iso','HR'),('built_utc','2026-12-08T02:00:00Z'),
          ('window_start','2026-12-08'),('window_end','2027-01-07'),('time_zone','Europe/Zagreb');
        INSERT INTO station VALUES (10,'s-u2-a','Trg',45.81,15.97),(11,'s-u2-b','Savski most',45.78,15.95);
        INSERT INTO place_label VALUES (-5,'Ljubljana');
        INSERT INTO route VALUES (1,'14','',0);
        INSERT INTO pattern VALUES (1,1,'Savski most',3);
        INSERT INTO pattern_stop VALUES (1,0,10,1,0,0,0,0,1),(1,1,11,1,600,600,0,0,0),(1,2,-5,0,1200,1200,0,0,1);
        INSERT INTO service VALUES (1,127,20261201,20270131);
        INSERT INTO service_exception VALUES (1,20261225,0);
        INSERT INTO trip VALUES (100,1,1,28800,0),(101,1,1,32400,1);
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)

        let reader = SchedulePackReader(url: url)
        let meta = try reader.meta()
        XCTAssertEqual(meta.timeZone, "Europe/Zagreb")
        XCTAssertEqual(meta.windowEnd, 20270107)
        XCTAssertEqual(try reader.station(id: 10)?.name, "Trg")
        XCTAssertEqual(try reader.station(onestopId: "s-u2-b")?.id, 11)
        XCTAssertNil(try reader.station(id: 99))
        XCTAssertEqual(try reader.stations(minLat: 45, minLon: 15, maxLat: 46, maxLon: 16).count, 2)

        let from = iso("2026-12-10T06:00:00Z") // 07:00 in Zagreb
        let rows = try reader.boardRows(stationId: 11, days: ScheduleBoard.serviceDays(from: from, zone: zagreb))
        let out = ScheduleBoard.departures(rows.boardings, services: rows.services, exceptions: rows.exceptions, zone: zagreb,
                                           from: from, until: from.addingTimeInterval(4 * 3600), limit: 10)
        XCTAssertEqual(out.map(\.tripId), [100, 101])
        XCTAssertEqual(out[0].at, iso("2026-12-10T07:10:00Z"))
        XCTAssertEqual(out[0].direction, "Trg → Ljubljana")
        XCTAssertTrue(out[0].approximate)
        XCTAssertTrue(out[1].unconfirmed)

        // Christmas is removed by an exception.
        let xmas = iso("2026-12-25T06:00:00Z")
        let none = try reader.boardRows(stationId: 11, days: ScheduleBoard.serviceDays(from: xmas, zone: zagreb))
        XCTAssertTrue(ScheduleBoard.departures(none.boardings, services: none.services, exceptions: none.exceptions, zone: zagreb,
                                               from: xmas, until: xmas.addingTimeInterval(4 * 3600), limit: 10).isEmpty)
    }
    #endif
}

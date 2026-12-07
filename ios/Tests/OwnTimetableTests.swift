// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// Own GTFS timetables (#171): CSV reading, import of the tiny fixture (Tests/Fixtures/gtfs_mini;
/// also zipped with deflate as gtfs_mini.zip), and departures with times past midnight and calendar exceptions.
final class OwnTimetableTests: XCTestCase {
    private var fixtures: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")
    }
    private let berlin = TimeZone(identifier: "Europe/Berlin")!

    private static let files = ["agency.txt", "stops.txt", "routes.txt", "calendar.txt", "calendar_dates.txt", "trips.txt", "stop_times.txt"]

    /// The fixture as a stored (uncompressed) archive: Linux has no Compression framework for deflate.
    private func zip(leaving out: String? = nil) throws -> Data {
        try ZipWriter.archive(Self.files.filter { $0 != out }.map {
            ZipWriter.Entry(name: "gtfs/" + $0, data: try Data(contentsOf: fixtures.appendingPathComponent("gtfs_mini/" + $0)))
        })
    }

    private func index() throws -> OwnFeedIndex {
        try GTFSImport.index(zip: zip(), id: "mini", source: "https://example.org/gtfs_mini.zip",
                             now: Date(timeIntervalSince1970: 0))
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = berlin
        return cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func departures(_ index: OwnFeedIndex, stop name: String, from: Date, hours: Double = 3) -> [StopTime] {
        let stops = index.stops.indices.filter { index.stops[$0].name == name }
        return index.departures(at: stops, from: from, until: from.addingTimeInterval(hours * 3600), perStop: 20)
    }

    // MARK: CSV

    func testCSVReadsQuotesByteOrderMarkAndLineEnds() {
        let text = "\u{FEFF}a,b,c\r\n1,\"x, \"\"y\"\"\",  z  \r\n\r\n2,\"multi\nline\",\n3,,\"\"\r"
        var rows: [[String?]] = []
        GTFSCSV.forEachRow(Data(text.utf8), columns: ["c", "a", "b", "missing"]) { rows.append($0) }
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0], ["z", "1", "x, \"y\"", nil])
        XCTAssertEqual(rows[1], [nil, "2", "multi\nline", nil])
        XCTAssertEqual(rows[2], [nil, "3", nil, nil])
        XCTAssertEqual(GTFSCSV.header(Data(text.utf8)), ["a", "b", "c"])
    }

    func testGTFSTimesPastMidnightAndDates() {
        XCTAssertEqual(GTFSValue.seconds("08:00:00"), 8 * 3600)
        XCTAssertEqual(GTFSValue.seconds("25:10:00"), 25 * 3600 + 600)
        XCTAssertEqual(GTFSValue.seconds(" 7:05:30"), 7 * 3600 + 330)
        XCTAssertNil(GTFSValue.seconds("08:61:00"))
        XCTAssertNil(GTFSValue.seconds("8.00"))
        XCTAssertNil(GTFSValue.seconds(nil))
        XCTAssertEqual(GTFSValue.date("20261231"), 20261231)
        XCTAssertNil(GTFSValue.date("2026-12-31"))
        XCTAssertNil(GTFSValue.date("20261332"))
        XCTAssertEqual(GTFSValue.color("#ff0000"), "FF0000")
        XCTAssertNil(GTFSValue.color("red"))
        XCTAssertEqual(GTFSValue.mode(routeType: 3), "BUS")
        XCTAssertEqual(GTFSValue.mode(routeType: 900), "TRAM")
        XCTAssertEqual(GTFSValue.mode(routeType: 109), "SUBURBAN")
        XCTAssertEqual(GTFSValue.mode(routeType: 2), "RAIL")
    }

    // MARK: Import

    #if canImport(Compression)
    func testReadsTheDeflatedZip() throws {
        let deflated = try Data(contentsOf: fixtures.appendingPathComponent("gtfs_mini.zip"))
        let index = try GTFSImport.index(zip: deflated, id: "mini", source: "gtfs_mini.zip")
        XCTAssertEqual(index.feed.tripCount, 3)
        XCTAssertEqual(index.feed.validUntil, 20261231)
    }
    #endif

    func testImportsTheFixture() throws {
        let index = try index()
        let feed = index.feed
        XCTAssertEqual(feed.name, "Mini \"Bus\" Lines, Test")
        XCTAssertEqual(feed.timeZone, "Europe/Berlin")
        XCTAssertEqual(feed.stopCount, 2, "P1 and S2 have departures; S3 is only where trips end")
        XCTAssertEqual(feed.routeCount, 2)
        XCTAssertEqual(feed.tripCount, 3)
        XCTAssertEqual(feed.validFrom, 20261101)
        XCTAssertEqual(feed.validUntil, 20261231)
        XCTAssertEqual(index.maxSeconds, 25 * 3600 + 300)
        // A platform without a name takes its station's; quoted names keep their comma.
        XCTAssertEqual(Set(index.stops.map(\.name)), ["Hauptplatz", "Kirche", "Endstation, Süd"])
        XCTAssertFalse(feed.hasExpired(now: date(2026, 12, 1, 12)))
        XCTAssertTrue(feed.hasExpired(now: date(2027, 1, 2, 12)))
    }

    func testDepartureOnAWeekday() throws {
        let list = departures(try index(), stop: "Hauptplatz", from: date(2026, 12, 1, 7))
        XCTAssertEqual(list.count, 1)
        let st = try XCTUnwrap(list.first)
        XCTAssertEqual(st.departureTime, date(2026, 12, 1, 8))
        XCTAssertEqual(st.scheduledDepartureTime, date(2026, 12, 1, 8))
        XCTAssertEqual(st.headsign, "Endstation, Süd")
        XCTAssertEqual(st.mode, "BUS")
        XCTAssertEqual(st.routeShortName, "7")
        XCTAssertEqual(st.routeColor, "FF0000")
        XCTAssertEqual(st.place.track, "2")
        XCTAssertEqual(st.place.tz, "Europe/Berlin")
        XCTAssertEqual(st.ownTimetable, "Mini \"Bus\" Lines, Test")
        XCTAssertFalse(st.realTime)
        XCTAssertEqual(st.place.stopId, "own:mini:P1")
        XCTAssertEqual(st.place.parentId, "own:mini:STA")
        XCTAssertTrue(OwnTimetables.isOwn(stopId: st.place.stopId ?? ""))
    }

    func testTimesPastMidnightBelongToThePreviousServiceDay() throws {
        // T2 leaves Kirche at 24:30 on Tuesday 1 December: Wednesday 00:30.
        let list = departures(try index(), stop: "Kirche", from: date(2026, 12, 2, 0))
        XCTAssertEqual(list.map(\.departureTime), [date(2026, 12, 2, 0, 30)])
        // No headsign in trips.txt: the last stop names the direction.
        XCTAssertEqual(list.first?.headsign, "Endstation, Süd")
        XCTAssertEqual(list.first?.tripTo?.name, "Endstation, Süd")
    }

    func testCalendarExceptionsRemoveAndAddDays() throws {
        let index = try index()
        // Thursday 24 December runs; Friday 25 December is removed in calendar_dates.txt.
        XCTAssertEqual(departures(index, stop: "Hauptplatz", from: date(2026, 12, 24, 7)).count, 1)
        XCTAssertEqual(departures(index, stop: "Hauptplatz", from: date(2026, 12, 25, 7)).count, 0)
        // Saturday: no weekday service.
        XCTAssertEqual(departures(index, stop: "Hauptplatz", from: date(2026, 12, 5, 7)).count, 0)
        // The night bus runs only on 31 December (added date), at 25:05: 1 January, 01:05.
        let night = departures(index, stop: "Hauptplatz", from: date(2027, 1, 1, 0))
        XCTAssertEqual(night.map(\.departureTime), [date(2027, 1, 1, 1, 5)])
        XCTAssertEqual(night.first?.headsign, "Nacht\"bus\"")
        XCTAssertEqual(night.first?.mode, "TRAM")
        XCTAssertEqual(night.first?.routeShortName, "Nachtlinie", "no short name: the long name is the badge")
        XCTAssertEqual(departures(index, stop: "Hauptplatz", from: date(2026, 12, 31, 0, 30), hours: 2).count, 0)
    }

    func testNoDeparturesWhereTripsOnlyEnd() throws {
        XCTAssertTrue(departures(try index(), stop: "Endstation, Süd", from: date(2026, 12, 1, 0), hours: 24).isEmpty)
    }

    func testStopsNearAPlace() throws {
        let index = try index()
        let near = index.stops(near: LatLon(lat: 48.1001, lon: 11.5001), radius: 100)
        XCTAssertEqual(near.map { index.stops[$0].name }, ["Hauptplatz"])
        XCTAssertEqual(index.stops(near: LatLon(lat: 48.1001, lon: 11.5001), radius: 2000).count, 3)
    }

    func testIndexSurvivesJSON() throws {
        let index = try index()
        let copy = try JSONDecoder().decode(OwnFeedIndex.self, from: JSONEncoder().encode(index))
        XCTAssertEqual(copy.feed, index.feed)
        XCTAssertEqual(departures(copy, stop: "Hauptplatz", from: date(2026, 12, 1, 7)).count, 1)
    }

    func testRefusesWhatIsNoTimetable() throws {
        XCTAssertThrowsError(try GTFSImport.index(zip: Data("hello".utf8), id: "x", source: "x.zip")) {
            XCTAssertEqual($0 as? GTFSImport.Failure, .notZip)
        }
        let noTrips = try zip(leaving: "trips.txt")
        XCTAssertThrowsError(try GTFSImport.index(zip: noTrips, id: "x", source: "x.zip")) {
            XCTAssertEqual($0 as? GTFSImport.Failure, .missing("trips.txt"))
        }
        XCTAssertThrowsError(try GTFSImport.index(zip: Data(count: GTFSImport.maxZipBytes + 1), id: "x", source: "x.zip")) {
            XCTAssertEqual($0 as? GTFSImport.Failure, .tooLarge)
        }
        XCTAssertEqual(GTFSImport.fallbackName("https://example.org/data/gtfs.zip"), "gtfs")
    }

    func testOnlyHTTPSAddresses() throws {
        XCTAssertEqual(try OwnTimetableStore.address(" example.org/gtfs.zip ").absoluteString, "https://example.org/gtfs.zip")
        XCTAssertEqual(try OwnTimetableStore.address("https://example.org/a.zip").host, "example.org")
        for bad in ["http://example.org/gtfs.zip", "ftp://example.org/x.zip", "file:///tmp/x.zip", "https://"] {
            XCTAssertThrowsError(try OwnTimetableStore.address(bad), bad) {
                XCTAssertEqual($0 as? OwnTimetableStore.Failure, .notHTTPS)
            }
        }
    }

    // MARK: Boards

    func testGroupsWithNetworkDeparturesOpenWithTheNetworkStop() throws {
        let own = departures(try index(), stop: "Hauptplatz", from: date(2026, 12, 1, 7))[0]
        var network = own
        network.place = Place(name: "Hauptplatz", stopId: "net-1", parentId: "net-station", lat: 48.1002, lon: 11.5002,
                              tz: "Europe/Berlin", departure: own.departureTime.addingTimeInterval(60), scheduledArrival: nil,
                              scheduledDeparture: own.departureTime.addingTimeInterval(60), track: nil, scheduledTrack: nil)
        network.ownTimetable = nil
        let groups = OwnTimetables.networkFirst(StopGrouping.group([own, network], around: nil, separatePoles: false))
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].id, "net-station")
        XCTAssertEqual(groups[0].departures.count, 2)
        // A stop with only own departures keeps its own ID.
        XCTAssertTrue(OwnTimetables.isOwn(stopId: OwnTimetables.networkFirst(StopGrouping.group([own], around: nil))[0].id))
        XCTAssertEqual(OwnTimetables.atStation([own], stopId: "net-station", name: "Hauptplatz").count, 1)
        XCTAssertEqual(OwnTimetables.atStation([own], stopId: "net-station", name: "Kirche").count, 0)
    }

    @MainActor
    func testStoreImportsKeepsAndRemovesAFile() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("own-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("gtfs_mini.zip")
        try zip().write(to: file)
        let store = OwnTimetableStore(directory: dir.appendingPathComponent("store"))
        XCTAssertTrue(store.feeds.isEmpty)
        let feed = try await store.add(file: file)
        XCTAssertEqual(feed.source, "gtfs_mini.zip")
        XCTAssertEqual(store.feeds.map(\.id), [feed.id])
        // A fresh start reads the list and, on the first query, the index.
        let again = OwnTimetableStore(directory: dir.appendingPathComponent("store"))
        XCTAssertEqual(again.feeds, [feed])
        let list = await again.departures(near: LatLon(lat: 48.1001, lon: 11.5001), radius: 300, from: date(2026, 12, 1, 7))
        XCTAssertEqual(list.map(\.departureTime), [date(2026, 12, 1, 8)])
        again.remove(feed)
        XCTAssertTrue(again.feeds.isEmpty)
        XCTAssertTrue(OwnTimetableStore(directory: dir.appendingPathComponent("store")).feeds.isEmpty)
        let none = await again.departures(near: LatLon(lat: 48.1001, lon: 11.5001), radius: 300, from: date(2026, 12, 1, 7))
        XCTAssertTrue(none.isEmpty)
    }
}

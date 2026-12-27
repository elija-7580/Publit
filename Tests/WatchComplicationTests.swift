// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// The "Next departure" complication on the Apple Watch (#222): its stops, line filter, trip countdown and links.
final class WatchComplicationTests: XCTestCase {
    private let t0 = 1_791_360_000.0   // Wednesday 7 Oct 2026, 10:00 in Vienna

    private func time(_ minutes: Int) -> Date { Date(timeIntervalSince1970: t0 + Double(minutes) * 60) }
    private func iso(_ m: Int) -> String { DateParsing.format(time(m)) }

    private func place(_ name: String, id: String, dep: Int? = nil) -> String {
        var s = "{\"name\":\"\(name)\",\"stopId\":\"\(id)\",\"lat\":48.2,\"lon\":16.37"
        if let dep { s += ",\"departure\":\"\(iso(dep))\",\"scheduledDeparture\":\"\(iso(dep))\"" }
        return s + "}"
    }

    private func decodePlace(_ json: String) throws -> Place {
        try TransitousClient.makeDecoder().decode(Place.self, from: Data(json.utf8))
    }

    private func leg(_ mode: String, line: String?, start: Int, end: Int) throws -> Leg {
        let ride = mode == "WALK" ? "" : ",\"tripId\":\"trip-\(start)\",\"routeShortName\":\"\(line ?? "")\",\"headsign\":\"Airport\""
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data("""
        {"mode":"\(mode)","from":\(place("From \(start)", id: "f\(start)", dep: start)),"to":\(place("To \(end)", id: "t\(end)")),
         "duration":\((end - start) * 60),"startTime":"\(iso(start))","endTime":"\(iso(end))",
         "scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))","realTime":false\(ride),
         "legGeometry":{"points":"","precision":6,"length":0}}
        """.utf8))
    }

    private func savedTrip(_ id: String, _ legs: [Leg]) -> SavedTrip {
        let it = Itinerary(id: "it-\(id)", duration: Int(legs[legs.count - 1].endTime.timeIntervalSince(legs[0].startTime)),
                           startTime: legs[0].startTime, endTime: legs[legs.count - 1].endTime,
                           transfers: max(0, legs.filter(\.isTransit).count - 1), legs: legs)
        return SavedTrip(id: id, itinerary: it, fromName: "Home", toName: "Work \(id)", savedAt: time(-60))
    }

    private func stop(_ id: String?, name: String) -> SavedPlace {
        SavedPlace(id: id ?? name, name: name, subtitle: nil, lat: 48.2, lon: 16.37, stopId: id)
    }

    // MARK: Lines for the presets

    func testTheLinesThatRunMostComeFirst() {
        let seen: [(line: String, direction: String?)] = [("13A", "Hauptbahnhof"), ("U1", "Leopoldau"), ("U1", "Leopoldau"),
                                                          ("U1", "Oberlaa"), ("13A", "Hauptbahnhof"), ("U1", "Leopoldau"), (" ", nil)]
        let top = ComplicationLine.top(seen, limit: 2)
        XCTAssertEqual(top, [ComplicationLine(line: "U1", direction: "Leopoldau"), ComplicationLine(line: "13A", direction: "Hauptbahnhof")])
    }

    func testEqualCountsKeepTheBoardOrder() {
        let top = ComplicationLine.top([("S1", nil), ("S2", ""), ("S3", "Airport")], limit: 5)
        XCTAssertEqual(top.map(\.line), ["S1", "S2", "S3"])
        XCTAssertNil(top[1].direction, "an empty direction means any direction")
    }

    // MARK: Line and direction filter

    /// Only the rectangular board marks cancellations. The small slots and their tap
    /// targets must use the same filtered departures, in both preview and timeline.
    func testCompactBoardsNeverCountDownToACancelledDeparture() throws {
        var cancelled = try XCTUnwrap(StopTime(leg: leg("BUS", line: "13A", start: 1, end: 9)))
        cancelled.cancelled = true
        var skipped = try XCTUnwrap(StopTime(leg: leg("BUS", line: "13A", start: 2, end: 10)))
        skipped.place.cancelled = true
        let other = try XCTUnwrap(StopTime(leg: leg("BUS", line: "42", start: 3, end: 11)))
        let next = try XCTUnwrap(StopTime(leg: leg("BUS", line: "13A", start: 4, end: 12)))
        let rows = [cancelled, skipped, other, next].map(WidgetDeparture.init)
        let compact = ComplicationFilter(line: "13A", direction: "Airport", showsCancellations: false)
        let board = ComplicationFilter(line: "13A", direction: "Airport", showsCancellations: true)
        XCTAssertEqual(rows.filter(compact.includes).map(\.tripId), [next.tripId])
        XCTAssertTrue(rows.dropLast().filter(compact.includes).isEmpty)
        XCTAssertEqual(rows.filter(board.includes).map(\.cancelled), [true, true, false])
    }

    func testFilterByLineIgnoresCaseAndSpaces() {
        XCTAssertTrue(ComplicationFilter.matches(line: "S 1", direction: "Airport", wantLine: "s  1", wantDirection: nil))
        XCTAssertFalse(ComplicationFilter.matches(line: "S2", direction: "Airport", wantLine: "S1", wantDirection: nil))
        XCTAssertTrue(ComplicationFilter.matches(line: "S2", direction: nil, wantLine: nil, wantDirection: nil), "no filter: everything")
        XCTAssertTrue(ComplicationFilter.matches(line: "S2", direction: nil, wantLine: "  ", wantDirection: ""), "blank fields do not filter")
    }

    func testNearestComplicationFiltersBeforeItsTenRowLimit() throws {
        let rows = try (1...11).map { minute -> StopTime in
            let ride = try leg("BUS", line: minute == 11 ? "13A" : "42", start: minute, end: minute + 10)
            return try XCTUnwrap(StopTime(leg: ride))
        }
        let here = LatLon(lat: 48.2, lon: 16.37)
        let groups = [StopGroup(id: "A", name: "A", coordinate: here, stopIds: ["A"], departures: rows, distance: 0)]
        let filter = ComplicationFilter(line: "13A", direction: nil, showsCancellations: false)
        let board = NearbyBoard.merge(favorites: [], nearby: groups, here: here, limit: 1, now: time(0), keep: filter.includes)
        XCTAssertEqual(board.first?.departures.map(\.tripId), ["trip-11"])
    }

    func testWidgetGraceEndsBeforeLimitingAndSchedulesEveryExpiry() throws {
        let rows = try (0...30).map { minute in
            try XCTUnwrap(StopTime(leg: leg("BUS", line: "13A", start: minute, end: minute + 10)))
        }
        let now = time(0).addingTimeInterval(30)
        let here = LatLon(lat: 48.2, lon: 16.37)
        let groups = [StopGroup(id: "A", name: "A", coordinate: here, stopIds: ["A"], departures: rows, distance: 0)]
        let board = NearbyBoard.merge(favorites: [], nearby: groups, here: here, limit: 1, now: now)
        XCTAssertEqual(board.first?.departures.first?.tripId, "trip-1")
        XCTAssertEqual(board.first?.departures.last?.tripId, "trip-10")
        let dates = WidgetDeparture.expiries(rows.map(WidgetDeparture.init), after: now.addingTimeInterval(-1))
        XCTAssertEqual(dates.first, now, "the first departure was still visible at load time")
        XCTAssertEqual(dates.last, time(30).addingTimeInterval(30), "the last entry must also expire without a reload")
    }

    func testWatchReplacesExpiredGroupsBeforeLimitingStops() throws {
        let rows = try (1...7).map { minute in
            try XCTUnwrap(StopTime(leg: leg("BUS", line: "13A", start: minute, end: minute + 10)))
        }
        let groups = rows.map {
            StopGroup(id: $0.tripId, name: $0.place.name, coordinate: $0.place.coordinate,
                      stopIds: [], departures: [$0], distance: nil)
        }
        XCTAssertEqual(WatchBoard.nearby(groups, at: time(0)).count, 6)
        XCTAssertEqual(WatchBoard.nearby(groups, at: time(7)).map(\.id), ["trip-7"])
    }

    func testFilterByDirectionNamesItAnywhere() {
        XCTAssertTrue(ComplicationFilter.matches(line: "U1", direction: "Wien Oberlaa", wantLine: "U1", wantDirection: "oberlaa"))
        XCTAssertTrue(ComplicationFilter.matches(line: "12", direction: "Zürich Hardbrücke", wantLine: nil, wantDirection: "Zurich Hardbrucke"))
        XCTAssertFalse(ComplicationFilter.matches(line: "U1", direction: "Leopoldau", wantLine: "U1", wantDirection: "Oberlaa"))
        XCTAssertFalse(ComplicationFilter.matches(line: "U1", direction: nil, wantLine: "U1", wantDirection: "Oberlaa"))
    }

    // MARK: Departure links

    func testDepartureLinkRoundTrips() throws {
        let ref = DepartureRef(tripId: "20261007_10:00_de-DELFI|S1 x", stopId: "de:9162:6:40:81", stopName: "München Hbf",
                               lat: 48.14, lon: 11.56, time: time(5))
        let back = try XCTUnwrap(DepartureRef(url: ref.url))
        XCTAssertEqual(back, ref)
        XCTAssertEqual(ref.url.scheme, "publit")
        XCTAssertEqual(ref.url.host, "departure")
        XCTAssertNil(DeepLink(url: ref.url), "the iPhone's links do not take it for one of theirs")
    }

    func testDepartureLinkPreservesSlashesAndLiteralPercentEscapes() {
        for id in ["route/part/2", "x%20y", "A/B%2FC ?#"] {
            let ref = DepartureRef(tripId: id, stopId: nil, stopName: "A", lat: 48, lon: 16, time: nil)
            XCTAssertEqual(DepartureRef(url: ref.url), ref)
        }
    }

    func testDepartureLinkWithoutStopOrTime() throws {
        let ref = DepartureRef(tripId: "T1", stopId: nil, stopName: "Karlsplatz", lat: 48.2, lon: 16.37, time: nil)
        XCTAssertEqual(DepartureRef(url: ref.url), ref)
    }

    func testWidgetStopAndSavedTripLinksDecodeOpaqueIDsOnce() throws {
        for id in ["route/part/2", "x%20y", "A/B%2FC ?#"] {
            for link in [DeepLink.stop(id: id, name: "A", lat: 48, lon: 16), .trip(id), .tripTickets(id), .ticket(id)] {
                XCTAssertEqual(DeepLink(url: link.url), link)
                XCTAssertEqual(DeepLink(url: ShareLinks.web(link)), link)
            }
        }
        let oldStop = try XCTUnwrap(URL(string: "publit://stop/legacy/a?lat=48&lon=16"))
        XCTAssertEqual(DeepLink(url: oldStop), .stop(id: "legacy/a", name: "legacy/a", lat: 48, lon: 16))
    }

    func testBrokenDepartureLinksAreIgnored() throws {
        XCTAssertNil(DepartureRef(url: try XCTUnwrap(URL(string: "publit://departure/T1?name=X&lat=200&lon=16"))))
        XCTAssertNil(DepartureRef(url: try XCTUnwrap(URL(string: "publit://departure/T1?name=X"))))
        XCTAssertNil(DepartureRef(url: try XCTUnwrap(URL(string: "publit://departure?name=X&lat=48&lon=16"))))
        XCTAssertNil(DepartureRef(url: try XCTUnwrap(URL(string: "publit://stop/T1?name=X&lat=48&lon=16"))))
        let late = try XCTUnwrap(DepartureRef(url: try XCTUnwrap(URL(string: "publit://departure/T1?name=X&lat=48&lon=16&t=1e30"))))
        XCTAssertNil(late.time, "an impossible time is dropped, the link still opens")
    }

    // MARK: Where you get on

    func testBoardingIndexByStopIdThenName() throws {
        let stops = try [place("A", id: "a", dep: 0), place("B", id: "b1", dep: 2), place("C", id: "c", dep: 4)].map(decodePlace)
        XCTAssertEqual(DepartureRef.boardingIndex(stops: stops, stopId: "b1", name: "nothing", time: nil), 1)
        XCTAssertEqual(DepartureRef.boardingIndex(stops: stops, stopId: "b2", name: "B", time: nil), 1, "another platform of the same station")
        XCTAssertEqual(DepartureRef.boardingIndex(stops: stops, stopId: nil, name: "C", time: nil), 2)
        XCTAssertNil(DepartureRef.boardingIndex(stops: stops, stopId: "x", name: "X", time: nil))
    }

    func testBoardingIndexOnALoopTakesTheCallAtThatTime() throws {
        let stops = try [place("Ring", id: "r", dep: 0), place("B", id: "b", dep: 5), place("Ring", id: "r", dep: 10)].map(decodePlace)
        XCTAssertEqual(DepartureRef.boardingIndex(stops: stops, stopId: "r", name: "Ring", time: time(9)), 2)
        XCTAssertEqual(DepartureRef.boardingIndex(stops: stops, stopId: "r", name: "Ring", time: time(1)), 0)
    }

    // MARK: Trip under way

    func testNextRideCountsDownUntilItLeaves() {
        let trip = ComplicationTrip(id: "t", toName: "Work", start: time(0), end: time(40), legs: [
            ComplicationLeg(line: "U1", mode: "SUBWAY", headsign: "Leopoldau", fromName: "Karlsplatz", departure: time(5), arrival: time(15), tz: nil),
            ComplicationLeg(line: "13A", mode: "BUS", headsign: nil, fromName: "Praterstern", departure: time(20), arrival: time(35), tz: nil),
        ])
        XCTAssertEqual(trip.nextLeg(at: time(0))?.line, "U1")
        XCTAssertEqual(trip.nextLeg(at: time(5).addingTimeInterval(20))?.line, "U1", "half a minute of grace")
        XCTAssertEqual(trip.nextLeg(at: time(6))?.line, "13A")
        XCTAssertNil(trip.nextLeg(at: time(25)), "after the last ride: the arrival")
    }

    func testTripUnderWayRule() {
        func trip(_ id: String, _ start: Int, _ end: Int) -> ComplicationTrip {
            ComplicationTrip(id: id, toName: id, start: time(start), end: time(end), legs: [])
        }
        let data = ComplicationData(stops: [], trips: [trip("soon", 20, 50), trip("later", 120, 150)], activeTripId: nil)
        XCTAssertNil(data.tripUnderWay(now: time(-20)), "more than half an hour ahead")
        XCTAssertEqual(data.tripUnderWay(now: time(-5))?.id, "soon")
        XCTAssertNil(data.tripUnderWay(now: time(60)))
        var started = data
        started.activeTripId = "later"
        XCTAssertEqual(started.tripUnderWay(now: time(0))?.id, "later", "the trip started by hand goes first")
        XCTAssertEqual(started.tripUnderWay(now: time(151))?.id, nil, "until it has arrived")
    }

    // MARK: From the iPhone's snapshot

    func testCancelledTripCannotTakeOverTheComplication() throws {
        var cancelled = try leg("BUS", line: "13A", start: 5, end: 15)
        cancelled.cancelled = true
        let trip = savedTrip("a", [cancelled])
        let next = savedTrip("b", [try leg("BUS", line: "42", start: 10, end: 20)])
        let snap = WatchSnapshot(sentAt: time(0), trips: [trip, next], activeTripId: trip.id)
        let data = snap.complicationData(lines: [:], now: time(0))
        XCTAssertEqual(data.trips.map(\.id), [next.id])
        XCTAssertNil(data.activeTripId)
        XCTAssertEqual(data.tripUnderWay(now: time(0))?.id, next.id)
    }

    func testSnapshotGivesStopsLinesAndTrips() throws {
        let walk = try leg("WALK", line: nil, start: 0, end: 4)
        let ride = try leg("SUBWAY", line: "U1", start: 5, end: 15)
        let snap = WatchSnapshot(sentAt: time(0), trips: [savedTrip("a", [walk, ride]), savedTrip("b", [try leg("BUS", line: "13A", start: 60, end: 70)])],
                                 activeTripId: "b",
                                 places: [stop("s1", name: "Karlsplatz"), stop(nil, name: "Somewhere"), stop("s1", name: "Twice"),
                                          stop("s2", name: "Praterstern")])
        let lines = ["s1": [ComplicationLine(line: "U1", direction: "Leopoldau")]]
        let data = snap.complicationData(lines: lines, now: time(0))
        XCTAssertEqual(data.stops.map(\.name), ["Karlsplatz", "Praterstern"], "stops with an ID, each once, in the saved order")
        XCTAssertEqual(data.stops.first?.lines, lines["s1"])
        XCTAssertEqual(data.stops.last?.lines, [])
        XCTAssertEqual(data.activeTripId, "b")
        XCTAssertEqual(data.trips.map(\.id), ["b", "a"], "the started trip first")
        let a = try XCTUnwrap(data.trips.last)
        XCTAssertEqual(a.legs.map(\.line), ["U1"], "rides only, no walks")
        XCTAssertEqual(a.legs.first?.fromName, "From 5")
        XCTAssertEqual(a.legs.first?.departure, time(5))
        XCTAssertEqual(data.tripUnderWay(now: time(0))?.id, "b")
    }

    func testStoreWritesOnlyWhatChanged() throws {
        let name = "publit.tests.complication.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(ComplicationStore.read(from: defaults), .empty)
        let data = ComplicationData(stops: [ComplicationStop(stopId: "s1", name: "Karlsplatz", lat: 48.2, lon: 16.37)],
                                    trips: [], activeTripId: nil)
        XCTAssertTrue(ComplicationStore.write(data, to: defaults))
        XCTAssertFalse(ComplicationStore.write(data, to: defaults), "the same data again: no redraw")
        XCTAssertEqual(ComplicationStore.read(from: defaults), data)
        XCTAssertFalse(ComplicationStore.write(data, to: nil), "no App Group: nothing written")
        XCTAssertEqual(ComplicationStore.read(from: nil), .empty)
    }
}

/// The complication falls back to where the watch app last found the watch (it often gets no fix itself).
final class ComplicationPositionTests: XCTestCase {
    func testLastPositionIsKeptForThreeHours() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "complication-position-test"))
        defaults.removePersistentDomain(forName: "complication-position-test")
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNil(ComplicationStore.lastPosition(now: t0, from: defaults))
        ComplicationStore.notePosition(LatLon(lat: 48.2085, lon: 16.3721), at: t0, to: defaults)
        let p = ComplicationStore.lastPosition(now: t0.addingTimeInterval(3600), from: defaults)
        XCTAssertEqual(p?.lat ?? 0, 48.2085, accuracy: 1e-9)
        XCTAssertNil(ComplicationStore.lastPosition(now: t0.addingTimeInterval(4 * 3600), from: defaults))
        // Nonsense is not stored.
        ComplicationStore.notePosition(LatLon(lat: 200, lon: 0), at: t0, to: defaults)
        XCTAssertNotNil(ComplicationStore.lastPosition(now: t0, from: defaults))
    }
}

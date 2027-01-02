// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// Planning without a network, on a made-up valley (tools/offline/tests/make_fixture.py): bus 1 Almdorf → Talstadt
/// hourly, train R 5 on to Bergstadt ten minutes later, bus 9 all the way but slower, a night bus at 24:30.
final class OfflineTimetableTests: XCTestCase {
    private final class Token {}

    private func fixture() throws -> URL {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        let url = bundle.url(forResource: "offline_mini", withExtension: "timetable", subdirectory: "Fixtures")
            ?? bundle.url(forResource: "offline_mini", withExtension: "timetable")
        #else
        let url = Bundle(for: Token.self).url(forResource: "offline_mini", withExtension: "timetable")
        #endif
        return try XCTUnwrap(url)
    }

    private func pack() throws -> OfflinePack { try OfflinePack(url: fixture()) }

    private let alm = LatLon(lat: 47.0001, lon: 11.0001), berg = LatLon(lat: 47.2, lon: 11.3)

    private func time(_ s: String) -> Date { DateParsing.parse(s)! }

    private func request(_ path: String, _ values: [String: String]) throws -> OfflineAnswers.Request {
        var c = URLComponents(string: "https://api.transitous.org/api/v6/" + path)!
        c.queryItems = values.map { URLQueryItem(name: $0.key, value: $0.value) }
        return try XCTUnwrap(OfflineAnswers.Request(c.url!))
    }

    private func plan(_ values: [String: String], from: String? = nil, to: String? = nil) throws -> PlanResponse {
        let base = ["fromPlace": from ?? alm.apiValue, "toPlace": to ?? berg.apiValue, "arriveBy": "false", "maxPreTransitTime": "900",
                    "maxPostTransitTime": "900", "minTransferTime": "2", "numItineraries": "3"]
        let answer = try OfflineAnswers(pack: pack()).answer(request("plan", base.merging(values) { $1 }))
        return try XCTUnwrap(answer as? PlanResponse)
    }

    private func clock(_ d: Date?) -> String {
        guard let d else { return "-" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "Europe/Vienna"); f.dateFormat = "E HH:mm"
        return f.string(from: d)
    }

    // MARK: Reading

    func testReadsTheFile() throws {
        let p = try pack()
        XCTAssertEqual(p.stopCount, 5)
        XCTAssertEqual(p.info.partial, true)
        XCTAssertEqual(p.info.sources, ["Talbus, CC BY 4.0"])
        XCTAssertEqual(p.stops(id: "at-valley_S").map { p.string(p.stopPlatform[$0]) }, ["2"], "a station stands for its platforms")
        XCTAssertEqual(p.day(of: time("2027-03-22T00:30:00Z")), 0)
        XCTAssertEqual(p.day(of: time("2027-03-21T22:30:00Z")), -1)
        // Service days count from noon minus twelve hours: on the day the clocks go forward that is 23:00 the evening before.
        XCTAssertEqual(p.start(ofDay: 6), Int(time("2027-03-27T22:00:00Z").timeIntervalSince1970))
        XCTAssertEqual(p.start(ofDay: 0), Int(time("2027-03-21T23:00:00Z").timeIntervalSince1970))
    }

    func testRefusesDamagedAndNewerFiles() throws {
        let good = try Data(contentsOf: fixture())
        XCTAssertThrowsError(try OfflinePack(data: NSData(data: good.prefix(good.count - 200))))
        XCTAssertThrowsError(try OfflinePack(data: NSData(data: Data("no timetable at all".utf8))))
        var newer = good
        newer[8] = 2
        XCTAssertThrowsError(try OfflinePack(data: NSData(data: newer))) { XCTAssertEqual($0 as? OfflinePack.Failure, .newerFormat) }
    }

    /// Whole by its lengths, but with a number that points nowhere: found before it is installed.
    func testRefusesReferencesToNowhere() throws {
        let good = try Data(contentsOf: fixture())
        XCTAssertNoThrow(try OfflinePack(data: NSData(data: good)).check())
        func number(_ at: Int) -> Int { (0..<4).reduce(0) { $0 | Int(good[at + $1]) << (8 * $1) } }
        // Text, patterns' calls and trips, stops of calls, profiles, services, calls at stops, changes, search results.
        for section in [3, 30, 32, 33, 34, 41, 42, 60, 61, 70, 71, 81] {
            let entry = try XCTUnwrap((0..<number(12)).map { 16 + 12 * $0 }.first { number($0) == section })
            guard number(entry + 8) > 0 else { continue }
            var bad = good
            let at = number(entry + 4)
            bad.replaceSubrange(at..<(at + 4), with: [0xFF, 0xFF, 0xFF, 0x7F])
            XCTAssertThrowsError(try OfflinePack(data: NSData(data: bad)).check(), "section \(section)")
        }
    }

    // MARK: Routes

    /// Modify 32-bit words in a private copy. Sections 40 / 41 are starts / profile offsets, 50 holds the two
    /// 14-day calendars (weekday first). The fixture itself stays identical for both apps.
    private func variant(_ changes: (Int, Int, Int)...) throws -> OfflinePack {
        var data = try Data(contentsOf: fixture())
        func word(_ i: Int) -> Int { (0..<4).reduce(0) { $0 | Int(data[i + $1]) << (8 * $1) } }
        for (section, index, value) in changes {
            let entry = try XCTUnwrap((0..<word(12)).map { 16 + 12 * $0 }.first { word($0) == section })
            let offset = word(entry + 4) + index * 4
            data.replaceSubrange(offset..<(offset + 4), with: (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) })
        }
        let p = try OfflinePack(data: NSData(data: data))
        try p.check()
        return p
    }

    private func atStop(_ stop: Int) -> [OfflineRouter.Access] { [.init(stop: stop, seconds: 0, metres: 0)] }

    func testOvertakingBetweenServiceDays() throws {
        // Bus 9: Monday's last bus leaves at 30:00, duration 90 min. Tuesday's first at 06:05 takes only 25.
        let p = try variant((40, 41, 30 * 3600), (41, 28, 6))
        let router = OfflineRouter(pack: p), six = p.start(ofDay: 1) + 6 * 3600
        var q = OfflineRouter.Query(from: atStop(0), to: atStop(4), time: six, maxTransfers: 0)
        XCTAssertEqual(router.search(q).first?.arrival, six + 30 * 60)
        q.arriveBy = true
        q.time = six + 90 * 60
        XCTAssertEqual(router.search(q).first?.departure, six + 5 * 60)
    }

    func testServiceDayOverlapsAndCalendarGap() throws {
        let late = try variant((40, 42, 48 * 3600 + 1800))
        var q = OfflineRouter.Query(from: atStop(0), to: atStop(2), time: late.start(ofDay: 2), maxTransfers: 0)
        XCTAssertEqual(OfflineRouter(pack: late).search(q).first?.rides.first?.day, 0)
        // Sunday 00:10 by GTFS is still Saturday in Vienna on the spring transition.
        let early = try variant((40, 42, 600))
        q.time = early.start(ofDay: 6) + 1800
        q.arriveBy = true
        XCTAssertEqual(OfflineRouter(pack: early).search(q).first?.rides.first?.day, 6)
        // Only Monday buses and Wednesday trains. Advancing the search to Wednesday loses the first leg.
        let gap = try variant((50, 0, 1 | (4 << 16)))
        q = .init(from: atStop(1), to: atStop(4), time: gap.start(ofDay: 0) + 7 * 3600)
        XCTAssertEqual(OfflineRouter(pack: gap).list(q, count: 1).journeys.first?.rides.map(\.day), [0, 2])
    }

    func testLastNightBusThenExpiry() throws {
        let answers = try OfflineAnswers(pack: pack())
        let values = ["fromPlace": "at-valley_alm", "toPlace": "at-valley_tb", "time": "2027-04-04T22:29:00Z"]
        let result = try XCTUnwrap(answers.answer(request("plan", values)) as? PlanResponse)
        XCTAssertEqual(result.itineraries.first?.firstDeparture, time("2027-04-04T22:30:00Z"))
        let expired = values.merging(["time": "2027-04-04T22:51:00Z", "arriveBy": "true"]) { $1 }
        XCTAssertNil(try answers.answer(request("plan", expired)))
    }

    func testWalkCannotOverlapTheNextRide() throws {
        // The first train leaves just 30 seconds after the bus. A walking leg lasts at least a minute.
        let p = try variant((40, 14, 6 * 3600 + 20 * 60 + 30))
        let six = p.start(ofDay: 0) + 6 * 3600
        let q = OfflineRouter.Query(from: atStop(0), to: atStop(4), time: six, minTransfer: 0, pace: 0.1)
        XCTAssertEqual(OfflineRouter(pack: p).search(q).last?.arrival, six + 95 * 60)
    }

    func testRefreshRejectsBrokenChainsAndTripsOnDaysOff() throws {
        let route = try XCTUnwrap(plan(["time": "2027-03-22T06:55:00Z"], from: "at-valley_alm", to: "at-valley_bh")
            .itineraries.first { $0.transfers == 1 })
        let answers = try OfflineAnswers(pack: pack())
        let trip = try XCTUnwrap(route.transitLegs.first?.tripId)
        XCTAssertNil(try answers.answer(request("trip", ["tripId": String(trip.dropLast()) + "5"])), "Saturday has no bus")
        var parts = route.id.components(separatedBy: ";")
        let rides = parts[1].components(separatedBy: "_")
        for chain in [rides[0] + "_broken_" + rides[1], rides[0].replacingOccurrences(of: ".0.0.2", with: ".5.0.2") + "_" + rides[1],
                      rides[0].replacingOccurrences(of: ".0.0.2", with: ".1.0.2") + "_" + rides[1]] {
            parts[1] = chain
            XCTAssertNil(try answers.answer(request("refresh-itinerary", ["itineraryId": parts.joined(separator: ";")])))
        }
    }

    func testPlansWithAChange() throws {
        let res = try plan(["time": "2027-03-22T06:55:00Z"])
        let first = try XCTUnwrap(res.itineraries.first)
        XCTAssertEqual(first.legs.map(\.mode), ["WALK", "BUS", "WALK", "REGIONAL_RAIL", "WALK"])
        XCTAssertEqual(first.transitLegs.map { clock($0.startTime) }, ["Mon 08:00", "Mon 08:30"])
        XCTAssertEqual(clock(first.transitLegs[1].endTime), "Mon 08:55")
        XCTAssertEqual(first.transfers, 1)
        let train = first.transitLegs[1]
        XCTAssertEqual(train.routeShortName, "R 5")
        XCTAssertEqual(train.tripShortName, "R 108")
        XCTAssertEqual(train.routeColor, "E2002A")
        XCTAssertEqual(train.from.track, "2")
        XCTAssertEqual(train.agencyName, "Talbus")
        XCTAssertFalse(train.realTime)
        XCTAssertEqual(first.transitLegs[0].headsign, "Talstadt Bahnhof", "without a headsign the last stop says where it goes")
        XCTAssertEqual(first.transitLegs[0].intermediateStops?.map(\.name), ["Mühle"])
        // Bus 9 needs 90 minutes, but no change: both belong in the list.
        XCTAssertTrue(res.itineraries.contains { $0.transitLegs.map(\.routeShortName) == ["9"] })
        XCTAssertEqual(res.itineraries.map(\.startTime), res.itineraries.map(\.startTime).sorted())
    }

    func testArriveBy() throws {
        let res = try plan(["time": "2027-03-22T10:00:00Z", "arriveBy": "true"])
        let last = try XCTUnwrap(res.itineraries.last)
        XCTAssertEqual(last.transitLegs.map { clock($0.startTime) }, ["Mon 10:00", "Mon 10:30"])
        XCTAssertTrue(res.itineraries.allSatisfy { $0.endTime <= time("2027-03-22T10:00:00Z") })
    }

    func testPagesFollowOnWithoutGapsOrRepeats() throws {
        let first = try plan(["time": "2027-03-22T06:55:00Z"])
        let later = try plan(["time": "2027-03-22T06:55:00Z", "pageCursor": XCTUnwrap(first.nextPageCursor)])
        let earlier = try plan(["time": "2027-03-22T06:55:00Z", "pageCursor": XCTUnwrap(first.previousPageCursor)])
        func rides(_ r: PlanResponse) -> [String] { r.itineraries.filter { $0.transfers == 1 }.map { clock($0.firstDeparture) } }
        XCTAssertEqual(rides(earlier) + rides(first) + rides(later), (rides(earlier) + rides(first) + rides(later)).reduce(into: []) { if !$0.contains($1) { $0.append($1) } })
        XCTAssertEqual(rides(earlier).last, "Mon 07:00")
        let hours = (rides(first) + rides(later)).compactMap { Int($0.dropFirst(4).prefix(2)) }
        XCTAssertEqual(hours, Array(8..<(8 + hours.count)))
        XCTAssertTrue(later.direct.isEmpty)
    }

    /// Across a large country a page ends early rather than keep somebody waiting; the next one goes on from there.
    func testShortPagesAddUpToTheLongOne() throws {
        let p = try pack(), router = OfflineRouter(pack: p)
        func access(_ at: LatLon) -> [OfflineRouter.Access] {
            p.stops(near: at, metres: 800).map { .init(stop: $0.stop, seconds: Int($0.metres), metres: $0.metres) }
        }
        var q = OfflineRouter.Query(from: access(alm), to: access(berg), time: Int(time("2027-03-22T06:55:00Z").timeIntervalSince1970))
        let long = router.list(q, count: 4, patience: 60)
        XCTAssertGreaterThanOrEqual(long.journeys.count, 4)
        var short: [Int] = []
        while q.time < long.frontier {
            let page = router.list(q, count: 4, patience: 0)
            XCTAssertFalse(page.journeys.isEmpty)
            XCTAssertLessThan(page.journeys.count, 4)
            short += page.journeys.map(\.departure)
            guard page.frontier > q.time else { return XCTFail("the search does not move on") }
            q.time = page.frontier
        }
        XCTAssertEqual(short, long.journeys.map(\.departure))
    }

    func testModesChangesAndDirectWalk() throws {
        let bus = try plan(["time": "2027-03-22T06:55:00Z", "transitModes": "BUS,COACH"])
        XCTAssertTrue(bus.itineraries.allSatisfy { $0.transitLegs.map(\.routeShortName) == ["9"] })
        XCTAssertFalse(bus.itineraries.isEmpty)
        let direct = try plan(["time": "2027-03-22T06:55:00Z", "maxTransfers": "0"])
        XCTAssertTrue(direct.itineraries.allSatisfy { $0.transfers == 0 })
        // Eleven minutes for the change instead of two: the train ten minutes later is out of reach.
        let slow = try plan(["time": "2027-03-22T06:55:00Z", "additionalTransferTime": "9"])
        XCTAssertFalse(slow.itineraries.contains { it in it.transitLegs.count == 2 && it.transitLegs[1].startTime.timeIntervalSince(it.transitLegs[0].endTime) < 660 })
        let near = try plan(["time": "2027-03-22T06:55:00Z", "maxDirectTime": "3600"], to: "47.02,11.03")
        XCTAssertEqual(near.direct.first?.legs.map(\.mode), ["WALK"])
        XCTAssertEqual(near.direct.first?.legs.first?.to.name, "END")
    }

    func testWeekendHolidayAndClockChange() throws {
        // Saturday to Easter Monday no bus to the valley but the night bus: the next is on Tuesday.
        let weekend = try plan(["time": "2027-03-27T08:00:00Z", "transitModes": "BUS", "toPlace": "47.02,11.03"])
        XCTAssertEqual(clock(weekend.itineraries.first?.firstDeparture), "Tue 06:00")
        // The night bus of Saturday leaves at 24:30, before the clocks go forward.
        let night = try plan(["time": "2027-03-27T20:00:00Z"], to: "47.04,11.06")
        XCTAssertEqual(night.itineraries.first?.firstDeparture, time("2027-03-27T23:30:00Z"))
        XCTAssertNil(try OfflineAnswers(pack: pack()).answer(request("plan", ["fromPlace": alm.apiValue, "toPlace": berg.apiValue, "time": "2027-06-01T08:00:00Z"])),
                     "after the last packed day the file knows nothing")
    }

    func testRouteFromAStopHasNoWalkAndComesBackByItsID() throws {
        let res = try plan(["time": "2027-03-22T06:55:00Z"], from: "at-valley_alm", to: "at-valley_bh")
        let it = try XCTUnwrap(res.itineraries.first { $0.transfers == 1 })
        XCTAssertEqual(it.legs.map(\.mode), ["BUS", "WALK", "REGIONAL_RAIL"])
        let again = try XCTUnwrap(OfflineAnswers(pack: pack()).answer(request("refresh-itinerary", ["itineraryId": it.id])) as? Itinerary)
        XCTAssertEqual(again.routeKey, it.routeKey)
        XCTAssertEqual(again.id, it.id)
        XCTAssertNil(try OfflineAnswers(pack: pack()).answer(request("refresh-itinerary", ["itineraryId": "offline:xx:20200101000000:1;2;3;4"])), "from an older file")
        let trip = try XCTUnwrap(OfflineAnswers(pack: pack()).answer(request("trip", ["tripId": XCTUnwrap(it.transitLegs[0].tripId)])) as? Itinerary)
        XCTAssertEqual(trip.legs[0].allStops.map(\.name), ["Almdorf Straßenweg", "Mühle", "Talstadt Bahnhof"])
    }

    func testDoesNotAnswerWhatATimetableCannotKnow() throws {
        let places = ["fromPlace": alm.apiValue, "toPlace": berg.apiValue]
        for extra in [["pedestrianProfile": "WHEELCHAIR"], ["requireBikeTransport": "true"], ["via": "x"], ["preTransitModes": "CAR"], ["transitModes": ""],
                      ["pageCursor": "LATER|1"]] {
            XCTAssertFalse(try request("plan", places.merging(extra) { $1 }).isAnswerable, "\(extra)")
        }
        XCTAssertTrue(try request("plan", places).isAnswerable)
        XCTAssertFalse(try request("geocode", ["text": "Berg", "type": "ADDRESS"]).isAnswerable)
        XCTAssertFalse(try request("trip", ["tripId": "20270322_08:00_at-valley_b8"]).isAnswerable)
        XCTAssertNil(OfflineAnswers.Request(URL(string: "https://api.transitous.org/api/v1/rentals?min=1,1")!))
    }

    // MARK: Boards and stops

    func testDepartures() throws {
        let res = try XCTUnwrap(OfflineAnswers(pack: pack()).answer(request("stoptimes", ["stopId": "at-valley_alm", "n": "3", "time": "2027-03-22T07:01:00Z"])) as? StopTimesResponse)
        XCTAssertEqual(res.stopTimes.map { clock($0.place.departure) }, ["Mon 08:05", "Mon 09:00", "Mon 09:05"])
        XCTAssertEqual(res.stopTimes.map(\.routeShortName), ["9", "1", "9"])
        XCTAssertEqual(res.stopTimes[1].nextStops?.names, ["Mühle", "Talstadt Bahnhof"])
        XCTAssertTrue(res.isFromOfflineTimetable)
        let trains = try XCTUnwrap(OfflineAnswers(pack: pack()).answer(request("stoptimes", ["center": "47.0405,11.0605", "radius": "300", "n": "2", "time": "2027-03-27T07:00:00Z",
                                                                                              "mode": "REGIONAL_RAIL"])) as? StopTimesResponse)
        XCTAssertEqual(trains.stopTimes.map { clock($0.place.departure) }, ["Sat 08:30", "Sat 09:30"], "once each, though two feeds carry the train")
        let day = try XCTUnwrap(OfflineAnswers(pack: pack()).answer(request("stoptimes", ["stopId": "at-valley_tz", "n": "1", "window": "86400", "time": "2027-03-22T00:00:00Z"])) as? StopTimesResponse)
        XCTAssertEqual(day.stopTimes.count, 14)
    }

    func testStopSearch() throws {
        let answers = OfflineAnswers(pack: try pack())
        func names(_ text: String) throws -> [String] { try XCTUnwrap(answers.answer(request("geocode", ["text": text])) as? [GeocodeMatch]).map(\.name) }
        XCTAssertEqual(try names("muhle"), ["Mühle"])
        XCTAssertEqual(try names("almdorf strassenw"), ["Almdorf Straßenweg"])
        XCTAssertEqual(try names("Hbf Berg"), ["Bergstadt Hbf"])
        XCTAssertEqual(Set(try names("tal")), ["Talstadt", "Talstadt Bahnhof"])
        XCTAssertEqual(try names("stadt"), [], "words are searched from their start")
        let match = try XCTUnwrap((answers.answer(request("geocode", ["text": "Talstadt"])) as? [GeocodeMatch])?.first)
        XCTAssertEqual(match.id, "at-valley_S", "the station, not one of its platforms")
        XCTAssertEqual(OfflinePack.fold("Straßgang Łódź, Ottakringer Straße"), "strassgang lodz ottakringer str")
        let map = try XCTUnwrap(answers.answer(request("map/stops", ["min": "47.03,11.05", "max": "47.05,11.07", "zoom": "15"])) as? [MapStop])
        XCTAssertEqual(Set(map.map(\.name)), ["Talstadt", "Talstadt Bahnhof"])
    }

    // MARK: On the phone

    private func library() throws -> OfflineLibrary {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let library = OfflineLibrary(directory: folder)
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.copyItem(at: fixture(), to: copy)
        try library.install(OfflineArea(info: pack().info, file: "xx.pot", format: 1, bytes: 1, unpacked: Data(contentsOf: copy).count, sha256: ""), from: copy)
        return library
    }

    func testLibraryInstallsAnswersAndRemoves() throws {
        let library = try library()
        XCTAssertEqual(library.installed.map(\.id), ["xx"])
        XCTAssertEqual(OfflineLibrary(directory: library.directory).installed, library.installed, "still there after a restart")
        var c = URLComponents(string: "https://api.transitous.org/api/v6/plan")!
        c.queryItems = [.init(name: "fromPlace", value: alm.apiValue), .init(name: "toPlace", value: berg.apiValue), .init(name: "time", value: "2027-03-22T06:55:00Z")]
        let answer = try XCTUnwrap(library.answer(XCTUnwrap(library.request(c.url!))))
        XCTAssertEqual(answer.area.id, "xx")
        XCTAssertFalse(try XCTUnwrap(answer.value as? PlanResponse).itineraries.isEmpty)
        library.remove("xx")
        XCTAssertTrue(library.installed.isEmpty)
        XCTAssertNil(library.request(c.url!))
    }

    func testDamagedDownloadKeepsTheOldTimetable() throws {
        let library = try library()
        let bad = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("nonsense, cut off".utf8).write(to: bad)
        XCTAssertThrowsError(try library.install(library.installed[0], from: bad))
        XCTAssertEqual(library.installed.count, 1)
    }

    /// Deleted while its new edition was being unpacked: that one must not bring it back.
    func testCancelledDownloadIsNotInstalled() throws {
        let library = try library(), area = library.installed[0]
        library.remove(area.id)
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.copyItem(at: fixture(), to: copy)
        XCTAssertThrowsError(try library.install(area, from: copy) { false }) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertTrue(library.installed.isEmpty)
        try? FileManager.default.removeItem(at: copy)
    }

    /// The client asks the downloaded timetable when the server cannot be reached.
    func testClientPlansWithoutTheServer() async throws {
        let client = TransitousClient(base: URL(string: "https://localhost:9")!, cache: ResponseCache(directory: nil), offline: try library())
        let res = try await client.plan(from: alm, to: berg, time: time("2027-03-22T06:55:00Z"), arriveBy: false)
        XCTAssertEqual(res.itineraries.first?.transitLegs.first?.routeShortName, "1")
        let offline = await Connectivity.shared.isOffline
        XCTAssertTrue(offline)
        let again = try await client.refresh(itineraryId: XCTUnwrap(res.itineraries.first?.id))
        XCTAssertEqual(again.routeKey, res.itineraries.first?.routeKey)
        await Connectivity.shared.reachedServer()
        do {
            _ = try await client.trip(id: "offline:xx:20200101000000:1.1")
            XCTFail("a vehicle of an older file is not known any more")
        } catch { XCTAssertTrue(error is APIError) }
    }

    func testCatalogueEntryReadsBothParts() throws {
        let json = #"{"id":"at","name":"Austria","country":"AT","timezone":"Europe/Vienna","firstDay":"2026-12-20","days":92,"validUntil":"2027-03-21","built":"2026-12-21T21:08:23Z","stops":5,"lines":4,"trips":3,"sources":["A"],"partial":false,"box":[46.5,9.4,50.2,16.9],"file":"at-20261221.pot","format":1,"bytes":10,"unpacked":20,"sha256":"ab"}"#
        let area = try JSONDecoder().decode(OfflineArea.self, from: Data(json.utf8))
        XCTAssertEqual(area.info.country, "AT")
        XCTAssertEqual(area.file, "at-20261221.pot")
        XCTAssertEqual(area.name(Locale(identifier: "de_AT")), "Österreich")
        XCTAssertEqual(try JSONDecoder().decode(OfflineArea.self, from: JSONEncoder().encode(area)), area)
        XCTAssertTrue(area.info.covers(LatLon(lat: 48.2, lon: 16.37)))
        XCTAssertFalse(area.info.covers(LatLon(lat: 52.5, lon: 13.4)))
        // Names from the list become part of a path and an address.
        XCTAssertTrue(area.isUsable)
        for (old, new) in [("\"at\"", "\"../at\""), ("at-20261221.pot", "https://example.org/at.pot"), ("at-20261221.pot", "../at.pot"), ("\"format\":1", "\"format\":2")] {
            let other = try JSONDecoder().decode(OfflineArea.self, from: Data(json.replacingOccurrences(of: old, with: new).utf8))
            XCTAssertFalse(other.isUsable, new)
        }
    }
}

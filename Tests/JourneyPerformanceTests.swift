// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// Deterministic work only. Opt into timing locally, never fail CI on wall-clock noise.
final class JourneyPerformanceTests: XCTestCase {
    private func sample(_ name: String, expected: Int, _ work: () -> Int) {
        XCTAssertEqual(work(), expected)
        guard ProcessInfo.processInfo.environment["PUBLIT_PERF"] == "1" else { return }
        var times = [Double]()
        for _ in 0..<11 {
            let start = DispatchTime.now().uptimeNanoseconds
            var total = 0
            for _ in 0..<10 { total += work() }
            times.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 10_000_000)
            XCTAssertEqual(total, expected * 10)
        }
        print("PERF \(name) \(times.sorted()[5]) ms (\(expected))")
    }

    func testNearbyPreviewKeepsCenterAndAgeWhenReusingTheModel() async throws {
        let data = try Fixtures.data("stoptimes_marienplatz")
        let cache = ResponseCache(directory: nil)
        let client = TransitousClient(cache: cache)
        let url = "https://api.transitous.org/api/v6/stoptimes?center=48.137,11.575"
        let date = Date().addingTimeInterval(-120)
        cache.store("nearby", data: data, url: url, persist: false, now: date)
        let initial = await client.lastNearby(maxAge: 1800)
        let first = try XCTUnwrap(initial)
        XCTAssertFalse(first.response.stopTimes.isEmpty)
        XCTAssertTrue(cache.stale("nearby")?.decoded is StopTimesResponse)
        let repeated = await client.lastNearby(maxAge: 1800)
        XCTAssertEqual(repeated?.center, LatLon(lat: 48.137, lon: 11.575))
        XCTAssertEqual(repeated?.date, date)
        XCTAssertEqual(repeated?.response.stopTimes.count, first.response.stopTimes.count)
        let expired = await client.lastNearby(maxAge: 30)
        let filtered = await client.lastNearby(maxAge: 1800, modes: "TRAM")
        XCTAssertNil(expired)
        XCTAssertNil(filtered)
    }

    func testSearchPreviewRequiresAnExactFreshMemoryHit() throws {
        let data = try Fixtures.data("geocode_berlin_torstr")
        let matches = try TransitousClient.makeDecoder().decode([GeocodeMatch].self, from: data)
        let cache = ResponseCache(directory: nil)
        let client = TransitousClient(cache: cache)
        let url = "https://api.transitous.org/api/v1/geocode?text=Torstr&numResults=15&language=de"
        let stale = Date().addingTimeInterval(-CachePolicy.search.maxAge - 1)
        cache.store(url, data: data, url: url, persist: false, now: stale, decoded: matches)
        XCTAssertNil(client.cachedGeocode("Torstr", near: nil, language: "de"))
        cache.store(url, data: data, url: url, persist: false, decoded: matches)
        XCTAssertEqual(client.cachedGeocode("Torstr", near: nil, language: "de"), matches)
        XCTAssertNil(client.cachedGeocode("Torst", near: nil, language: "de"))
        XCTAssertNil(client.cachedGeocode("Torstr", near: nil, type: "STOP", language: "de"))
        XCTAssertNil(client.cachedGeocode("Torstr", near: nil, language: "en"))
        XCTAssertNil(client.cachedGeocode("Torstr", near: LatLon(lat: 52.52, lon: 13.4), language: "de"))
        sample("warm-search", expected: 13) {
            let hits = client.cachedGeocode("Torstr", near: nil, language: "de") ?? []
            return PlaceSearchRanking.order(transit: hits, suggestions: [], query: "Torstr", scope: .all).count
        }
    }

    func testSimpleAndInternationalNamesUseTheSameGroupingRules() {
        for name in ["", "Hbf", "GATE A-2", "North, Stop 4", " A ", "\tEnd\n", "Ägidius", "KıZıLAY", "İzmir", "Straße"] {
            let folded = name.replacingOccurrences(of: "ı", with: "i").replacingOccurrences(of: "İ", with: "I")
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            XCTAssertEqual(StopGrouping.normalizedName(name), folded)
        }
    }

    func testOfflinePage() throws {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: JourneyPerformanceTests.self)
        #endif
        let custom = ProcessInfo.processInfo.environment["PUBLIT_PERF_PACK"].map { URL(fileURLWithPath: $0) }
        let url = try XCTUnwrap(custom
            ?? bundle.url(forResource: "offline_mini", withExtension: "timetable", subdirectory: "Fixtures")
            ?? bundle.url(forResource: "offline_mini", withExtension: "timetable"))
        let pack = try OfflinePack(url: url)
        try pack.check()
        // Local midnight, distinct from the service day start, around both clock changes.
        for (midnight, hours) in [("2027-03-27T23:00:00Z", 23), ("2027-10-30T22:00:00Z", 25)] {
            let start = try XCTUnwrap(ISO8601DateFormatter().date(from: midnight))
            let end = start.addingTimeInterval(TimeInterval(hours * 3600))
            let day = pack.day(of: start)
            XCTAssertEqual(pack.day(of: end.addingTimeInterval(-1)), day)
            XCTAssertEqual(pack.day(of: end), day + 1)
            XCTAssertEqual(pack.day(of: start), day)
            XCTAssertEqual(pack.day(of: start.addingTimeInterval(-1)), day - 1)
        }
        let router = OfflineRouter(pack: pack)
        func access(_ at: LatLon) -> [OfflineRouter.Access] {
            pack.stops(near: at, metres: 800).map { .init(stop: $0.stop, seconds: Int($0.metres), metres: $0.metres) }
        }
        let query = OfflineRouter.Query(from: access(.init(lat: 47.0001, lon: 11.0001)),
                                        to: access(.init(lat: 47.2, lon: 11.3)), time: 1805698500)
        let page = router.list(query, count: 4)
        XCTAssertEqual(page.journeys.map(\.departure), [1805698787, 1805699087, 1805702387, 1805702687])
        XCTAssertEqual(page.frontier, 1805702688)
        sample("offline", expected: 4) { router.list(query, count: 4).journeys.count }

        // Include both endpoint lookups, routing and materialising the actual itineraries.
        let urlText = "https://api.transitous.org/api/v6/plan?fromPlace=47.0001,11.0001&toPlace=47.2,11.3&minTransferTime=2&numItineraries=4"
        let request = try XCTUnwrap(OfflineAnswers.Request(try XCTUnwrap(URL(string: urlText))))
        let answers = OfflineAnswers(pack: pack)
        let now = Date(timeIntervalSince1970: 1805698500)
        sample("offline-plan", expected: 4) {
            (answers.answer(request, now: now) as? PlanResponse)?.itineraries.count ?? 0
        }

        // Nearby points can share a grid window but have different walking radii and distances.
        let station = pack.coordinate(0)
        let other = LatLon(lat: station.lat + 0.0005, lon: station.lon)
        XCTAssertTrue(pack.stops(near: station, metres: 100).contains { $0.stop == 0 && $0.metres == 0 })
        XCTAssertFalse(pack.stops(near: other, metres: 40).contains { $0.stop == 0 })
        XCTAssertTrue(pack.stops(near: other, metres: 100).contains { $0.stop == 0 && $0.metres > 50 })
        for _ in 0..<2 { XCTAssertEqual(pack.stops(id: "at-valley_S"), [3]) }
    }

    func testLatePlatformStillContributesModesAfterTheMapLimit() {
        var stops = (0...MapStation.maxStations).map { (i: Int) -> MapStop in
            MapStop(name: String(i), stopId: String(i), parentId: nil, lat: 48, lon: 16,
                    importance: Double(500 - i), modes: ["RAIL"])
        }
        stops.append(MapStop(name: "0", stopId: "late", parentId: nil, lat: 48, lon: 16, importance: 0, modes: ["BUS"]))
        let pins = MapStation.group(stops)
        XCTAssertEqual(pins.count, MapStation.maxStations)
        XCTAssertEqual(pins.first?.modes, ["BUS", "RAIL"])
        XCTAssertEqual(pins.last?.id, "249")
    }

    func testDateLineAndPolarBadgesKeepRailPriority() {
        func vehicle(_ mode: String, _ lat: Double, _ lon: Double) -> LiveVehicle {
            LiveVehicle(id: mode, name: mode, mode: mode, colorHex: "000000", coordinate: .init(lat: lat, lon: lon),
                        heading: nil, nextStop: "X", delayMinutes: 0, realTime: true)
        }
        for (lat, a, b) in [(0.0, -179.9999, 179.9999), (89.99999, 0.0, 120.0)] {
            let pair = [vehicle("BUS", lat, a), vehicle("RAIL", lat, b)]
            XCTAssertEqual(LiveMap.declutter(pair, metersPerPoint: 1).map(\.compact), [true, false])
        }
    }

    func testJourney() throws {
        let decoder = TransitousClient.makeDecoder()
        let hits = try decoder.decode([GeocodeMatch].self, from: Fixtures.data("geocode_berlin_torstr"))
        let near = LatLon(lat: 52.52, lon: 13.4)
        sample("place", expected: 13) {
            PlaceSearchRanking.order(transit: hits, suggestions: [], query: "Torstr", scope: .all, near: near).count
        }
        let routes = try decoder.decode(PlanResponse.self, from: Fixtures.data("plan_arrive_by_slow_direct")).itineraries
        sample("routes", expected: 5) { SmartRouting.pruned(routes).count }
        let pages = Array(repeating: routes, count: 4).flatMap { $0 }
        sample("pages", expected: 5) { SmartRouting.pruned(pages).count }
        let stops = (0..<2000).map { (i: Int) -> MapStop in
            let mode = i % 2 == 0 ? "BUS" : "RAIL"
            return MapStop(name: "Bahnhof \(i / 2)", stopId: String(i), parentId: nil, lat: 48.2, lon: 16.37,
                    importance: Double(i % 50), modes: [mode])
        }
        sample("stations", expected: 250) { MapStation.group(stops).count }
        let vehicles = (0..<500).map { (i: Int) -> LiveVehicle in
            let lat = 48.0 + Double(i / 25) * 0.002
            let p = LatLon(lat: lat, lon: 16.0 + Double(i % 25) * 0.003)
            return LiveVehicle(id: String(i), name: "U", mode: i % 2 == 0 ? "BUS" : "RAIL", colorHex: "000000",
                               coordinate: p, heading: nil, nextStop: "X", delayMinutes: 0, realTime: true)
        }
        sample("badges", expected: 500) { LiveMap.declutter(vehicles, metersPerPoint: 4).filter { !$0.compact }.count }
    }
}

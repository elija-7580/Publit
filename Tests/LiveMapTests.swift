import XCTest
@testable import Publit

final class LiveMapTests: XCTestCase {
    private let decoder = TransitousClient.makeDecoder()

    private func segments() throws -> [TripSegment] {
        try decoder.decode([TripSegment].self, from: Fixtures.data("map_trips"))
    }

    private func stopTimes(_ edit: ((inout [[String: Any]]) -> Void)? = nil) throws -> [StopTime] {
        var data = try Fixtures.data("stoptimes_marienplatz")
        if let edit {
            var root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            var list = try XCTUnwrap(root["stopTimes"] as? [[String: Any]])
            edit(&list)
            root["stopTimes"] = list
            data = try JSONSerialization.data(withJSONObject: root)
        }
        return try decoder.decode(StopTimesResponse.self, from: data).stopTimes
    }

    private func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    // MARK: Decoding

    func testSegmentsDecode() throws {
        let s = try segments()
        XCTAssertEqual(s.count, 16)
        XCTAssertEqual(s[0].mode, "SUBWAY")
        XCTAssertEqual(s[0].from.name, "Universität")
        XCTAssertFalse(s[0].polyline.isEmpty)
        XCTAssertFalse(s[0].trips.isEmpty)
    }

    func testRentalsDecode() throws {
        let r = try decoder.decode(RentalsResponse.self, from: Fixtures.data("rentals"))
        XCTAssertEqual(r.stations.count, 3)
        XCTAssertEqual(r.vehicles.count, 4)
        XCTAssertFalse(r.groupName(r.stations[0].providerGroupId).isEmpty)
        XCTAssertEqual(RentalKind(r.vehicles[0].formFactor), .scooterStanding)
    }

    func testRentalLegDecodes() throws {
        let plan = try decoder.decode(PlanResponse.self, from: Fixtures.data("plan_rental"))
        let legs = try XCTUnwrap(plan.itineraries.first).legs
        let rentals = legs.compactMap(\.rental)
        XCTAssertEqual(rentals.count, 2)
        XCTAssertEqual(rentals[0].kind, .scooterStanding)
        XCTAssertNotNil(rentals[0].bookingURL)
        XCTAssertEqual(rentals[1].kind, .bicycle)
        XCTAssertEqual(rentals[1].fromStationName, "Orleanspl.")
        XCTAssertNil(legs[0].rental)
    }

    // MARK: Live map

    func testBuildSkipsFlightsAndGroupsTrips() throws {
        let snap = LiveMap.build(try segments(), filter: .all, precision: 5, tolerance: 2)
        XCTAssertFalse(snap.shapes.contains { $0.mode == "AIRPLANE" })
        XCTAssertFalse(snap.tracks.contains { $0.mode == "AIRPLANE" })
        XCTAssertEqual(snap.tracks.count, 5)
        XCTAssertEqual(snap.shapes.count, 15)
        // Buses are drawn first, rail last.
        XCTAssertEqual(snap.shapes.first?.mode, "BUS")
        XCTAssertEqual(snap.shapes.last?.mode, "SUBWAY")
        for t in snap.tracks { XCTAssertEqual(t.pieces.map(\.departure), t.pieces.map(\.departure).sorted()) }
    }

    /// Reddit report: a metro line running A to B and back was drawn with a straight line from one
    /// end to the other, as if it were a loop. A long unshaped hop on a shaped trip is not drawn.
    func testTerminusJumpIsNotDrawn() throws {
        var list = try XCTUnwrap(JSONSerialization.jsonObject(with: Fixtures.data("map_trips")) as? [[String: Any]])
        var jump = list[0]
        // From a far end (about 5 km north) straight back to the first stop.
        var far = try XCTUnwrap(list[2]["to"] as? [String: Any])
        far["lat"] = 48.19344
        far["stopId"] = "far-end"
        jump["from"] = far
        jump["to"] = list[0]["from"]!
        // Two points only: a straight line between the two ends.
        jump["polyline"] = "_xceHwareA`nGeyA"
        list.append(jump)
        let data = try JSONSerialization.data(withJSONObject: list)
        let segs = try decoder.decode([TripSegment].self, from: data)
        let snap = LiveMap.build(segs, filter: .all, precision: 5, tolerance: 2)
        XCTAssertEqual(snap.shapes.count, 15, "the straight hop back adds no line")
        XCTAssertTrue(LiveMap.isTerminusJump(segs.last!, raw: 2, shaped: true))
        XCTAssertFalse(LiveMap.isTerminusJump(segs.last!, raw: 2, shaped: false), "feeds without shapes keep their straight lines")
    }

    func testBuildHonoursModeFilter() throws {
        let snap = LiveMap.build(try segments(), filter: ModeFilter(included: [.tram]), precision: 5, tolerance: 2)
        XCTAssertFalse(snap.tracks.isEmpty)
        XCTAssertTrue(snap.tracks.allSatisfy { $0.mode == "TRAM" })
    }

    func testVehiclePositionOverTime() throws {
        let snap = LiveMap.build(try segments(), filter: .all, precision: 5, tolerance: 2)
        let track = try XCTUnwrap(snap.tracks.first { $0.pieces.first?.departure == date("2026-10-13T09:46:00Z") && $0.mode == "TRAM" })
        let mid = try XCTUnwrap(track.vehicle(at: date("2026-10-13T09:47:30Z")))
        XCTAssertEqual(mid.nextStop, "Karlsplatz (Stachus)")
        XCTAssertNotNil(mid.heading)
        XCTAssertNil(track.vehicle(at: date("2026-10-13T09:30:00Z")))
        XCTAssertNil(track.vehicle(at: date("2026-10-13T10:30:00Z")))
        // Waiting at a stop between two pieces.
        let subway = try XCTUnwrap(snap.tracks.first { $0.pieces.count == 3 && $0.pieces.first?.departure == date("2026-10-13T09:49:00Z") })
        let waiting = try XCTUnwrap(subway.vehicle(at: date("2026-10-13T09:51:30Z")))
        XCTAssertEqual(waiting.nextStop, "Sendlinger Tor")
        XCTAssertNil(waiting.heading)
    }

    /// The pin glides a little longer than the tick, so it never stops between two ticks.
    func testGlideOutlastsTheTick() {
        for tick in [1.0, 2.0, 4.0] {
            XCTAssertGreaterThan(LiveMap.glide(tick: tick), tick)
            XCTAssertLessThanOrEqual(LiveMap.glide(tick: tick), tick * 1.5)
        }
        XCTAssertGreaterThanOrEqual(LiveMap.lookBack, 120, "a bus standing a minute or two at a stop stays")
    }

    func testVehiclesInsideBounds() throws {
        let snap = LiveMap.build(try segments(), filter: .all, precision: 5, tolerance: 2)
        let t = date("2026-10-13T09:47:30Z")
        let all = LiveMap.vehicles(snap.tracks, at: t, min: LatLon(lat: 47, lon: 10), max: LatLon(lat: 49, lon: 13))
        XCTAssertFalse(all.isEmpty)
        let none = LiveMap.vehicles(snap.tracks, at: t, min: LatLon(lat: 50, lon: 10), max: LatLon(lat: 51, lon: 13))
        XCTAssertTrue(none.isEmpty)
    }

    func testRulerAndHelpers() {
        let r = PolylineRuler([LatLon(lat: 48, lon: 11), LatLon(lat: 48, lon: 11.01), LatLon(lat: 48.01, lon: 11.01)])
        XCTAssertGreaterThan(r.length, 1500)
        let half = r.point(at: r.length / 4)
        XCTAssertNotNil(half)
        XCTAssertEqual(half!.0.lat, 48, accuracy: 0.0001)
        XCTAssertNotNil(r.point(at: r.length + 100))
        let d = r.distance(ofNearest: LatLon(lat: 48.01, lon: 11.01))
        XCTAssertEqual(d, r.length, accuracy: 1)
        XCTAssertEqual(LiveMap.colorHex("#ee1c25", mode: "BUS"), "EE1C25")
        XCTAssertEqual(LiveMap.colorHex("zz", mode: "BUS"), ModeStyle.defaultHex("BUS"))
        XCTAssertEqual(LiveMap.tolerance(spanMeters: 100), 2)
        XCTAssertEqual(LiveMap.tolerance(spanMeters: 1_000_000), 500, "zoomed out over a region (trains only)")
    }

    // MARK: Lines

    func testLineCatalogAndSearch() throws {
        let sts = try stopTimes()
        let lines = LineCatalog.build(sts, around: LatLon(lat: 48.137, lon: 11.575))
        XCTAssertFalse(lines.isEmpty)
        XCTAssertEqual(Set(lines.map(\.key)).count, lines.count)
        let u6 = LineCatalog.search("u 6", in: lines)
        XCTAssertEqual(u6.first?.lineName, "U6")
        XCTAssertEqual(LineCatalog.search("Linie U6", in: lines).first?.lineName, "U6")
        XCTAssertFalse(LineCatalog.search("garching", in: lines).isEmpty)
        XCTAssertTrue(LineCatalog.search("xyzzy", in: lines).isEmpty)
        XCTAssertEqual(LineCatalog.search("", in: lines).count, lines.count)
        XCTAssertEqual(LineCatalog.fold("Ü 6-a"), "u6a")
        // #428: the stop search in Nearby lists lines by name only; a destination is left to the stop search.
        XCTAssertEqual(LineCatalog.byName("Linie U6", in: lines).first?.lineName, "U6")
        XCTAssertTrue(LineCatalog.byName("garching", in: lines).isEmpty)
        XCTAssertTrue(LineCatalog.byName("  ", in: lines).isEmpty)
        XCTAssertLessThanOrEqual(LineCatalog.byName("u", in: lines).count, 4)
    }

    func testLineDirectionsAndTimetable() throws {
        let sts = try stopTimes()
        let lines = LineCatalog.build(sts, around: LatLon(lat: 48.137, lon: 11.575))
        let u3 = try XCTUnwrap(lines.first { $0.lineName == "U3" })
        let dirs = LineDirection.from(sts, matching: u3.key)
        XCTAssertEqual(Set(dirs.map(\.id)), ["0", "1"])
        XCTAssertTrue(dirs.contains { $0.headsign.contains("Moosach") })
        let times = sts.filter { u3.matches($0) }.map { $0.scheduledDepartureTime ?? $0.departureTime }
        let start = times.min()!.addingTimeInterval(-3600), end = times.max()!.addingTimeInterval(3600)
        let tz = TimeZone(identifier: "Europe/Berlin")!
        let all = LineTimetable.build(sts, key: u3.key, direction: nil, from: start, to: end, timeZone: tz)
        let one = LineTimetable.build(sts, key: u3.key, direction: dirs[0].id, from: start, to: end, timeZone: tz)
        XCTAssertFalse(one.isEmpty)
        XCTAssertLessThanOrEqual(one.count, all.count)
        XCTAssertEqual(all.count, Set(times.map { Int($0.timeIntervalSince1970 / 60) }).count)
        for row in all.rows { XCTAssertEqual(row.minutes, row.minutes.sorted()) }
        XCTAssertTrue(LineTimetable.build(sts, key: u3.key, direction: nil, from: end, to: end.addingTimeInterval(60), timeZone: tz).isEmpty)
    }

    func testEstimatedVehiclesOnPattern() throws {
        let t0 = date("2026-10-13T10:00:00Z")
        func place(_ name: String, _ lon: Double, arr: Double?, dep: Double?) -> Place {
            Place(name: name, stopId: name, parentId: nil, lat: 48, lon: lon, tz: "Europe/Berlin",
                  arrival: arr.map { t0.addingTimeInterval($0) }, departure: dep.map { t0.addingTimeInterval($0) },
                  scheduledArrival: nil, scheduledDeparture: nil, track: nil, scheduledTrack: nil, cancelled: nil, alerts: nil)
        }
        let stops = [place("A", 11.00, arr: nil, dep: 0), place("B", 11.01, arr: 120, dep: 150), place("C", 11.02, arr: 300, dep: nil)]
        let pattern = try XCTUnwrap(LineVehicles.Pattern(stops: stops, shape: []))
        XCTAssertEqual(pattern.duration, 300)
        XCTAssertEqual(pattern.index(of: "B", near: LatLon(lat: 0, lon: 0)), 1)
        XCTAssertEqual(pattern.index(of: nil, near: LatLon(lat: 48, lon: 11.019)), 2)
        let between = try XCTUnwrap(pattern.position(after: 210))
        XCTAssertEqual(between.1, 2)
        XCTAssertGreaterThan(between.0.lon, 11.01)
        XCTAssertLessThan(between.0.lon, 11.02)
        XCTAssertNil(pattern.position(after: 1000))

        let sts = try stopTimes()
        let dep = sts[0]
        let vehicles = LineVehicles.estimate(pattern, at: 1, departures: [dep, dep], now: dep.departureTime.addingTimeInterval(30))
        XCTAssertEqual(vehicles.count, 1)
        XCTAssertEqual(vehicles.first?.nextStop, "C")
        XCTAssertTrue(LineVehicles.estimate(pattern, at: 1, departures: [dep], now: dep.departureTime.addingTimeInterval(3600)).isEmpty)
        let w = LineVehicles.window(pattern, at: 1, now: t0)
        XCTAssertEqual(w.seconds, 420)
    }

    // MARK: Route sorting and options

    func testRouteSort() throws {
        let plan = try decoder.decode(PlanResponse.self, from: Fixtures.data("plan_rental"))
        let list = plan.itineraries
        XCTAssertEqual(RouteSort.departure.apply(list).map(\.startTime), list.map(\.startTime))
        let fastest = RouteSort.fastest.apply(list)
        XCTAssertEqual(fastest.map(\.duration), fastest.map(\.duration).sorted())
        let fewest = RouteSort.fewestChanges.apply(list)
        XCTAssertEqual(fewest.map(\.transfers), fewest.map(\.transfers).sorted())
        let walking = RouteSort.leastWalking.apply(list)
        XCTAssertEqual(walking.map(RouteSort.walkSeconds), walking.map(RouteSort.walkSeconds).sorted())
        XCTAssertEqual(Set(RouteSort.allCases.map(\.title)).count, RouteSort.allCases.count)
    }

    func testOldRouteOptionsStillDecode() throws {
        let old = #"{"maxWalkMinutes":15,"wheelchair":true,"compareStreetModes":false}"#
        let o = try JSONDecoder().decode(RouteOptions.self, from: Data(old.utf8))
        XCTAssertEqual(o.maxWalkMinutes, 15)
        XCTAssertTrue(o.wheelchair)
        XCTAssertFalse(o.sharing)
        XCTAssertEqual(o.sort, .recommended)
        var n = RouteOptions()
        n.sharing = true
        n.sort = .fastest
        let back = try JSONDecoder().decode(RouteOptions.self, from: JSONEncoder().encode(n))
        XCTAssertTrue(back.sharing)
        XCTAssertEqual(back.sort, .fastest)
        XCTAssertFalse(back.isDefault)
        XCTAssertNotEqual(back.key, RouteOptions().key)
        let unknown = #"{"order":"cheapest"}"#
        XCTAssertEqual(try JSONDecoder().decode(RouteOptions.self, from: Data(unknown.utf8)).sort, .recommended)
        // The old key (departure by default) is left behind: smart routing's order takes over.
        let older = #"{"sort":"departure"}"#
        XCTAssertEqual(try JSONDecoder().decode(RouteOptions.self, from: Data(older.utf8)).sort, .recommended)
    }

    // MARK: Disruptions and sharing

    func testDisruptionsAnnouncedOnce() throws {
        let base = try stopTimes()
        let firstLine = SavedLine(stopTime: base[0], stopId: "de:09162:2", stopName: "Marienplatz", at: base[0].place.coordinate)
        let key = SavedLine.key(base[0])
        let sts = try stopTimes { list in
            for i in list.indices where i < 6 { list[i]["cancelled"] = true }
        }
        let now = sts[0].departureTime.addingTimeInterval(-120)
        let found = LineDisruption.detect(firstLine, in: sts, now: now)
        let cancelledMine = sts.filter { SavedLine.key($0) == key && $0.isCancelled }
        if cancelledMine.isEmpty {
            XCTAssertTrue(found.isEmpty)
        } else {
            XCTAssertEqual(found.count, 1)
            XCTAssertTrue(found[0].fingerprint.hasPrefix("cancel|"))
        }
        XCTAssertTrue(LineDisruption.detect(firstLine, in: base, now: now).allSatisfy { $0.fingerprint.hasPrefix("alert|") })

        var ledger = DisruptionLedger()
        XCTAssertEqual(ledger.takeNew(found, now: now).count, found.count)
        XCTAssertTrue(ledger.takeNew(found, now: now.addingTimeInterval(600)).isEmpty)
        XCTAssertEqual(ledger.takeNew(found, now: now.addingTimeInterval(3 * 24 * 3600)).count, found.count)
        XCTAssertEqual(LineDisruption.stableHash("abc"), LineDisruption.stableHash("abc"))
        XCTAssertNotEqual(LineDisruption.stableHash("abc"), LineDisruption.stableHash("abd"))
    }

    func testArrivalShareMessages() {
        let now = date("2026-10-13T10:00:00Z")
        let later = now.addingTimeInterval(900)
        let msg = ArrivalShare.message(to: "Odeonsplatz", arrival: later, tz: "Europe/Berlin", delayMinutes: 0, now: now)
        XCTAssertTrue(msg.contains("Odeonsplatz"))
        XCTAssertTrue(msg.contains(Fmt.time(later, tz: "Europe/Berlin")))
        let late = ArrivalShare.message(to: "Odeonsplatz", arrival: later, tz: "Europe/Berlin", delayMinutes: 5, now: now)
        XCTAssertTrue(late.contains("5"))
        XCTAssertGreaterThan(late.count, msg.count)
        let arrived = ArrivalShare.message(to: "Odeonsplatz", arrival: now.addingTimeInterval(-60), tz: nil, delayMinutes: 0, now: now)
        XCTAssertNotEqual(arrived, msg)
        XCTAssertTrue(ArrivalShare.shifted(sharedArrival: now, current: now.addingTimeInterval(240)))
        XCTAssertFalse(ArrivalShare.shifted(sharedArrival: now, current: now.addingTimeInterval(60)))
    }

    // MARK: Look like Apple Maps' transit view (Dec 2026)

    private func hubSegment(_ a: (String, Double, Double, Double), _ b: (String, Double, Double, Double), mode: String) -> String {
        """
        {"trips":[{"tripId":"t\(a.0)\(b.0)","displayName":"X"}],"mode":"\(mode)","distance":1000,
         "from":{"name":"\(a.0)","stopId":"\(a.0)","lat":\(a.1),"lon":\(a.2),"importance":\(a.3)},
         "to":{"name":"\(b.0)","stopId":"\(b.0)","lat":\(b.1),"lon":\(b.2),"importance":\(b.3)},
         "departure":"2026-11-28T11:00:00Z","arrival":"2026-11-28T11:05:00Z",
         "scheduledDeparture":"2026-11-28T11:00:00Z","scheduledArrival":"2026-11-28T11:05:00Z",
         "realTime":false,"polyline":""}
        """
    }

    private func viennaHubs() throws -> [TripSegment] {
        // Importance as MOTIS gives it for Vienna (Hbf 0.0101, Meidling 0.0083), measured 4.12.2026.
        let json = [
            hubSegment(("Wien Hbf", 48.1852, 16.3772, 0.0101), ("Wien Meidling", 48.1745, 16.3338, 0.0083), mode: "SUBURBAN"),
            hubSegment(("Wien Westbahnhof", 48.1966, 16.3378, 0.006), ("Wien Floridsdorf", 48.2566, 16.4004, 0.005), mode: "REGIONAL_RAIL"),
            hubSegment(("Stephansplatz", 48.2083, 16.3720, 0.004), ("Karlsplatz", 48.2003, 16.3696, 0.003), mode: "SUBWAY"),
            hubSegment(("Tram A", 48.2200, 16.3000, 0.5), ("Tram B", 48.2300, 16.3100, 0.5), mode: "TRAM"),
        ].joined(separator: ",")
        return try decoder.decode([TripSegment].self, from: Data("[\(json)]".utf8))
    }

    func testHubsMarkRailAndOnePrimaryName() throws {
        let hubs = LiveMap.hubs(try viennaHubs(), filter: .all, spanMeters: 25_000)
        XCTAssertEqual(hubs.first?.name, "Wien Hbf")
        XCTAssertEqual(hubs.filter(\.primary).map(\.name), ["Wien Hbf"], "only the biggest station gets the big name")
        XCTAssertTrue(hubs.first { $0.name == "Wien Meidling" }?.rail == true)
        XCTAssertEqual(hubs.first { $0.name == "Stephansplatz" }?.rail, false, "metro only: a light dot")
        XCTAssertFalse(hubs.contains { $0.name.hasPrefix("Tram") }, "trams have no station dots")
        // An eighth of 25 km apart: Karlsplatz is 900 m from Stephansplatz and stays a dot.
        XCTAssertEqual(hubs.first { $0.name == "Karlsplatz" }?.labeled, false)
        XCTAssertLessThanOrEqual(hubs.filter(\.labeled).count, LiveMap.maxHubLabels)
    }

    func testOverviewHubsAreFewAndNamed() throws {
        let hubs = LiveMap.hubs(try viennaHubs(), filter: .all, spanMeters: 60_000, tier: .overview)
        XCTAssertTrue(hubs.allSatisfy(\.labeled), "over a region only named stations, no loose dots")
        XCTAssertLessThanOrEqual(hubs.count, LiveMap.maxOverviewHubs)
        XCTAssertEqual(hubs.first?.name, "Wien Hbf")
        XCTAssertTrue(hubs.first?.primary == true)
        XCTAssertFalse(hubs.contains { $0.name == "Wien Westbahnhof" }, "a sixth of 60 km from the Hbf: no second name")
    }

    func testLineWidthsAreThinLikeApple() {
        XCTAssertEqual(LiveMap.lineWidth("SUBURBAN", tier: .detail), 4)
        XCTAssertEqual(LiveMap.lineWidth("SUBWAY", tier: .detail), 4)
        XCTAssertEqual(LiveMap.lineWidth("TRAM", tier: .detail), 3)
        XCTAssertEqual(LiveMap.lineWidth("BUS", tier: .detail), 2.5)
        XCTAssertEqual(LiveMap.lineWidth("REGIONAL_RAIL", tier: .city), 2.25)
        XCTAssertEqual(LiveMap.lineWidth("SUBWAY", tier: .overview), 2.25)
        XCTAssertEqual(LiveMap.lineWidth("TRAM", tier: .city), 1.25)
        XCTAssertEqual(LiveMap.lineWidth("BUS", tier: .city), 1)
        XCTAssertEqual(LiveMap.casingWidth("SUBWAY", tier: .detail), 6, "a 1 pt edge on each side")
        XCTAssertNil(LiveMap.casingWidth("SUBWAY", tier: .city), "zoomed out no edge")
        XCTAssertEqual(LiveMap.lineAlpha(LiveMap.cityGreyHex, tier: .city), 0.8)
        XCTAssertEqual(LiveMap.lineAlpha(LiveMap.railBlueHex, tier: .city), 1)
        XCTAssertEqual(LiveMap.lineAlpha(LiveMap.cityGreyHex, tier: .city, mode: "TRAM"), 0.8)
        XCTAssertEqual(LiveMap.lineAlpha(LiveMap.cityGreyHex, tier: .city, mode: "BUS"), 0.55, "buses a step quieter")
        XCTAssertEqual(LiveMap.lineAlpha(LiveMap.cityGreyHex, tier: .detail, mode: "BUS"), 1)
        XCTAssertEqual(LiveMap.lineAlpha("E3000F", tier: .city, mode: "BUS"), 0.8, "coloured buses a little lighter over a city")
        XCTAssertEqual(LiveMap.lineAlpha("E3000F", tier: .city, mode: "TRAM"), 1)
        XCTAssertTrue(LiveMap.moves("BUS", tier: .city))
        XCTAssertTrue(LiveMap.moves("TRAM", tier: .city))
        XCTAssertFalse(LiveMap.moves("BUS", tier: .overview))
        XCTAssertEqual(LiveMap.dotSize(.city), 8)
        XCTAssertEqual(LiveMap.dotSize(.overview), 6)
    }

    func testDarkMapColours() {
        XCTAssertEqual(LiveMap.strokeHex(LiveMap.railBlueHex, dark: true), LiveMap.railBlueDarkHex)
        XCTAssertEqual(LiveMap.strokeHex(LiveMap.cityGreyHex, dark: true), LiveMap.cityGreyDarkHex)
        XCTAssertEqual(LiveMap.strokeHex(LiveMap.railBlueHex, dark: false), LiveMap.railBlueHex)
        XCTAssertEqual(LiveMap.strokeHex("E3000F", dark: true), "E3000F", "line colours stay as they are")
        // #335: the dark station symbols are lifted on a dark map, light maps keep them.
        for mode in ["LONG_DISTANCE", "NIGHT_RAIL", "SUBWAY", "TRAM", "SUBURBAN", "REGIONAL_RAIL"] {
            let hex = LiveMap.symbolHex(mode, dark: true)
            let c = try! XCTUnwrap(LineColors.RGB(hex: hex))
            XCTAssertGreaterThanOrEqual(LineColors.contrast(c, LineColors.darkSurface), LiveMap.minimumSymbolContrast, mode)
            XCTAssertGreaterThanOrEqual(LineColors.contrast(c, LineColors.white), 2.5, "\(mode): the white symbol stays readable")
            XCTAssertEqual(LiveMap.symbolHex(mode, dark: false), ModeStyle.defaultHex(mode))
        }
    }

    func testZoomedOutAsksForMoreTime() {
        XCTAssertEqual(LiveMap.window(tier: .detail, wide: false, first: true), 300)
        XCTAssertEqual(LiveMap.window(tier: .detail, wide: false, first: false), 240)
        XCTAssertEqual(LiveMap.window(tier: .city, wide: false, first: false), 900)
        XCTAssertEqual(LiveMap.window(tier: .overview, wide: false, first: true), 1800)
        XCTAssertEqual(LiveMap.window(tier: .overview, wide: true, first: true), 1200)
    }

    func testCrowdedBadgesBecomeDots() {
        func v(_ id: String, _ mode: String, _ lat: Double) -> LiveVehicle {
            LiveVehicle(id: id, name: id, mode: mode, colorHex: "E3000F", coordinate: LatLon(lat: lat, lon: 11.57),
                        heading: nil, nextStop: "X", delayMinutes: 0, realTime: true)
        }
        // 1 m a point: badges need 40 m. The bus right beside the S-Bahn gives way, the far tram keeps its name.
        let out = LiveMap.declutter([v("bus", "BUS", 48.13701), v("s8", "SUBURBAN", 48.13700), v("tram", "TRAM", 48.1380)],
                                    metersPerPoint: 1)
        XCTAssertEqual(out.map(\.id), ["bus", "s8", "tram"], "order kept")
        XCTAssertTrue(out[0].compact)
        XCTAssertEqual(out[0].dotSize, LiveMap.dotSize(.city))
        XCTAssertFalse(out[1].compact)
        XCTAssertFalse(out[2].compact)
        // Zoomed in far enough, everyone keeps the badge.
        XCTAssertTrue(LiveMap.declutter(out.map { var x = $0; x.compact = false; return x }, metersPerPoint: 0.01).allSatisfy { !$0.compact })
    }

    func testShapeCapKeepsTrains() {
        let pts = [LatLon(lat: 48, lon: 11), LatLon(lat: 48.01, lon: 11)]
        let buses = (0..<LiveMap.maxShapes).map { LineShape(id: "b\($0)", mode: "BUS", colorHex: "8E949C", points: pts) }
        let train = LineShape(id: "s1", mode: "SUBURBAN", colorHex: "3F7BE0", points: pts)
        let kept = LiveMap.capped(buses + [train])
        XCTAssertEqual(kept.count, LiveMap.maxShapes)
        XCTAssertEqual(kept.last?.id, "s1", "the train is kept, and drawn on top")
    }

    func testCityViewDrawsBusesButNoLongStraightHops() throws {
        // Dec 2026: buses over the whole city view; a bus hop without a shape 6 km long is no line there.
        let near = hubSegment(("A", 48.20, 16.30, 0), ("B", 48.205, 16.30, 0), mode: "BUS")
            .replacingOccurrences(of: "\"polyline\":\"\"", with: "\"polyline\":\"_aeeH_rnbBg^?\"")
        let far = hubSegment(("C", 48.20, 16.40, 0), ("D", 48.255, 16.40, 0), mode: "BUS")
            .replacingOccurrences(of: "\"polyline\":\"\"", with: "\"polyline\":\"_aeeH_cbcBwvI?\"")
        let segs = try decoder.decode([TripSegment].self, from: Data("[\(near),\(far)]".utf8))
        let city = LiveMap.build(segs, filter: .all, precision: 5, tolerance: 1, tier: .city, buses: true)
        XCTAssertEqual(city.shapes.count, 1, "the short bus hop stays, the long straight one goes")
        let detail = LiveMap.build(segs, filter: .all, precision: 5, tolerance: 1, tier: .detail, buses: true)
        XCTAssertEqual(detail.shapes.count, 2, "close in both stay")
        XCTAssertTrue(LiveMap.shows("BUS", tier: .city, buses: true))
        XCTAssertFalse(LiveMap.shows("COACH", tier: .city, buses: true))
    }

    func testPinsJumpAfterAPauseInsteadOfRacing() {
        // #368: back from the background, vehicles raced minutes of travel in one glide.
        let a = LatLon(lat: 48.20, lon: 16.37), near = LatLon(lat: 48.2001, lon: 16.37), far = LatLon(lat: 48.22, lon: 16.37)
        XCTAssertTrue(LiveMap.shouldGlide(from: a, to: near, glide: 2.5, sinceLastUpdate: 2), "a normal tick glides")
        XCTAssertFalse(LiveMap.shouldGlide(from: a, to: near, glide: 2.5, sinceLastUpdate: 90), "after a pause the pin jumps")
        XCTAssertFalse(LiveMap.shouldGlide(from: a, to: near, glide: 2.5, sinceLastUpdate: nil), "the first update jumps")
        XCTAssertFalse(LiveMap.shouldGlide(from: a, to: far, glide: 2.5, sinceLastUpdate: 2), "2 km in 2.5 s is a jump, not a train")
    }
}

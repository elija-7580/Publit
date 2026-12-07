import XCTest
@testable import Publit

/// Own tickets (Deutschlandticket, KlimaTicket, GA …): routes only use rides the tickets cover.
final class OwnTicketTests: XCTestCase {
    private func leg(_ mode: String, _ name: String? = nil, agency: String? = nil,
                     from: String? = nil, to: String? = nil) -> Leg {
        func q(_ s: String?) -> String { s.map { "\"\($0)\"" } ?? "null" }
        let json = """
        {"mode":"\(mode)","from":{"name":"A","lat":48.1,"lon":11.5,"stopId":\(q(from))},"to":{"name":"B","lat":48.2,"lon":11.6,"stopId":\(q(to))},
         "duration":600,"startTime":"2026-11-15T10:00:00Z","endTime":"2026-11-15T10:10:00Z","scheduledStartTime":"2026-11-15T10:00:00Z","scheduledEndTime":"2026-11-15T10:10:00Z","realTime":false,"legGeometry":{"points":"","precision":6,"length":0},
         "routeShortName":\(q(name)),"agencyName":\(q(agency))}
        """
        return try! TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    private func trip(_ legs: [Leg]) -> Itinerary {
        Itinerary(id: "t", duration: 600, startTime: legs[0].startTime, endTime: legs[0].endTime, transfers: legs.count - 1, legs: legs)
    }

    // Real stop IDs from Transitous.
    let munich = "de-DELFI_de:09162:100:11:12", berlin = "de-DELFI_de:11000:900003200:3:54"
    let salzburg = "de-DELFI_at:45:50002", salzburgAT = "at-Railway-Current-Reference-Data-2026_at:45:50002:0:8"
    let wienHbf = "at-Railway-Current-Reference-Data-2026_at:49:1349:0:28", krems = "at-Railway-Current-Reference-Data-2026_at:43:3993:0:11"
    let wienU = "at-PTA-Eastern-Region-Flex-2026_at:49:491:0:5", airport = "at-Railway-Current-Reference-Data-2026_at:43:5764:0:3"
    let zurich = "ch-opentransportdataswiss26_ch:1:sloid:3000:8:15", bern = "ch-opentransportdataswiss26_ch:1:sloid:7000:6:12"
    let basel = "de-DELFI_ch:1:sloid:10", freiburg = "de-DELFI_de:08311:6508:3:1"

    func testStopArea() {
        XCTAssertEqual(StopArea(stopId: salzburg), StopArea(country: "at", state: 45))
        XCTAssertEqual(StopArea(stopId: krems), StopArea(country: "at", state: 43))
        XCTAssertEqual(StopArea(stopId: munich), StopArea(country: "de"))
        XCTAssertEqual(StopArea(stopId: zurich), StopArea(country: "ch"))
        XCTAssertEqual(StopArea(stopId: "de-DELFI_de:05113:9289_G"), StopArea(country: "de"))
        XCTAssertEqual(StopArea(stopId: "de-VBN_000000100063"), StopArea(country: "de"))
        XCTAssertNil(StopArea(stopId: nil))
        XCTAssertNil(StopArea(stopId: "12345"))
    }

    func testDeutschlandticketCoversLocalAndRegionalOnly() {
        let dt = OwnTicket.deutschlandticket
        XCTAssertTrue(dt.covers(leg("WALK")))
        XCTAssertTrue(dt.covers(leg("BUS", "54")))
        XCTAssertTrue(dt.covers(leg("SUBURBAN", "S1")))
        XCTAssertTrue(dt.covers(leg("REGIONAL_RAIL", "RE 1")))
        XCTAssertTrue(dt.covers(leg("RAIL", "RB 33")))
        XCTAssertFalse(dt.covers(leg("HIGHSPEED_RAIL", "ICE 615")))
        XCTAssertFalse(dt.covers(leg("COACH", "N850")))
        XCTAssertFalse(dt.covers(leg("RAIL", "IC 2013")))
        XCTAssertFalse(dt.covers(leg("RAIL", "FLX 1240")))
        XCTAssertFalse(dt.covers(leg("RAIL", "1240", agency: "FlixTrain")))
        // Across the border to Salzburg yes, within Austria no.
        XCTAssertTrue(dt.covers(leg("REGIONAL_RAIL", "RE5", from: munich, to: salzburg)))
        XCTAssertFalse(dt.covers(leg("REGIONAL_RAIL", "REX 2817", from: krems, to: wienHbf)))
    }

    func testBahnCard100AddsDBLongDistanceInGermany() {
        let bc = OwnTicket.bahncard100
        XCTAssertTrue(bc.covers(leg("HIGHSPEED_RAIL", "29", agency: "DB Fernverkehr AG", from: munich, to: berlin)))
        XCTAssertTrue(bc.covers(leg("BUS", "100", from: berlin, to: berlin)))
        XCTAssertFalse(bc.covers(leg("RAIL", "FLX 1240", agency: "FlixTrain", from: berlin, to: munich)))
        XCTAssertFalse(bc.covers(leg("HIGHSPEED_RAIL", "ICE 1211", from: munich, to: salzburg)))
        XCTAssertFalse(bc.covers(leg("HIGHSPEED_RAIL", "ICE 374", from: basel, to: freiburg)))
    }

    func testKlimaTicketCoversAllOfAustria() {
        let kt = OwnTicket.klimaticket
        XCTAssertTrue(kt.covers(leg("LONG_DISTANCE", "RJX 265", from: salzburgAT, to: wienHbf)))
        XCTAssertTrue(kt.covers(leg("SUBWAY", "U4", from: wienU, to: wienU)))
        XCTAssertFalse(kt.covers(leg("HIGHSPEED_RAIL", "ICE 1211", from: munich, to: salzburg)))
        XCTAssertFalse(kt.covers(leg("BUS", "CAT", agency: "City Air Terminal Betriebsgesellschaft m.b.H.", from: wienHbf, to: airport)))
        XCTAssertFalse(kt.covers(leg("BUS", "VAB 4", agency: "Österreichische Postbus AG", from: wienU, to: airport)))
        XCTAssertFalse(kt.covers(leg("NIGHT_RAIL", "NJ 466", from: wienHbf, to: salzburgAT)))
    }

    func testRegionalTicketsKeepToTheirStates() {
        let ride = leg("REGIONAL_RAIL", "REX 2817", from: krems, to: wienHbf)
        XCTAssertFalse(OwnTicket.vorRegion.covers(ride))
        XCTAssertTrue(OwnTicket.vorMetropolregion.covers(ride))
        XCTAssertFalse(OwnTicket.wienJahreskarte.covers(ride))
        XCTAssertTrue(OwnTicket.wienJahreskarte.covers(leg("SUBWAY", "U4", from: wienU, to: wienU)))
        XCTAssertTrue(OwnTicket.klimaticketSalzburg.covers(leg("BUS", "25", from: salzburgAT, to: salzburgAT)))
        XCTAssertFalse(OwnTicket.klimaticketSalzburg.covers(leg("LONG_DISTANCE", "RJX 265", from: salzburgAT, to: wienHbf)))
        // No stop IDs: a regional ticket cannot tell.
        XCTAssertFalse(OwnTicket.klimaticketTirol.covers(leg("BUS", "R")))
    }

    func testGACoversSwitzerland() {
        XCTAssertTrue(OwnTicket.generalabonnement.covers(leg("LONG_DISTANCE", "IC1", from: zurich, to: bern)))
        XCTAssertFalse(OwnTicket.generalabonnement.covers(leg("HIGHSPEED_RAIL", "ICE 374", from: basel, to: freiburg)))
    }

    func testAnyTicketMayCoverARide() {
        let it = trip([leg("HIGHSPEED_RAIL", "ICE 1211", from: munich, to: salzburg)])
        XCTAssertFalse(OwnTicket.covers(it, with: [.deutschlandticket, .klimaticket]))
        let it2 = trip([leg("REGIONAL_RAIL", "RE5", from: munich, to: salzburg),
                                          leg("LONG_DISTANCE", "RJX 265", from: salzburgAT, to: wienHbf)])
        XCTAssertTrue(OwnTicket.covers(it2, with: [.deutschlandticket, .klimaticket]))
        XCTAssertFalse(OwnTicket.covers(it2, with: [.deutschlandticket]))
        XCTAssertTrue(OwnTicket.covers(it2, with: []))
    }

    func testSearchLeavesOutModesNoTicketCovers() {
        var o = RouteOptions()
        XCTAssertNil(o.transitModesValue)
        o.tickets = [.deutschlandticket]
        var modes = Set(o.transitModesValue!.split(separator: ",").map(String.init))
        XCTAssertTrue(modes.isSuperset(of: ["REGIONAL_RAIL", "SUBURBAN", "BUS", "TRAM", "SUBWAY"]))
        // "RAIL" would bring every ICE back (MOTIS meta mode).
        XCTAssertTrue(modes.isDisjoint(with: ["RAIL", "HIGHSPEED_RAIL", "LONG_DISTANCE", "NIGHT_RAIL", "COACH", "AIRPLANE"]))
        o.tickets.insert(.klimaticket)
        modes = Set(o.transitModesValue!.split(separator: ",").map(String.init))
        XCTAssertTrue(modes.contains("HIGHSPEED_RAIL"))
        XCTAssertFalse(modes.contains("COACH"))
        o.tickets = [.deutschlandticket]
        o.modes.set(.bus, on: false)
        XCTAssertFalse(o.transitModesValue!.contains("BUS"))
        XCTAssertEqual(o.activeCount, 2)
        XCTAssertTrue(o.summary!.contains("Deutschlandticket"))
        XCTAssertNotEqual(o.key, RouteOptions().key)
    }

    func testStoredOptions() throws {
        // Builds 72–81: one Deutschlandticket switch.
        let old = try JSONDecoder().decode(RouteOptions.self, from: Data(#"{"wheelchair":true,"localTicket":true}"#.utf8))
        XCTAssertEqual(old.tickets, [.deutschlandticket])
        let none = try JSONDecoder().decode(RouteOptions.self, from: Data(#"{"wheelchair":true}"#.utf8))
        XCTAssertTrue(none.tickets.isEmpty)
        var o = RouteOptions(); o.tickets = [.klimaticket, .generalabonnement]
        let back = try JSONDecoder().decode(RouteOptions.self, from: JSONEncoder().encode(o))
        XCTAssertEqual(back.tickets, o.tickets)
    }

    // MARK: Without long-distance trains (#119)

    func testRegionalOnlyLeavesOutLongDistanceTrains() throws {
        var o = RouteOptions()
        XCTAssertFalse(o.filtersRides)
        o.regionalOnly = true
        XCTAssertTrue(o.filtersRides)
        XCTAssertFalse(o.isDefault)
        XCTAssertEqual(o.activeCount, 1)
        XCTAssertNotEqual(o.key, RouteOptions().key)
        XCTAssertNotNil(o.summary)
        let modes = Set(try XCTUnwrap(o.transitModesValue).split(separator: ",").map(String.init))
        XCTAssertTrue(modes.isSuperset(of: ["REGIONAL_RAIL", "REGIONAL_FAST_RAIL", "SUBURBAN", "BUS", "COACH", "TRAM", "SUBWAY", "FERRY"]))
        XCTAssertTrue(modes.isDisjoint(with: ["RAIL", "HIGHSPEED_RAIL", "LONG_DISTANCE", "NIGHT_RAIL"]))
        // Ride by ride: by mode, and by name for feeds that file an IC as a plain train.
        XCTAssertTrue(o.allows(trip([leg("REGIONAL_RAIL", "RE 5"), leg("BUS", "100")])))
        XCTAssertTrue(o.allows(trip([leg("WALK")])))
        XCTAssertFalse(o.allows(trip([leg("REGIONAL_RAIL", "RE 5"), leg("HIGHSPEED_RAIL", "ICE 512")])))
        XCTAssertFalse(o.allows(trip([leg("RAIL", "IC 2012")])))
        XCTAssertFalse(o.allows(trip([leg("NIGHT_RAIL", "NJ 40")])))
        // Switched off, and together with other choices.
        XCTAssertTrue(RouteOptions().allows(trip([leg("HIGHSPEED_RAIL", "ICE 512")])))
        o.modes.set(.bus, on: false)
        XCTAssertFalse(try XCTUnwrap(o.transitModesValue).contains("BUS"))
        o.tickets = [.klimaticket]
        XCTAssertFalse(try XCTUnwrap(o.transitModesValue).contains("HIGHSPEED_RAIL"), "the switch wins over a ticket that covers them")
    }

    func testRegionalOnlyIsStoredAndOldOptionsLoadWithoutIt() throws {
        let old = try JSONDecoder().decode(RouteOptions.self, from: Data(#"{"wheelchair":true}"#.utf8))
        XCTAssertFalse(old.regionalOnly)
        var o = RouteOptions(); o.regionalOnly = true
        let back = try JSONDecoder().decode(RouteOptions.self, from: JSONEncoder().encode(o))
        XCTAssertTrue(back.regionalOnly)
        XCTAssertEqual(back, o)
    }

    // MARK: Without long-distance buses (wish #35)

    func testNoCoachesLeavesOutLongDistanceBusesOnly() throws {
        var o = RouteOptions()
        o.noCoaches = true
        XCTAssertTrue(o.filtersRides)
        XCTAssertFalse(o.isDefault)
        XCTAssertEqual(o.activeCount, 1)
        XCTAssertNotEqual(o.key, RouteOptions().key)
        XCTAssertEqual(o.summary, "Without long-distance buses")
        let modes = Set(try XCTUnwrap(o.transitModesValue).split(separator: ",").map(String.init))
        XCTAssertTrue(modes.isSuperset(of: ["BUS", "HIGHSPEED_RAIL", "REGIONAL_RAIL", "TRAM", "SUBWAY"]))
        XCTAssertFalse(modes.contains("COACH"))
        XCTAssertFalse(modes.contains("RAIL"))
        // City buses stay; FlixBus goes, also when a feed files it as a plain bus; FlixTrain is a train.
        XCTAssertTrue(o.allows(trip([leg("BUS", "13A", agency: "Wiener Linien GmbH & Co KG")])))
        XCTAssertFalse(o.allows(trip([leg("COACH", "FlixBus N1533", agency: "FlixBus-eu")])))
        XCTAssertFalse(o.allows(trip([leg("BUS", "N1533", agency: "FlixBus")])))
        XCTAssertTrue(o.allows(trip([leg("LONG_DISTANCE", "FLX 10", agency: "FlixTrain")])))
        let back = try JSONDecoder().decode(RouteOptions.self, from: JSONEncoder().encode(o))
        XCTAssertTrue(back.noCoaches)
        let old = try JSONDecoder().decode(RouteOptions.self, from: Data(#"{"wheelchair":true}"#.utf8))
        XCTAssertFalse(old.noCoaches)
    }

    // MARK: Via a station (wish #35)

    func testViaStationBecomesQueryParameters() {
        let from = LatLon(lat: 48.185, lon: 16.376), to = LatLon(lat: 47.813, lon: 13.045)
        func query(_ stops: PlanStops) -> [String: String] {
            Dictionary(uniqueKeysWithValues: TransitousClient.planQuery(from: from, to: to, time: nil, arriveBy: false, stops: stops)
                .map { ($0.name, $0.value ?? "") })
        }
        XCTAssertNil(query(.none)["via"])
        XCTAssertNil(query(.none)["viaMinimumStay"])
        let linz = "at-Railway-Current-Reference-Data-2026_Pat:44:41164"
        var d = query(PlanStops(from: wienHbf, to: salzburgAT, via: linz, viaStay: 30))
        XCTAssertEqual(d["via"], linz)
        XCTAssertEqual(d["viaMinimumStay"], "30")
        XCTAssertEqual(d["fromPlace"], wienHbf)
        // Coordinates instead of stop IDs (the fallback) keep the station in between.
        let fallback = PlanStops(from: wienHbf, to: nil, via: linz, viaStay: 0).viaOnly
        XCTAssertNil(fallback.from)
        d = query(fallback)
        XCTAssertEqual(d["via"], linz)
        XCTAssertEqual(d["viaMinimumStay"], "0")
        XCTAssertEqual(PlanStops(from: wienHbf, to: nil, via: linz).forFirstMile(.bike).via, linz)
    }

    func testViaChangesTheSearch() async {
        await MainActor.run {
            let m = PlanModel()
            let before = m.queryKey
            let linz = SavedPlace(id: "linz", name: "Linz Hbf", subtitle: nil, lat: 48.29, lon: 14.29, stopId: "x:linz")
            m.addVia(PlanVia(place: linz, stopId: "x:linz"))
            let through = m.queryKey
            XCTAssertNotEqual(through, before)
            m.setViaStay(60, at: 0)
            XCTAssertNotEqual(m.queryKey, through)
            XCTAssertEqual(PlanVia.stayTitle(0), "Ride through")
            XCTAssertEqual(PlanVia.stayTitle(60), "Stay at least 1 h")
        }
    }

    func testViaGoesThroughTheNearestStop() {
        let c = LatLon(lat: 48.29, lon: 14.29)
        func stop(_ id: String, _ lat: Double) -> MapStop {
            try! JSONDecoder().decode(MapStop.self, from: Data(#"{"name":"\#(id)","stopId":"\#(id)","lat":\#(lat),"lon":14.29}"#.utf8))
        }
        XCTAssertEqual(PlanVia.nearest([stop("far", 48.30), stop("near", 48.291)], to: c)?.stopId, "near")
        XCTAssertNil(PlanVia.nearest([stop("far", 48.31)], to: c), "more than 1.2 km away")
    }

    func testRecognisesSavedTickets() {
        XCTAssertEqual(OwnTicket.recognise("Deutschland-Ticket Job"), .deutschlandticket)
        XCTAssertEqual(OwnTicket.recognise("D-Ticket"), .deutschlandticket)
        XCTAssertEqual(OwnTicket.recognise("KlimaTicket Ö Classic"), .klimaticket)
        XCTAssertEqual(OwnTicket.recognise("VOR KlimaTicket MetropolRegion"), .vorMetropolregion)
        XCTAssertEqual(OwnTicket.recognise("KlimaTicket Region"), .vorRegion)
        XCTAssertEqual(OwnTicket.recognise("KlimaTicket OÖ"), .klimaticketOOE)
        XCTAssertEqual(OwnTicket.recognise("BahnCard 100"), .bahncard100)
        XCTAssertEqual(OwnTicket.recognise("GA 2. Klasse"), .generalabonnement)
        XCTAssertNil(OwnTicket.recognise("Sparschiene Wien–Graz"))
        XCTAssertNil(OwnTicket.recognise("Gate 4"))
    }
}

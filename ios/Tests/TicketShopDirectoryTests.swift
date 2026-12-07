// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// #90, step 1: every ride gets the right operator's or network's ticket shop, or an honest "unknown".
final class TicketShopDirectoryTests: XCTestCase {
    private struct Stop {
        var lat: Double
        var lon: Double
        var stopId: String? = nil
        var tz: String? = nil
    }

    private func leg(_ mode: String, agency: String?, from: Stop, to: Stop? = nil, agencyUrl: String? = nil,
                     fareUrl: String? = nil, booking: String? = nil, line: String = "1") throws -> Leg {
        func place(_ s: Stop, _ name: String) -> [String: Any] {
            var p: [String: Any] = ["name": name, "lat": s.lat, "lon": s.lon]
            if let id = s.stopId { p["stopId"] = id }
            if let tz = s.tz { p["tz"] = tz }
            return p
        }
        var json: [String: Any] = [
            "mode": mode, "from": place(from, "A"), "to": place(to ?? from, "B"), "duration": 600,
            "startTime": "2026-12-01T08:00:00Z", "endTime": "2026-12-01T08:10:00Z",
            "scheduledStartTime": "2026-12-01T08:00:00Z", "scheduledEndTime": "2026-12-01T08:10:00Z",
            "realTime": false, "routeShortName": line, "tripId": "t1",
            "legGeometry": ["points": "", "precision": 6, "length": 0],
        ]
        if let agency { json["agencyName"] = agency }
        if let agencyUrl { json["agencyUrl"] = agencyUrl }
        if let fareUrl { json["agencyFareUrl"] = fareUrl }
        if let booking { json["ticketUrls"] = ["web": booking] }
        let data = try JSONSerialization.data(withJSONObject: json)
        return try TransitousClient.makeDecoder().decode(Leg.self, from: data)
    }

    private func route(_ legs: [Leg]) -> Itinerary {
        Itinerary(id: "r", duration: 600, startTime: legs[0].startTime, endTime: legs[legs.count - 1].endTime,
                  transfers: max(0, legs.count - 1), legs: legs)
    }

    private let nowhere = Stop(lat: 0, lon: 0)

    // MARK: - Agency name → shop

    func testNationalRailwaysByAgencyName() {
        let cases: [(String, String)] = [
            ("ÖBB-Personenverkehr AG", "ÖBB"), ("Nightjet", "ÖBB"), ("Schweizerische Bundesbahnen SBB", "SBB"),
            ("Trenitalia S.p.A.", "Trenitalia"), ("SNCF Voyageurs", "SNCF Connect"), ("TER Hauts-de-France", "SNCF Connect"),
            ("RENFE Operadora", "Renfe"), ("NS", "NS"), ("SNCB/NMBS", "SNCB"), ("České dráhy, a.s.", "České dráhy"),
            ("MÁV-START Zrt.", "MÁV"), ("PKP Intercity S.A.", "PKP Intercity"), ("Iarnród Éireann", "Iarnród Éireann"),
            ("Italo - Nuovo Trasporto Viaggiatori", "Italo"), ("WESTbahn Management GmbH", "WESTbahn"), ("Eurostar", "Eurostar"),
            ("Vy", "Vy"), ("VR-Yhtymä", "VR"), ("Hellenic Train", "Hellenic Train"), ("LTG Link", "LTG Link"),
        ]
        for (agency, shop) in cases {
            XCTAssertEqual(TicketShopDirectory.shop(forOperator: agency)?.name, shop, agency)
        }
    }

    func testMostSpecificAliasWins() {
        XCTAssertEqual(TicketShopDirectory.shop(forOperator: "DB Regio AG S-Bahn München")?.name, "MVV")
        XCTAssertEqual(TicketShopDirectory.shop(forOperator: "DB Fernverkehr AG")?.name, "DB")
        XCTAssertEqual(TicketShopDirectory.shop(forOperator: "U-Bahn München")?.name, "MVG")
    }

    func testWholeWordsOnlyAndNoGuessing() {
        XCTAssertNil(TicketShopDirectory.shop(forOperator: "Dbus Bilbao"), "\"db\" is not a word of \"Dbus\"")
        XCTAssertNil(TicketShopDirectory.shop(forOperator: "Nicht in MVV integriert"))
        XCTAssertNil(TicketShopDirectory.shop(forOperator: "Autobuses Pérez"))
        XCTAssertNil(TicketShopDirectory.shop(forOperator: ""))
        XCTAssertEqual(TicketShopDirectory.words("ÖBB-Personenverkehr AG"), ["obb", "personenverkehr", "ag"])
    }

    // MARK: - Feed and time zone → country → national railway

    func testCountryFromStopIdThenTimeZone() throws {
        let fromFeed = try leg("REGIONAL_RAIL", agency: nil, from: Stop(lat: 50, lon: 14, stopId: "cz-CIS_123"))
        XCTAssertEqual(TicketShopDirectory.country(of: fromFeed), "cz")
        let national = try leg("REGIONAL_RAIL", agency: nil, from: Stop(lat: 47.8, lon: 13, stopId: "de-DELFI_at:45:50002"))
        XCTAssertEqual(TicketShopDirectory.country(of: national), "at")
        let byZone = try leg("RAIL", agency: nil, from: Stop(lat: 44.4, lon: 26.1, tz: "Europe/Bucharest"))
        XCTAssertEqual(TicketShopDirectory.country(of: byZone), "ro")
        XCTAssertNil(TicketShopDirectory.country(of: try leg("RAIL", agency: nil, from: nowhere)))
    }

    func testTrainWithUnknownOperatorGoesToTheNationalRailway() throws {
        let train = try leg("REGIONAL_RAIL", agency: "Arriva vlaky", from: Stop(lat: 49.2, lon: 16.6, stopId: "cz-CIS_9"))
        let link = try XCTUnwrap(TicketLinks.link(for: train))
        XCTAssertEqual(link.source, .nationalRail)
        XCTAssertEqual(link.seller, "České dráhy")
        XCTAssertEqual(link.url.host, "www.cd.cz")
        let british = try leg("RAIL", agency: "Avanti West Coast", from: Stop(lat: 53.0, lon: -2.2, tz: "Europe/London"))
        XCTAssertEqual(TicketLinks.link(for: british)?.url.host, "www.nationalrail.co.uk")
    }

    func testBusWithUnknownOperatorIsNotSentToTheRailway() throws {
        let bus = try leg("BUS", agency: "Autobuses Pérez", from: Stop(lat: 37.0, lon: -4.0, tz: "Europe/Madrid"))
        XCTAssertNil(TicketLinks.link(for: bus))
        XCTAssertEqual(TicketLinks.operatorsWithoutShop(route([bus])), ["Autobuses Pérez"])
    }

    // MARK: - Region → network

    func testRideInACityGetsItsNetwork() throws {
        let tram = try leg("TRAM", agency: "Some Tram Company", from: Stop(lat: 50.94, lon: 6.96))
        let link = try XCTUnwrap(TicketLinks.link(for: tram))
        XCTAssertEqual(link.source, .network)
        XCTAssertEqual(link.seller, "VRS")
        let lisbon = try leg("SUBWAY", agency: "Metro", from: Stop(lat: 38.72, lon: -9.14))
        XCTAssertEqual(TicketLinks.link(for: lisbon)?.seller, "navegante")
    }

    func testLongDistanceTrainAndOutsideNetworkBusSkipTheCityNetwork() throws {
        let ice = try leg("HIGHSPEED_RAIL", agency: "Unknown Rail", from: Stop(lat: 50.11, lon: 8.66, tz: "Europe/Berlin"))
        XCTAssertEqual(TicketLinks.link(for: ice)?.seller, "DB", "national railway, not RMV")
        let bus = try leg("BUS", agency: "Nicht in MVV integriert", from: Stop(lat: 48.14, lon: 11.56))
        XCTAssertNil(TicketLinks.link(for: bus))
    }

    func testRegionsDoNotOverlap() {
        let all = TransitRegion.all
        for (i, a) in all.enumerated() {
            let centre = LatLon(lat: (a.box.minLat + a.box.maxLat) / 2, lon: (a.box.minLon + a.box.maxLon) / 2)
            XCTAssertEqual(TransitRegion.at(centre)?.network, a.network, "\(a.city) is hidden by an earlier box")
            for b in all[(i + 1)...] {
                let overlap = a.box.minLat < b.box.maxLat && b.box.minLat < a.box.maxLat
                    && a.box.minLon < b.box.maxLon && b.box.minLon < a.box.maxLon
                XCTAssertFalse(overlap, "\(a.city) and \(b.city) overlap")
            }
        }
    }

    // MARK: - Order

    func testFeedLinksComeBeforeTheDirectory() throws {
        let booking = try leg("RAIL", agency: "ÖBB", from: nowhere, booking: "https://shop.example.at/x")
        XCTAssertEqual(TicketLinks.link(for: booking)?.source, .booking)
        let fares = try leg("RAIL", agency: "ÖBB", from: nowhere, fareUrl: "https://fares.example.at")
        XCTAssertEqual(TicketLinks.link(for: fares)?.source, .fares)
        let known = try leg("RAIL", agency: "ÖBB", from: nowhere, agencyUrl: "https://www.oebb.at")
        let link = try XCTUnwrap(TicketLinks.link(for: known))
        XCTAssertEqual(link.source, .shop, "the ticket shop beats the operator's home page")
        XCTAssertEqual(link.url.host, "tickets.oebb.at")
        let unknownWithSite = try leg("BUS", agency: "Postbus Nowhere", from: nowhere, agencyUrl: "www.postbus-nowhere.example")
        XCTAssertEqual(TicketLinks.link(for: unknownWithSite)?.source, .website)
    }

    func testFeedLinksNeverOpenOtherApps() throws {
        let odd = try leg("BUS", agency: "Postbus Nowhere", from: nowhere, agencyUrl: "tel://0800", fareUrl: "sms://1")
        XCTAssertNil(TicketLinks.link(for: odd))
    }

    func testOperatorsSharingANetworkGetOneLink() throws {
        let a = try leg("TRAM", agency: "Tram One", from: Stop(lat: 50.94, lon: 6.96))
        let b = try leg("BUS", agency: "Bus Two", from: Stop(lat: 50.95, lon: 6.97))
        let links = TicketLinks.links(for: route([a, b]))
        XCTAssertEqual(links.map(\.seller), ["VRS"])
        XCTAssertTrue(TicketLinks.operatorsWithoutShop(route([a, b])).isEmpty)
    }

    func testTitlesNameTheSeller() throws {
        let sbahn = try leg("SUBURBAN", agency: "DB Regio AG S-Bahn München", from: Stop(lat: 48.14, lon: 11.56))
        XCTAssertEqual(TicketLinks.link(for: sbahn)?.title, "Fares and tickets: MVV")
    }

    // MARK: - Fallback and data

    func testWebSearchForUnknownOperators() throws {
        let url = try XCTUnwrap(TicketShopDirectory.searchURL(forOperator: "Autobuses Pérez & Hijos"))
        XCTAssertEqual(url.host, "duckduckgo.com")
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value
        XCTAssertEqual(q, "Autobuses Pérez & Hijos tickets")
    }

    func testEveryShopIsAnOfficialHTTPSPage() {
        // Resellers and affiliate networks: never a shop here (the operators' own partner programs are in PartnerLinks).
        let resellers = ["thetrainline.com", "trainline.eu", "omio.com", "raileurope.com", "awin1.com", "prf.hn", "sjv.io"]
        var urls = TicketShopDirectory.operators.map(\.url) + TransitRegion.all.map(\.url)
        urls.append(TicketShopDirectory.britishRail.url)
        for raw in urls {
            let url = URL(string: raw)
            XCTAssertEqual(url?.scheme, "https", raw)
            let host = url?.host ?? ""
            XCTAssertFalse(resellers.contains { host == $0 || host.hasSuffix("." + $0) }, "reseller: \(raw)")
        }
        for name in TicketShopDirectory.nationalRail.values {
            XCTAssertNotNil(TicketShopDirectory.named(name), name)
        }
        XCTAssertEqual(Set(TicketShopDirectory.operators.map(\.name)).count, TicketShopDirectory.operators.count, "unique names")
    }

    func testCoverage() {
        XCTAssertGreaterThanOrEqual(Set(TicketShopDirectory.nationalRail.keys).count + 1, 29, "national railways incl. Great Britain")
        XCTAssertGreaterThanOrEqual(TransitRegion.all.count, 70)
        XCTAssertGreaterThanOrEqual(TicketShopDirectory.operators.count, 90)
    }
}

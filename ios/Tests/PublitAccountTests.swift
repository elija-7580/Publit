// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// The Publit account in the app: wire format of the ticket service, the live code, the sync mapping.
final class PublitAccountTests: XCTestCase {
    private let t0 = 1_796_112_000.0 // 2026-12-01 08:00 UTC

    private func leg(_ mode: String, _ line: String?, start: Double, end: Double, from: String, to: String) throws -> Leg {
        func iso(_ m: Double) -> String { DateParsing.format(Date(timeIntervalSince1970: t0 + m * 60)) }
        let lineJSON = line.map { ",\"routeShortName\":\"\($0)\",\"agencyName\":\"Wiener Linien\",\"routeColor\":\"E3000F\"" } ?? ""
        let json = """
        {"mode":"\(mode)","from":{"name":"\(from)","stopId":"at:\(from)","lat":48.2,"lon":16.37},"to":{"name":"\(to)","lat":48.21,"lon":16.38},
         "duration":\(Int((end - start) * 60)),"startTime":"\(iso(start))","endTime":"\(iso(end))",
         "scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))",
         "realTime":false\(lineJSON),"legGeometry":{"points":"","precision":6,"length":0}}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    private func itinerary() throws -> Itinerary {
        let legs = [try leg("WALK", nil, start: 0, end: 3, from: "Wohnung", to: "Praterstern"),
                    try leg("SUBWAY", "U1", start: 5, end: 17, from: "Praterstern", to: "Karlsplatz")]
        return Itinerary(id: "it", duration: 17 * 60, startTime: legs[0].startTime, endTime: legs[1].endTime, transfers: 0, legs: legs)
    }

    /// Signing in runs on the website: the app opens only its sign-in, with the hash of its secret and the language.
    func testSignInOpensTheWebsiteWithTheAppsBind() {
        let bind = String(repeating: "ab", count: 32)
        let url = PublitAccount.webSignInURL(bind: bind, language: "de")
        XCTAssertEqual(url.absoluteString, "https://tickets.publit.eu/?app=\(bind)&lang=de#/anmelden")
        XCTAssertEqual(PublitAccount.webSignInURL(bind: bind, register: true, language: "fr").absoluteString,
                       "https://tickets.publit.eu/?app=\(bind)&lang=en#/registrieren")
    }

    func testTicketFromTheServiceDecodesAndNamesItsPhoneKey() throws {
        let payload = LiveTicketCode.base64URL(Data(#"{"id":"T1","dk":"abc_-"}"#.utf8))
        let json = """
        {"tickets":[{"orderId":"OABC","secret":"s3cret","ticket":{"id":"T1","token":"PT1.\(payload).sig","status":"valid","productId":"P1","version":1,
        "name":{"de":"Tageskarte","en":"Day pass"},"operatorId":"op","operator":"Seebus","validFrom":"2026-12-01T08:00:00.000Z","validUntil":"2026-12-01T22:59:59.999Z",
        "amount":990,"currency":"EUR","live":true,"od":null,"format":"publit","code":"PT1.\(payload).sig","codeEncoding":"text","symbology":"qr",
        "description":{"de":"Gilt heute","en":"Valid today"}}}]}
        """
        let list = try AccountClient.makeDecoder().decode(AccountTicketList.self, from: Data(json.utf8))
        let ticket = try XCTUnwrap(list.tickets.first?.ticket)
        XCTAssertEqual(ticket.deviceKey, "abc_-")
        XCTAssertEqual(ticket.amount, 990)
        XCTAssertTrue(ticket.isCurrent(at: Date(timeIntervalSince1970: t0)))
        XCTAssertFalse(ticket.isCurrent(at: Date(timeIntervalSince1970: t0 + 86400)))
    }

    func testLiveCodeHasTheServicesShape() {
        let at = Date(timeIntervalSince1970: 1_796_112_345)
        XCTAssertEqual(LiveTicketCode.signedPart(token: "PT1.a.b", at: at), "PT1.a.b~1796112345")
        XCTAssertEqual(LiveTicketCode.present(token: "PT1.a.b", at: at, signature: Data([0xfb, 0xff])), "PT1.a.b~1796112345.-_8")
        XCTAssertEqual(LiveTicketCode.base64URLDecode("-_8"), Data([0xfb, 0xff]))
    }

    func testCoverageAsksForEveryRideAndKeepsOneOfferPerTicket() throws {
        let request = TicketCoverage.request(for: try itinerary())
        let body = String(decoding: try AccountClient.makeEncoder().encode(request), as: UTF8.self)
        XCTAssertTrue(body.contains(#""offers":true"#))
        XCTAssertTrue(body.contains(#""routeShortName":"U1""#))
        XCTAssertTrue(body.contains(#""startTime":"2026-12-01T08:05:00.000Z""#), body)
        let answer = """
        {"journeys":[{"index":0,"coverage":{"legs":[{"index":0},{"index":1,"offer":{"productId":"P1","name":{"de":"Einzelfahrt","en":"Single"},"operator":"Wiener Linien","price":{"amount":240,"currency":"EUR"}}},
        {"index":2,"offer":{"productId":"P1","name":{"de":"Einzelfahrt","en":"Single"},"operator":"Wiener Linien","price":{"amount":240,"currency":"EUR"}}}],"extra":{"amount":240,"currency":"EUR"}}}]}
        """
        let found = TicketCoverage.offers(try AccountClient.makeDecoder().decode(CoverageAnswer.self, from: Data(answer.utf8)))
        XCTAssertEqual(found.offers.map(\.productId), ["P1"])
        XCTAssertEqual(found.total, TicketPrice(amount: 240, currency: "EUR"))
    }

    func testSyncSendsPlacesAndRoutesWithStableIdsAndDeletesWhatIsGone() throws {
        var home = SavedPlace(id: "addr:1", name: "Zuhause", subtitle: "Praterstraße 1", lat: 48.2167, lon: 16.3923, stopId: nil)
        home.role = .home
        let stop = SavedPlace(id: "at:Karlsplatz", name: "Karlsplatz", subtitle: nil, lat: 48.2006, lon: 16.3699, stopId: "at:Karlsplatz")
        let trip = SavedTrip(id: "8F1C-22AB", itinerary: try itinerary(), fromName: "Wohnung", toName: "Karlsplatz", savedAt: Date(timeIntervalSince1970: t0))
        let t1 = Date(timeIntervalSince1970: t0 + 60)
        let first = AccountSyncMapper.upload(places: [home, stop], connections: [SavedConnection(from: home, to: stop)], trips: [trip],
                                             device: "iPhone", previous: [:], now: t1)
        XCTAssertEqual(first.upload.places.map(\.kind), ["home", "stop"])
        XCTAssertEqual(first.upload.routes.count, 2)
        XCTAssertEqual(first.upload.routes.last?.id, "trip-8F1C-22AB")
        XCTAssertEqual(first.upload.routes.last?.legs?.last?.line, "U1")
        XCTAssertNil(first.upload.routes.last?.legs?.first?.line, "a walk has no line")
        for id in first.upload.places.map(\.id) + first.upload.routes.map(\.id) {
            XCTAssertNotNil(id.range(of: "^[A-Za-z0-9._:-]+$", options: .regularExpression), id)
        }
        XCTAssertTrue(first.upload.removed.isEmpty)

        // Later: nothing changed keeps its time; the removed stop is reported as deleted.
        let t2 = Date(timeIntervalSince1970: t0 + 3600)
        let second = AccountSyncMapper.upload(places: [home], connections: [], trips: [trip], device: "iPhone", previous: first.sent, now: t2)
        XCTAssertTrue(second.upload.places.isEmpty, "an unchanged item is not sent again")
        XCTAssertEqual(AccountSyncMapper.stamp(second.sent[AccountSyncMapper.placeId(home)]), t1)
        XCTAssertEqual(Set(second.upload.removed.map(\.id)), Set([AccountSyncMapper.placeId(stop), first.upload.routes[0].id]))
        // Renamed: newer.
        var renamed = home
        renamed.name = "Daheim"
        let third = AccountSyncMapper.upload(places: [renamed], connections: [], trips: [trip], device: "iPhone", previous: second.sent, now: t2.addingTimeInterval(5))
        XCTAssertEqual(third.upload.places.first?.updatedAt, t2.addingTimeInterval(5))
    }

    func testSyncBringsWhatAnotherPhoneSavedAndFollowsItsChanges() throws {
        var home = SavedPlace(id: "addr:1", name: "Zuhause", subtitle: "Praterstraße 1", lat: 48.2167, lon: 16.3923, stopId: nil)
        home.role = .home
        let stop = SavedPlace(id: "at:Karlsplatz", name: "Karlsplatz", subtitle: nil, lat: 48.2006, lon: 16.3699, stopId: "at:Karlsplatz")
        let trip = SavedTrip(id: "8F1C-22AB", itinerary: try itinerary(), fromName: "Wohnung", toName: "Karlsplatz", savedAt: Date(timeIntervalSince1970: t0))
        let t1 = Date(timeIntervalSince1970: t0 + 60)
        let a = AccountSyncMapper.upload(places: [home, stop], connections: [SavedConnection(from: home, to: stop)], trips: [trip],
                                         device: "iPhone", previous: [:], now: t1)
        var server = SyncState(enabled: true, updatedAt: t1, places: a.upload.places, routes: a.upload.routes, removed: [])

        // Another phone with nothing saved yet gets everything, and has nothing to send back.
        let b = AccountSyncMapper.download(server, places: [], connections: [], trips: [], previous: [:])
        XCTAssertTrue(b.changed)
        XCTAssertEqual(b.places.first { $0.role == .home }?.name, "Zuhause")
        XCTAssertEqual(b.places.first { $0.stopId == "at:Karlsplatz" }?.name, "Karlsplatz")
        XCTAssertEqual(b.connections.count, 1)
        XCTAssertEqual(b.trips.first?.id, "8F1C-22AB")
        XCTAssertEqual(b.trips.first?.itinerary.legs.last?.routeShortName, "U1")
        let back = AccountSyncMapper.upload(places: b.places, connections: b.connections, trips: b.trips, device: "Pixel",
                                            previous: b.sent, now: t1.addingTimeInterval(30))
        XCTAssertTrue(back.upload.places.isEmpty && back.upload.routes.isEmpty && back.upload.removed.isEmpty, "\(back.upload)")

        // The first phone renames Home and deletes the stop: the other phone follows.
        let t2 = t1.addingTimeInterval(600)
        var renamed = home
        renamed.name = "Daheim"
        let a2 = AccountSyncMapper.upload(places: [renamed], connections: [SavedConnection(from: home, to: stop)], trips: [trip],
                                          device: "iPhone", previous: a.sent, now: t2)
        server = SyncState(enabled: true, updatedAt: t2, places: a2.upload.places, routes: a.upload.routes,
                           removed: a2.upload.removed)
        let b2 = AccountSyncMapper.download(server, places: b.places, connections: b.connections, trips: b.trips, previous: back.sent)
        XCTAssertEqual(b2.places.map(\.name), ["Daheim"])
        XCTAssertEqual(b2.places.first?.role, .home)

        // Deleted on this phone since the last sync: not brought back.
        let b3 = AccountSyncMapper.download(server, places: b2.places, connections: b2.connections, trips: [], previous: b2.sent)
        XCTAssertTrue(b3.trips.isEmpty)
    }
}

import XCTest
@testable import Publit

final class OfflineLinksTests: XCTestCase {
    func testSubstitutePlaceholders() {
        XCTAssertEqual(L10n.substitute("Tight change at %@ (%lld min)", ["Nordfriedhof", 1]), "Tight change at Nordfriedhof (1 min)")
        XCTAssertEqual(L10n.substitute("%2$@ ← %1$@", ["A", "B"]), "B ← A")
        XCTAssertEqual(L10n.substitute("100%% sure, %d", [3]), "100% sure, 3")
        XCTAssertEqual(L10n.f("Leave in %lld min", 6), "Leave in 6 min")
    }

    func testCacheFreshStaleAndDisk() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = ResponseCache(directory: dir)
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        cache.store("k", data: Data("{\"a\":1}".utf8), url: "https://x/y?z=1", persist: true, now: t0)
        XCTAssertNotNil(cache.fresh("k", maxAge: 20, now: t0.addingTimeInterval(10)))
        XCTAssertNil(cache.fresh("k", maxAge: 20, now: t0.addingTimeInterval(30)), "too old for reuse")
        XCTAssertNil(cache.fresh("k", maxAge: 0, now: t0), "maxAge 0 never reuses")

        // A new instance (app relaunch) only has the disk copy.
        let relaunched = ResponseCache(directory: dir)
        let e = try XCTUnwrap(relaunched.stale("k"))
        XCTAssertEqual(String(decoding: e.data, as: UTF8.self), "{\"a\":1}")
        XCTAssertEqual(e.url, "https://x/y?z=1")
        XCTAssertEqual(e.date, t0)
        XCTAssertNil(relaunched.stale("other"))
    }

    func testNoStoreKeepsNothingOnDisk() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        ResponseCache(directory: dir).store("k", data: Data("x".utf8), url: "u", persist: false)
        XCTAssertNil(ResponseCache(directory: dir).stale("k"))
    }

    func testDeepLinksForWidgetAndSiri() {
        let stop = DeepLink.stop(id: "de:09162:2", name: "Marienplatz", lat: 48.137, lon: 11.575)
        XCTAssertEqual(DeepLink(url: stop.url), stop)
        XCTAssertEqual(DeepLink(url: URL(string: "publit://go/home")!), .go(.home))
        XCTAssertEqual(DeepLink.go(.work).url.absoluteString, "publit://go/work")
        XCTAssertNil(DeepLink(url: URL(string: "publit://go/school")!))
        XCTAssertNil(DeepLink(url: URL(string: "publit://stop/x")!), "coordinates required")
    }

    /// Links from the Shortcuts app: a destination name (or `lat,lon`), optionally a start; Google Maps names work too.
    func testPlanLinkForShortcuts() {
        guard case .plan(let from, let to)? = DeepLink(url: URL(string: "publit://plan?to=mega%20mall")!) else { return XCTFail() }
        XCTAssertNil(from, "no start: from here")
        XCTAssertEqual(to.text, "mega mall")
        XCTAssertNil(to.at)
        guard case .plan(let f2?, let t2)? = DeepLink(url: URL(string:
            "publit://plan?api=1&origin=44.4268,%2026.1025&destination=SAS%20gym&travelmode=transit")!) else { return XCTFail() }
        XCTAssertEqual(f2.at, LatLon(lat: 44.4268, lon: 26.1025))
        XCTAssertEqual(t2.text, "SAS gym")
        let link = DeepLink.plan(from: .init(text: "Wien Hbf"), to: .init(text: "48.2,16.37", at: LatLon(lat: 48.2, lon: 16.37)))
        XCTAssertEqual(DeepLink(url: link.url), link)
        XCTAssertEqual(DeepLink(url: ShareLinks.web(link)), link, "also as https://publit.eu/open/#plan?…")
        XCTAssertNil(DeepLink(url: URL(string: "publit://plan?from=Wien")!), "a destination is required")
        XCTAssertNil(DeepLink(url: URL(string: "publit://plan?to=")!))
        XCTAssertTrue(AppState.sameSpot(LatLon(lat: 48.2, lon: 16.37), LatLon(lat: 48.2005, lon: 16.3708)))
        XCTAssertFalse(AppState.sameSpot(LatLon(lat: 48.2, lon: 16.37), LatLon(lat: 48.21, lon: 16.37)))
    }

    func testSharedRouteLinkCarriesTheWholeRoute() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/plan.json"))
        let it = try TransitousClient.makeDecoder().decode(PlanResponse.self, from: data).itineraries[0]
        let route = SharedRoute(it, fromName: "Café & Bar = ü/1", toName: "Home?#")
        let web = ShareLinks.web(.route(route))
        XCTAssertTrue(web.absoluteString.hasPrefix("https://publit.eu/open/#route?i="))
        XCTAssertFalse(web.absoluteString.contains("+"), "a + would turn into a space on the web page")
        for url in [DeepLink.route(route).url, web] {
            guard case .route(let back)? = DeepLink(url: url) else { return XCTFail("\(url)") }
            XCTAssertEqual(back.itineraryId, it.id, "the ID survives packing")
            XCTAssertEqual(back.fromName, "Café & Bar = ü/1")
            XCTAssertEqual(back.toName, "Home?#")
            XCTAssertEqual(back.departure, it.legs[0].scheduledStartTime)
            XCTAssertEqual(back.from.lat, it.legs[0].from.lat, accuracy: 0.00001)
            XCTAssertEqual(back.to.lon, it.legs.last!.to.lon, accuracy: 0.00001)
        }
        XCTAssertLessThan(ShareLinks.pack(it.id).count, it.id.count + 2)
        XCTAssertNil(DeepLink(url: URL(string: "publit://route?f=A&t=B")!), "places and time are required")
        XCTAssertNil(DeepLink(url: URL(string: "https://example.org/Publit-/open/#route?fl=1,2&tl=3,4&d=0")!))
        guard case .route(let bare)? = DeepLink(url: URL(string: "publit://route?fl=48.1,11.5&tl=48.2,11.6&d=1800000000")!) else {
            return XCTFail("no ID: still a route to search again")
        }
        XCTAssertNil(bare.itineraryId)
        XCTAssertEqual(ShareLinks.unpack(ShareLinks.pack("not base64 ✓")), "not base64 ✓")
    }

    /// Links from the publit.eu planner: names with spaces, an ID packed as `b` + base64url, or (older) no ID at all.
    func testWebPlannerRouteLinkOpensTheConnection() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/plan.json"))
        let its = try TransitousClient.makeDecoder().decode(PlanResponse.self, from: data).itineraries
        let it = its[0]
        let raw = try XCTUnwrap(Data(base64Encoded: it.id)).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let d = Int64(it.startTime.timeIntervalSince1970)
        let web = URL(string: "https://publit.eu/open/#route?i=b\(raw)&f=Wien%20Hbf&t=M%C3%BCnchen%20Hbf&fl=48.185,16.377&tl=48.140,11.560&d=\(d)")!
        guard case .route(let r)? = DeepLink(url: web) else { return XCTFail("web link not read") }
        XCTAssertEqual(r.itineraryId, it.id)
        XCTAssertEqual(r.fromName, "Wien Hbf")
        XCTAssertEqual(r.toName, "München Hbf")
        // Without an ID the connection is found again among the search results by its departure.
        XCTAssertEqual(r.match(in: its)?.id, it.id)
        var late = r; late.departure = it.startTime.addingTimeInterval(600)
        XCTAssertNotEqual(late.match(in: [it])?.id, it.id, "ten minutes off is another connection")
    }

    func testStopShareLinkOpensTheBoard() {
        let stop = DeepLink.stop(id: "de:09162:2", name: "Marienplatz", lat: 48.137, lon: 11.575)
        XCTAssertEqual(DeepLink(url: ShareLinks.web(stop)), stop)
    }

    /// Only our own short links (publit.eu/r/ + 7 letters or digits) replace the long share link.
    func testOnlyOwnShortLinksAreShared() {
        XCTAssertTrue(ShareLinks.isShort(URL(string: "https://publit.eu/r/Ab3xK9q")!))
        XCTAssertFalse(ShareLinks.isShort(URL(string: "http://publit.eu/r/Ab3xK9q")!))
        XCTAssertFalse(ShareLinks.isShort(URL(string: "https://evil.example/r/Ab3xK9q")!))
        XCTAssertFalse(ShareLinks.isShort(URL(string: "https://publit.eu/r/Ab3xK9q/x")!))
        XCTAssertFalse(ShareLinks.isShort(URL(string: "https://publit.eu/routenplaner/")!))
    }

    func testLatLonApiValueRoundTrip() {
        let p = LatLon(lat: 48.13715, lon: 11.5754)
        XCTAssertEqual(LatLon(apiValue: p.apiValue), p)
        XCTAssertNil(LatLon(apiValue: "nonsense"))
    }
    func testOfflineNearbyMatchesTheRequestedBoard() {
        let saved = "https://example.org/stoptimes?center=48.137,11.575&radius=500&mode=BUS&n=40"
        func matches(_ requested: String) -> Bool {
            TransitousClient.sameOfflineRequest(savedURL: saved, requestedURL: URL(string: requested)!, slot: "nearby|BUS")
        }
        XCTAssertTrue(matches(saved.replacingOccurrences(of: "48.137", with: "48.139")))
        for (old, new) in [("BUS", "TRAM"), ("500", "1000"), ("40", "80"), ("example.org", "other.org"), ("stoptimes", "plan")] {
            XCTAssertFalse(matches(saved.replacingOccurrences(of: old, with: new)), old)
        }
    }

    func testLateBoardCannotReplaceANewerMemoryOrDiskResponse() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = ResponseCache(directory: dir)
        let now = Date()
        cache.store("nearby", data: Data("new".utf8), url: "new", persist: true, now: now)
        cache.store("nearby", data: Data("old".utf8), url: "old", persist: true, now: now.addingTimeInterval(-5))
        XCTAssertEqual(cache.stale("nearby")?.url, "new")
        XCTAssertEqual(ResponseCache(directory: dir).stale("nearby")?.url, "new")
    }

    func testOfflineNearbyNeverReturnsAnotherCity() {
        let a = "https://example.org/nearby?center=48.137,11.575"
        XCTAssertTrue(TransitousClient.sameOfflineRequest(savedURL: a,
            requestedURL: URL(string: "https://example.org/nearby?center=48.138,11.575")!, slot: "nearby"))
        XCTAssertFalse(TransitousClient.sameOfflineRequest(savedURL: a,
            requestedURL: URL(string: "https://example.org/nearby?center=41.1,16.9")!, slot: "nearby"))
        XCTAssertFalse(TransitousClient.sameOfflineRequest(savedURL: a,
            requestedURL: URL(string: "https://example.org/nearby?center=48.138,11.575")!, slot: nil))
    }

    func testCancellationAndTLSFailuresDoNotBecomeOfflineData() {
        XCTAssertTrue(TransitousClient.isOffline(URLError(.notConnectedToInternet)))
        XCTAssertFalse(TransitousClient.isOffline(URLError(.cancelled)))
        XCTAssertFalse(TransitousClient.isOffline(URLError(.secureConnectionFailed)))
    }

}

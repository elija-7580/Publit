// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import XCTest
@testable import Publit

final class OurMapHandoffParserTests: XCTestCase {
    private let base = URL(string: "https://maps.example.test")!

    private var parser: OurMapHandoffParser {
        OurMapHandoffParser(trustedOrigin: base)
    }

    private func escape(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? value
    }

    private func sentinel(_ kind: String, _ query: String = "", origin: String = "https://maps.example.test") -> URL {
        URL(string: origin + "/__gtapp/" + kind + (query.isEmpty ? "" : "?" + query))!
    }

    // MARK: One test per sentinel path

    func testJourneyHandoffCarriesTheLegsJSON() {
        let json = #"[{"mode":"BUS","isTransit":true}]"#
        XCTAssertEqual(parser.parse(sentinel("journey", "legs=" + escape(json))), .journey(legsJSON: json))
    }

    func testPricesHandoffParsesTheRequestAndTimesAsUTC() {
        let itins = #"[[{"mode":"BUS","isTransit":true,"startTime":"2026-12-07T10:05:00+01:00","endTime":"2026-12-07T10:30:00+01:00","fromLat":45.8,"fromLon":15.9,"toLat":45.81,"toLon":15.98,"fromName":"A","toName":"B"}]]"#
        guard case .prices(let request)? = parser.parse(sentinel("prices", "req=abc-1&keys=3&itins=" + escape(itins))) else {
            return XCTFail("not a prices handoff")
        }
        XCTAssertEqual(request.req, "abc-1")
        XCTAssertEqual(request.keys, [3])
        XCTAssertEqual(request.itineraries.count, 1)
        XCTAssertEqual(request.itineraries[0][0].startTime, "2026-12-07T09:05:00Z")
        XCTAssertEqual(request.itineraries[0][0].endTime, "2026-12-07T09:30:00Z")
        XCTAssertEqual(request.itineraries[0][0].fromName, "A")
    }

    func testPricesHandoffRefusesKeysThatAreNotOnePerRoute() {
        let itins = #"[[{"mode":"BUS","isTransit":true,"startTime":"2026-12-07T10:05:00+01:00","endTime":"2026-12-07T10:30:00+01:00","fromLat":45.8,"fromLon":15.9,"toLat":45.81,"toLon":15.98}]]"#
        XCTAssertEqual(parser.parse(sentinel("prices", "req=abc&keys=1,2&itins=" + escape(itins))), .ignored(kind: "prices"))
    }

    func testPricesHandoffRefusesABadRequestId() {
        let itins = #"[[{"mode":"BUS","isTransit":true,"startTime":"2026-12-07T10:05:00+01:00","endTime":"2026-12-07T10:30:00+01:00","fromLat":45.8,"fromLon":15.9,"toLat":45.81,"toLon":15.98}]]"#
        XCTAssertEqual(parser.parse(sentinel("prices", "req=BAD%20ID&keys=0&itins=" + escape(itins))), .ignored(kind: "prices"))
    }

    func testPricesHandoffRefusesAKeyOutOfRange() {
        let itins = #"[[{"mode":"BUS","isTransit":true,"startTime":"2026-12-07T10:05:00+01:00","endTime":"2026-12-07T10:30:00+01:00","fromLat":45.8,"fromLon":15.9,"toLat":45.81,"toLon":15.98}]]"#
        XCTAssertEqual(parser.parse(sentinel("prices", "req=abc&keys=20&itins=" + escape(itins))), .ignored(kind: "prices"))
    }

    func testStopHandoffReadsTheStarAndItsDock() {
        let url = sentinel("stop", "kind=dock&id=5&onestop=dock%3Aabc&name=Main%20St")
        XCTAssertEqual(parser.parse(url), .stop(OurMapStopStar(kind: "dock", id: "5", onestop: "dock:abc", name: "Main St")))
    }

    func testFiltersHandoffKeepsTheSnapshot() {
        let state = #"{"modes":["bus"]}"#
        XCTAssertEqual(parser.parse(sentinel("filters", "state=" + escape(state))), .filters(state: state))
    }

    func testRemovedHandoffsAreIgnoredButCancelled() {
        XCTAssertEqual(parser.parse(sentinel("compare", "ids=1,2")), .ignored(kind: "compare"))
        XCTAssertEqual(parser.parse(sentinel("offlineboard", "id=7")), .ignored(kind: "offlineboard"))
    }

    func testReportHandoffReadsTheStation() {
        XCTAssertEqual(
            parser.parse(sentinel("report", "id=7&onestop=s-7&name=Main%20St")),
            .report(OurMapStationReport(id: "7", onestop: "s-7", name: "Main St")))
    }

    func testSessionHandoff() {
        XCTAssertEqual(parser.parse(sentinel("session", "reason=expired")), .session)
    }

    func testLocationHandoff() {
        XCTAssertEqual(parser.parse(sentinel("location", "reason=denied")), .location)
    }

    func testLegacySchemeIsCancelled() {
        let url = URL(string: "gtapp://session?reason=expired")!
        XCTAssertNil(parser.parse(url))
        XCTAssertEqual(parser.verdict(for: url), .cancel)
    }

    func testUnknownSentinelFromTheMapIsIgnoredButCancelled() {
        XCTAssertEqual(parser.parse(sentinel("nope")), .ignored(kind: "nope"))
        XCTAssertEqual(parser.verdict(for: sentinel("nope")), .handOff(.ignored(kind: "nope")))
    }

    func testOversizedJourneyPayloadIsIgnored() {
        let huge = "legs=" + String(repeating: "a", count: OurMapHandoffParser.maxPayloadChars + 1)
        XCTAssertEqual(parser.parse(sentinel("journey", huge)), .ignored(kind: "journey"))
    }

    // MARK: Origin and path rules

    func testSentinelFromAnotherOriginIsNeverAHandoff() {
        let url = sentinel("session", origin: "https://evil.example.test")
        XCTAssertNil(parser.parse(url))
        XCTAssertEqual(parser.verdict(for: url), .cancel)
    }

    func testTrailingSlashAndQueryDoNotHideTheSentinel() {
        XCTAssertEqual(parser.parse(URL(string: "https://maps.example.test/__gtapp/session/")!), .session)
    }

    func testTheMapItselfIsAllowedAndAnotherHttpsSiteOpensOutside() {
        XCTAssertNil(parser.parse(URL(string: "https://maps.example.test/map/public.html?host=app")!))
        XCTAssertEqual(parser.verdict(for: URL(string: "https://maps.example.test/map/public.html?host=app")!), .allow)
        XCTAssertEqual(parser.verdict(for: URL(string: "about:blank")!), .allow)
        let other = URL(string: "https://alerts.example.org/notice")!
        XCTAssertEqual(parser.verdict(for: other), .openInBrowser(other))
    }

    // MARK: Session refresh limit

    func testRefreshGuardAllowsTwoRefreshesAMinute() {
        var guardRule = OurMapRefreshGuard()
        let start = Date(timeIntervalSince1970: 1_000)
        XCTAssertTrue(guardRule.tryBegin(now: start))
        XCTAssertTrue(guardRule.tryBegin(now: start.addingTimeInterval(10)))
        XCTAssertFalse(guardRule.tryBegin(now: start.addingTimeInterval(20)))
        // The first refresh is a minute old: one slot is free again.
        XCTAssertTrue(guardRule.tryBegin(now: start.addingTimeInterval(61)))
        guardRule.reset()
        XCTAssertTrue(guardRule.tryBegin(now: start.addingTimeInterval(62)))
    }

    // MARK: URLs

    func testPagePathCarriesTheAppMarkersAndThePlan() {
        let plan = OurMapPlan(
            fromLat: 45.8, fromLon: 15.9, fromLabel: "Zagreb A",
            toLat: 45.5, toLon: 15.0, toLabel: "B",
            departAtLocal: "2026-12-07T10:05", pickTripIDs: ["t1", "t2"])
        let path = OurMapURL.pagePath(lang: "hr", flaggedStopIDs: ["dock:a", "x"], filters: nil, plan: plan)
        XCTAssertTrue(path.hasPrefix("/map/public.html?lang=hr&host=app&askloc=1&prices=1"))
        XCTAssertTrue(path.contains("flagged=dock%3Aa%2Cx"))
        XCTAssertTrue(path.contains("planfrom=45.800000,15.900000"))
        XCTAssertTrue(path.contains("planfromlabel=Zagreb%20A"))
        XCTAssertTrue(path.contains("planat=2026-12-07T10:05"))
        XCTAssertTrue(path.contains("planpick=t1,t2"))
    }

    func testAnInvalidPlanIsLeftOutOfThePage() {
        let plan = OurMapPlan(fromLat: 200, fromLon: 15.9, fromLabel: "A", toLat: 45.5, toLon: 15.0, toLabel: "B")
        XCTAssertFalse(OurMapURL.pagePath(lang: "en", flaggedStopIDs: [], filters: nil, plan: plan).contains("planfrom"))
    }

    func testWebSessionURLCarriesTicketNextAndTheTripFragmentAfterIt() {
        let url = OurMapURL.webSession(
            base: base, ticket: "t/1", pagePath: "/map/public.html?host=app", fragment: "#gttrip=abc")
        XCTAssertEqual(
            url?.absoluteString,
            "https://maps.example.test/app/session/web?ticket=t%2F1&next=%2Fmap%2Fpublic.html%3Fhost%3Dapp#gttrip=abc")
    }

    func testWebSessionURLRefusesAnEmptyTicketAndPlainHTTP() {
        XCTAssertNil(OurMapURL.webSession(base: base, ticket: "", pagePath: "/map/public.html", fragment: nil))
        XCTAssertNil(OurMapURL.webSession(base: URL(string: "http://maps.example.test")!, ticket: "t", pagePath: "/map/public.html", fragment: nil))
    }

    // MARK: Prices

    func testAFailedLiveCheckIsUncheckedNotUnknown() throws {
        let json = #"{"totals":[{"currency":"EUR","amount":2.5}],"tickets":[{"priceState":"LookupFailed"}],"unknownPriceCount":2}"#
        let response = try JSONDecoder().decode(OurMapPrices.Response.self, from: Data(json.utf8))
        let item = OurMapPrices.item(key: 4, response: response)
        XCTAssertEqual(item, OurMapPrices.Item(key: 4, totals: [OurMapPrices.Total(currency: "EUR", amount: 2.5)], unknown: 1, unchecked: 1, failed: false))
    }

    func testTheAnswerScriptCarriesOnlyTheAnswer() throws {
        let answer = OurMapPrices.Answer(
            req: "r1",
            results: [OurMapPrices.Item(key: 0, totals: [OurMapPrices.Total(currency: "EUR", amount: 2.5)], unknown: 1, unchecked: 0, failed: false)])
        let script = try XCTUnwrap(OurMapPrices.script(for: answer))
        XCTAssertTrue(script.hasPrefix("window.gtSetPrices&&window.gtSetPrices({"))
        XCTAssertTrue(script.hasSuffix("})"))
        XCTAssertTrue(script.contains(#""req":"r1""#))
        XCTAssertTrue(script.contains(#""currency":"EUR""#))
    }
}

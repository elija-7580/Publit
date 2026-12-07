// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import Publit

/// Wallet passes that update themselves (#325, #334): the address from pass.json, the request, the throttle
/// and what a newer pass changes.
final class WalletPassUpdatesTests: XCTestCase {
    private let token = String(repeating: "t", count: 20) // test value, not a secret

    private func passJSON(serial: String = "DT-1", url: String = "https://passes.example.org/api/",
                          until: String = "2026-12-31T23:59:59+01:00", code: String = "DEZ") -> String {
        """
        {"formatVersion":1,"passTypeIdentifier":"pass.org.example.dticket","serialNumber":"\(serial)","teamIdentifier":"X",
         "webServiceURL":"\(url)","authenticationToken":"\(token)",
         "organizationName":"Example Verkehr","description":"Deutschlandticket",
         "relevantDate":"2026-12-01T00:00:00+01:00","expirationDate":"\(until)",
         "barcodes":[{"format":"PKBarcodeFormatAztec","message":"\(code)","messageEncoding":"utf-8"}],
         "generic":{"primaryFields":[{"key":"passenger","label":"Name","value":"Alex Example"}]}}
        """
    }

    private func webService(_ url: String = "https://passes.example.org/api", serial: String = "DT-1",
                            lastModified: String? = nil, lastChecked: Date? = nil) -> TicketPass.WebService {
        TicketPass.WebService(url: url, passTypeIdentifier: "pass.org.example.dticket", serialNumber: serial,
                              authenticationToken: token, lastModified: lastModified, lastChecked: lastChecked)
    }

    func testImportKeepsTheUpdateAddress() throws {
        let r = try WalletPassImport.read(passJSON: Data(passJSON().utf8))
        let ws = try XCTUnwrap(r.pass.webService)
        XCTAssertEqual(ws.url, "https://passes.example.org/api/")
        XCTAssertEqual(ws.passTypeIdentifier, "pass.org.example.dticket")
        XCTAssertEqual(ws.serialNumber, "DT-1")
        XCTAssertEqual(ws.authenticationToken, token)
        XCTAssertNil(ws.lastChecked)
        // Plain http, or no token: no updates.
        XCTAssertNil(try WalletPassImport.read(passJSON: Data(passJSON(url: "http://passes.example.org").utf8)).pass.webService)
        XCTAssertNil(WalletPassUpdates.webService(url: "https://x.example", passTypeIdentifier: "p", serialNumber: "s", authenticationToken: nil))
        XCTAssertNil(WalletPassUpdates.webService(url: "https://x.example", passTypeIdentifier: "p", serialNumber: "s", authenticationToken: "short"))
        XCTAssertNil(WalletPassUpdates.webService(url: "https://", passTypeIdentifier: "p", serialNumber: "s", authenticationToken: token))
    }

    func testOlderSavedPassesWithoutTheFieldStillDecode() throws {
        let old = TicketPass(title: "Old")
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as! [String: Any]
        json.removeValue(forKey: "webService")
        let decoded = try JSONDecoder().decode(TicketPass.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(decoded.webService)
        var withService = old
        withService.webService = webService(lastModified: "Mon, 01 Dec 2026 08:00:00 GMT")
        XCTAssertEqual(try JSONDecoder().decode(TicketPass.self, from: JSONEncoder().encode(withService)).webService,
                       withService.webService)
    }

    func testRequestFollowsThePassKitWebService() throws {
        let first = try XCTUnwrap(WalletPassUpdates.request(webService("https://passes.example.org/api/")))
        XCTAssertEqual(first.url?.absoluteString, "https://passes.example.org/api/v1/passes/pass.org.example.dticket/DT-1")
        XCTAssertEqual(first.httpMethod, "GET")
        XCTAssertEqual(first.value(forHTTPHeaderField: "Authorization"), "ApplePass \(token)")
        XCTAssertNil(first.value(forHTTPHeaderField: "If-Modified-Since"))
        XCTAssertFalse(first.httpShouldHandleCookies)

        let again = try XCTUnwrap(WalletPassUpdates.request(webService(lastModified: "Mon, 01 Dec 2026 08:00:00 GMT")))
        XCTAssertEqual(again.url?.absoluteString, "https://passes.example.org/api/v1/passes/pass.org.example.dticket/DT-1")
        XCTAssertEqual(again.value(forHTTPHeaderField: "If-Modified-Since"), "Mon, 01 Dec 2026 08:00:00 GMT")

        // A "/" or space in the serial number stays inside its path segment.
        let odd = try XCTUnwrap(WalletPassUpdates.request(webService(serial: "A/B C")))
        XCTAssertEqual(odd.url?.absoluteString, "https://passes.example.org/api/v1/passes/pass.org.example.dticket/A%2FB%20C")

        XCTAssertNil(WalletPassUpdates.request(webService("http://passes.example.org/api")))
        XCTAssertNil(WalletPassUpdates.request(webService("ftp://passes.example.org")))
    }

    func testThrottle() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var pass = TicketPass(title: "D-Ticket", validUntil: now.addingTimeInterval(86_400))
        XCTAssertFalse(WalletPassUpdates.isDue(pass, now: now), "no update address")

        pass.webService = webService()
        XCTAssertTrue(WalletPassUpdates.isDue(pass, now: now), "never checked")

        pass.webService?.lastChecked = now.addingTimeInterval(-5 * 3600)
        XCTAssertFalse(WalletPassUpdates.isDue(pass, now: now))
        XCTAssertTrue(WalletPassUpdates.isDue(pass, now: now, manual: true), "pull to refresh")
        pass.webService?.lastChecked = now.addingTimeInterval(-6 * 3600)
        XCTAssertTrue(WalletPassUpdates.isDue(pass, now: now))

        pass.webService?.lastChecked = now.addingTimeInterval(-30)
        XCTAssertFalse(WalletPassUpdates.isDue(pass, now: now, manual: true), "at most once a minute by hand")
        pass.webService?.lastChecked = now.addingTimeInterval(3600)
        XCTAssertTrue(WalletPassUpdates.isDue(pass, now: now), "clock set back")

        pass.webService?.lastChecked = nil
        pass.archivedAt = now
        XCTAssertFalse(WalletPassUpdates.isDue(pass, now: now), "archived by hand")
        pass.archivedAt = nil
        pass.validUntil = now.addingTimeInterval(-10 * 86_400)
        XCTAssertTrue(WalletPassUpdates.isDue(pass, now: now), "just expired: the renewal may be waiting")
        pass.validUntil = now.addingTimeInterval(-60 * 86_400)
        XCTAssertFalse(WalletPassUpdates.isDue(pass, now: now), "ended long ago")
    }

    func testAnswers() {
        let https = URL(string: "https://passes.example.org/x")
        XCTAssertEqual(WalletPassUpdates.answer(status: 304, body: Data(), lastModified: nil, finalURL: https), .unchanged)
        XCTAssertEqual(WalletPassUpdates.answer(status: 200, body: Data([1]), lastModified: "L", finalURL: https),
                       .newPass(Data([1]), lastModified: "L"))
        XCTAssertEqual(WalletPassUpdates.answer(status: 200, body: Data(), lastModified: nil, finalURL: https), .failed)
        XCTAssertEqual(WalletPassUpdates.answer(status: 401, body: Data([1]), lastModified: nil, finalURL: https), .failed)
        XCTAssertEqual(WalletPassUpdates.answer(status: 200, body: Data([1]), lastModified: nil,
                                                finalURL: URL(string: "http://passes.example.org/x")), .failed)
    }

    func testNewerPassReplacesCodeAndValidityButKeepsTheUsersChoices() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var old = try WalletPassImport.read(passJSON: Data(passJSON().utf8)).pass
        old.title = "My D-Ticket"
        old.notes = "Mine"
        old.style = PassStyle(background: "123456")
        old.tripId = "trip"
        old.webService?.lastChecked = now.addingTimeInterval(-7 * 3600)

        let zip = ZipWriter.archive([ZipWriter.Entry(name: "pass.json",
                                                     data: Data(passJSON(until: "2027-01-31T23:59:59+01:00", code: "JAN").utf8))])
        let newer = try WalletPassImport.read(pkpass: zip).pass
        let merged = WalletPassUpdates.merged(old, with: newer, lastModified: "Thu, 01 Jan 2027 00:00:00 GMT", now: now)

        XCTAssertEqual(merged.id, old.id)
        XCTAssertEqual(merged.barcode?.message, "JAN")
        XCTAssertEqual(merged.validUntil, newer.validUntil)
        XCTAssertEqual(merged.title, "My D-Ticket")
        XCTAssertEqual(merged.notes, "Mine")
        XCTAssertEqual(merged.style, old.style)
        XCTAssertEqual(merged.tripId, "trip")
        XCTAssertEqual(merged.webService?.lastModified, "Thu, 01 Jan 2027 00:00:00 GMT")
        XCTAssertEqual(merged.webService?.lastChecked, now)
        XCTAssertEqual(merged.webService?.lastUpdated, now)
        XCTAssertEqual(merged.updatedAt, now)
    }

    @MainActor
    func testStoreAppliesUpdateAndRecordsChecksWithoutEditing() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PassStore(directory: dir)
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        var pass = try WalletPassImport.read(passJSON: Data(passJSON().utf8)).pass
        pass = TicketPass(id: pass.id, title: pass.title, barcode: pass.barcode, createdAt: created)
        store.insert(pass)

        var ws = webService()
        ws.lastChecked = Date(timeIntervalSince1970: 1_800_000_000)
        store.setWebService(ws, for: pass.id)
        XCTAssertEqual(store.pass(pass.id)?.webService, ws)
        XCTAssertEqual(store.pass(pass.id)?.updatedAt, created, "a check is not an edit")

        let newer = try WalletPassImport.read(passJSON: Data(passJSON(code: "JAN").utf8)).pass
        store.applyWalletUpdate(newer, lastModified: "L", to: pass.id, now: Date(timeIntervalSince1970: 1_800_000_100))
        XCTAssertEqual(store.pass(pass.id)?.barcode?.message, "JAN")
        XCTAssertEqual(store.pass(pass.id)?.webService?.lastModified, "L")
    }

    func testWatchDoesNotGetTheToken() {
        var pass = TicketPass(title: "D-Ticket")
        pass.webService = webService()
        XCTAssertNil(pass.forWatch().webService)
    }
}

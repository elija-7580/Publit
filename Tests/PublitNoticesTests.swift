// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Notices from Publit to everyone (publit.eu/hinweise/hinweise.json).
final class PublitNoticesTests: XCTestCase {
    private let json = """
    {"notices":[
      {"id":"old","from":"2026-11-01","until":"2026-11-30","title":{"en":"Old"},"text":{"en":"Gone"}},
      {"id":"all","from":"2026-12-01","until":"2026-12-31","title":{"en":"Hello","de":"Hallo"},"text":{"en":"For all"}},
      {"id":"fahrplanwechsel-2026-12","from":"2026-12-13","until":"2026-12-27","countries":["AT"],"symbol":"calendar",
       "title":{"de":"Neuer Fahrplan","en":"New timetable"},"text":{"de":"Seit 13. Dezember","en":"Since 13 December"},
       "url":"https://publit.eu/fahrplanwechsel/","link":{"de":"Was sich ändert","en":"What changes"}}
    ]}
    """

    private func date(_ s: String) -> Date {
        let f = ISO8601DateFormatter()
        return f.date(from: s)!
    }

    func testPicksNewestFittingNoticeForRegion() throws {
        let feed = try XCTUnwrap(PublitNotices.decode(Data(json.utf8)))
        let now = date("2026-12-14T08:00:00Z")
        XCTAssertEqual(PublitNotices.current(feed, now: now, region: "AT", dismissed: [])?.id, "fahrplanwechsel-2026-12")
        // Other countries (and an unknown region) only get the notice meant for everyone.
        XCTAssertEqual(PublitNotices.current(feed, now: now, region: "DE", dismissed: [])?.id, "all")
        XCTAssertEqual(PublitNotices.current(feed, now: now, region: nil, dismissed: [])?.id, "all")
        XCTAssertEqual(PublitNotices.current(feed, now: now, region: "at", dismissed: [])?.id, "fahrplanwechsel-2026-12")
    }

    func testDismissedAndExpiredAreHidden() throws {
        let feed = try XCTUnwrap(PublitNotices.decode(Data(json.utf8)))
        let now = date("2026-12-14T08:00:00Z")
        XCTAssertEqual(PublitNotices.current(feed, now: now, region: "AT", dismissed: ["fahrplanwechsel-2026-12"])?.id, "all")
        XCTAssertNil(PublitNotices.current(feed, now: now, region: "AT", dismissed: ["fahrplanwechsel-2026-12", "all"]))
        // Days count in Vienna: 23:30 UTC on 31 Dec is already 1 Jan there.
        XCTAssertNil(PublitNotices.current(feed, now: date("2026-12-31T23:30:00Z"), region: "DE", dismissed: []))
        XCTAssertEqual(PublitNotices.current(feed, now: date("2026-12-31T22:30:00Z"), region: "DE", dismissed: [])?.id, "all")
        XCTAssertNil(PublitNotices.current(feed, now: date("2026-12-12T12:00:00Z"), region: "AT", dismissed: ["all"]))
    }

    func testLanguageAndLink() throws {
        let feed = try XCTUnwrap(PublitNotices.decode(Data(json.utf8)))
        let notice = feed.notices[2]
        XCTAssertEqual(notice.title(languages: ["de-AT"]), "Neuer Fahrplan")
        XCTAssertEqual(notice.title(languages: ["fr"]), "New timetable")
        XCTAssertEqual(notice.linkTitle(languages: ["de"]), "Was sich ändert")
        XCTAssertEqual(notice.linkURL?.absoluteString, "https://publit.eu/fahrplanwechsel/")
        // Links only to publit.eu over https.
        let foreign = PublitNotice(id: "x", from: "2026-01-01", until: "2026-12-31", title: ["en": "a"], text: ["en": "b"],
                                   url: "https://example.com/")
        XCTAssertNil(foreign.linkURL)
        let plain = PublitNotice(id: "x", from: "2026-01-01", until: "2026-12-31", title: ["en": "a"], text: ["en": "b"],
                                 url: "http://publit.eu/")
        XCTAssertNil(plain.linkURL)
    }

    func testBrokenFileIsIgnored() {
        XCTAssertNil(PublitNotices.decode(Data("<html>".utf8)))
        XCTAssertNil(PublitNotices.decode(Data("{}".utf8)))
    }

    /// Closed notices stay closed after a restart; UI tests switch notices off.
    func testStoreKeepsDismissals() async {
        await MainActor.run { checkStore() }
    }

    @MainActor
    private func checkStore() {
        let defaults = UserDefaults(suiteName: "PublitNoticesTests")!
        defaults.removePersistentDomain(forName: "PublitNoticesTests")
        let store = PublitNoticeStore(defaults: defaults, cacheDirectory: nil)
        store.install(Data(json.utf8))
        let now = date("2026-12-14T08:00:00Z")
        XCTAssertEqual(store.current(now: now, region: "AT")?.id, "fahrplanwechsel-2026-12")
        store.dismiss("fahrplanwechsel-2026-12")
        XCTAssertEqual(PublitNoticeStore(defaults: defaults, cacheDirectory: nil).dismissed, ["fahrplanwechsel-2026-12"])
        defaults.set(true, forKey: "publitNoticesOff")
        XCTAssertNil(store.current(now: now, region: "AT"))
    }
}

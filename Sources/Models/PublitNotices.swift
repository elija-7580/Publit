// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation
import Observation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A short notice from Publit to everyone using the app (for example the yearly timetable change).
/// publit.eu publishes them in `hinweise/hinweise.json`; the app shows the newest one that fits once,
/// as a card on Nearby, until it is closed or expires. No push, no account: the app only fetches that
/// one public file, the server learns nothing about the user.
struct PublitNotice: Codable, Equatable, Sendable {
    let id: String
    /// First and last day it is shown (yyyy-MM-dd, Europe/Vienna, both inclusive).
    let from: String
    let until: String
    /// ISO country codes of the phone's region it is meant for; empty or missing means everyone.
    var countries: [String]? = nil
    /// SF Symbol (iOS) / icon name (Android) for the round plate.
    var symbol: String? = nil
    /// Texts by language code ("de", "en", ...); English is the fallback.
    let title: [String: String]
    let text: [String: String]
    var url: String? = nil
    var link: [String: String]? = nil

    func title(languages: [String]) -> String { ReleaseNotes.pick(title, languages: languages) }
    func text(languages: [String]) -> String { ReleaseNotes.pick(text, languages: languages) }
    func linkTitle(languages: [String]) -> String? { link.map { ReleaseNotes.pick($0, languages: languages) } }

    /// Only https links to publit.eu or its subdomains open from a notice.
    var linkURL: URL? {
        guard let url, let parsed = URL(string: url), parsed.scheme == "https",
              let host = parsed.host?.lowercased(), host == "publit.eu" || host.hasSuffix(".publit.eu") else { return nil }
        return parsed
    }
}

struct PublitNoticeFeed: Codable, Equatable, Sendable {
    var notices: [PublitNotice]
}

enum PublitNotices {
    static let remoteURL = URL(string: "https://publit.eu/hinweise/hinweise.json")!

    /// The day in Vienna, as the file writes it.
    static func day(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Vienna") ?? .current
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The notice to show now: within its days, meant for this region, not closed yet, with a title and a
    /// text. The last one in the file wins when several fit (newest at the end).
    static func current(_ feed: PublitNoticeFeed?, now: Date, region: String?, dismissed: Set<String>) -> PublitNotice? {
        guard let feed else { return nil }
        let today = day(now)
        let region = region?.uppercased()
        return feed.notices.last { notice in
            guard !dismissed.contains(notice.id), notice.from <= today, today <= notice.until,
                  !notice.title.isEmpty, !notice.text.isEmpty else { return false }
            guard let countries = notice.countries, !countries.isEmpty else { return true }
            guard let region else { return false }
            return countries.contains { $0.uppercased() == region }
        }
    }

    /// A downloaded file is taken only if it decodes and has at most 20 notices (a broken or huge file is ignored).
    static func decode(_ data: Data) -> PublitNoticeFeed? {
        guard data.count < 200_000, let feed = try? JSONDecoder().decode(PublitNoticeFeed.self, from: data),
              feed.notices.count <= 20 else { return nil }
        return feed
    }
}

/// Holds the notices file: the last download (kept in Caches, so the card is there at launch) and the ids
/// the user closed. Loads the file when the app becomes active, at most every three hours; failures are silent.
@MainActor
@Observable
final class PublitNoticeStore {
    static let shared = PublitNoticeStore()

    private(set) var feed: PublitNoticeFeed?
    private(set) var dismissed: Set<String>
    private let defaults: UserDefaults
    private let file: URL?
    private static let dismissedKey = "publitNoticesDismissed"
    private static let checkedKey = "publitNoticesChecked"
    private static let offKey = "publitNoticesOff"
    private var lastTry: Date?

    init(defaults: UserDefaults = .standard,
         cacheDirectory: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first) {
        self.defaults = defaults
        file = cacheDirectory?.appendingPathComponent("publit-notices.json")
        dismissed = Set(defaults.stringArray(forKey: Self.dismissedKey) ?? [])
        if let file, let data = try? Data(contentsOf: file) { feed = PublitNotices.decode(data) }
    }

    /// The notice for the card right now, or nil.
    func current(now: Date = Date(), region: String? = Locale.current.region?.identifier) -> PublitNotice? {
        // UI tests and screenshots run without notices (launch argument -publitNoticesOff YES).
        if defaults.bool(forKey: Self.offKey) { return nil }
        return PublitNotices.current(feed, now: now, region: region, dismissed: dismissed)
    }

    /// Closed once, never shown again (ids are kept, the list stays tiny).
    func dismiss(_ id: String) {
        dismissed.insert(id)
        defaults.set(Array(dismissed.sorted().suffix(100)), forKey: Self.dismissedKey)
    }

    func install(_ data: Data) {
        guard let new = PublitNotices.decode(data) else { return }
        feed = new
        if let file { try? data.write(to: file, options: .atomic) }
    }

    func refreshIfNeeded(session: URLSession = .shared, now: Date = Date()) async {
        if let last = defaults.object(forKey: Self.checkedKey) as? Date, now.timeIntervalSince(last) < 3 * 3600 { return }
        // A failed try (often offline at launch) only waits five minutes, so a short notice is not missed.
        if let lastTry, now.timeIntervalSince(lastTry) < 300 { return }
        lastTry = now
        var request = URLRequest(url: PublitNotices.remoteURL, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 20)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, PublitNotices.decode(data) != nil else { return }
        install(data)
        defaults.set(now, forKey: Self.checkedKey)
    }
}

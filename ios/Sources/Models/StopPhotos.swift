// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A freely licensed photo of a stop, platform or station entrance, from Wikimedia Commons (#240).
/// Shown with its author, licence and a link to the file page, as the licences require.
struct StopPhoto: Identifiable, Equatable, Sendable {
    /// The Commons file title, "File:…".
    let id: String
    let thumbnailURL: URL
    /// The file page on Commons: full size, all authors and the licence text.
    let pageURL: URL
    /// The author as plain text, or nil when Commons has none (public domain, CC0).
    let author: String?
    let licence: StopPhotos.Licence
    /// The licence's own page (creativecommons.org …), when Commons gives one.
    let licenceURL: URL?
    /// Metres from the stop.
    let distance: Double
    /// The title or description names the stop (not only the kind of place).
    let namesStop: Bool

    /// "© Author · CC BY-SA 4.0", or just the licence without an author.
    var attribution: String {
        guard let author else { return licence.shortName }
        return "\(author) · \(licence.shortName)"
    }
}

/// Finds photos near a stop on Wikimedia Commons: one `geosearch` request for files with a
/// position near the stop, with their licence and author in the same answer. Only free licences
/// (CC0, public domain, CC BY, CC BY-SA); NC/ND, GFDL-only and unknown licences are left out.
/// Only photos that name the stop or show something of public transport, so a café next door does
/// not show up. Settings → Stations → "Station photos" (on) turns the lookups off; Low Data Mode
/// stops them too.
enum StopPhotos {
    static let enabledKey = "stationPhotos"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    static let endpoint = URL(string: "https://commons.wikimedia.org/w/api.php")!
    /// Thumbnail width asked for (Commons rounds it to its standard sizes).
    static let thumbnailWidth = 480
    /// Files asked for per stop; most are filtered out.
    static let searchLimit = 30
    /// Photos shown per stop.
    static let maxShown = 6
    /// A station's platforms and entrances lie within this; a single street stop is much smaller.
    static let stationRadius = 150
    static let streetStopRadius = 60

    // MARK: Licence

    enum Licence: Equatable, Sendable {
        case publicDomain
        case cc0
        case ccBy(version: String?)
        case ccBySA(version: String?)

        var shortName: String {
            switch self {
            case .publicDomain: return L10n.t("Public domain")
            case .cc0: return "CC0"
            case .ccBy(let v): return ["CC BY", v].compactMap { $0 }.joined(separator: " ")
            case .ccBySA(let v): return ["CC BY-SA", v].compactMap { $0 }.joined(separator: " ")
            }
        }

        /// Authors must be named for CC BY and CC BY-SA.
        var needsAuthor: Bool {
            switch self {
            case .publicDomain, .cc0: return false
            case .ccBy, .ccBySA: return true
            }
        }
    }

    /// The licence from Commons' machine-readable code ("cc-by-sa-4.0", "cc0", "pd") and short name
    /// ("CC BY-SA 4.0", "Public domain"). Anything that is not clearly one of the four is nil.
    static func licence(code: String?, shortName: String?) -> Licence? {
        let c = (code ?? "").lowercased().trimmingCharacters(in: .whitespaces)
        let s = (shortName ?? "").lowercased().trimmingCharacters(in: .whitespaces)
        let parts = (c.isEmpty ? s.replacingOccurrences(of: " ", with: "-") : c).split(separator: "-").map(String.init)
        // Non-commercial or no-derivatives are not free licences.
        if parts.contains("nc") || parts.contains("nd") { return nil }
        if c == "cc0" || c.hasPrefix("cc-zero") || s == "cc0" || s.hasPrefix("cc0 ") { return .cc0 }
        if c == "pd" || c.hasPrefix("pd-") || s == "public domain" { return .publicDomain }
        guard parts.count >= 2, parts[0] == "cc", parts[1] == "by" else { return nil }
        let version = parts.dropFirst(2).first { $0.first?.isNumber == true }
        // "cc-by-sa-3.0-de": the port is part of the name on the licence's page, not needed here.
        if parts.count >= 3, parts[2] == "sa" { return .ccBySA(version: version) }
        // Only "cc-by" with a version or nothing after it; other words are another licence.
        guard parts.count == 2 || version != nil else { return nil }
        return .ccBy(version: version)
    }

    // MARK: Request

    static func requestURL(at point: LatLon, radius: Int) -> URL {
        var c = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        c.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "formatversion", value: "2"),
            URLQueryItem(name: "generator", value: "geosearch"),
            URLQueryItem(name: "ggsnamespace", value: "6"),
            URLQueryItem(name: "ggslimit", value: String(searchLimit)),
            URLQueryItem(name: "ggscoord", value: "\(LatLon.format(point.lat, 5))|\(LatLon.format(point.lon, 5))"),
            URLQueryItem(name: "ggsradius", value: String(max(10, min(10_000, radius)))),
            URLQueryItem(name: "prop", value: "imageinfo|coordinates"),
            URLQueryItem(name: "iiprop", value: "url|extmetadata|mime"),
            URLQueryItem(name: "iiurlwidth", value: String(thumbnailWidth)),
            URLQueryItem(name: "iiextmetadatafilter", value: "LicenseShortName|License|Artist|LicenseUrl|ObjectName|ImageDescription"),
        ]
        return c.url!
    }

    // MARK: Parsing

    private struct Response: Decodable {
        struct Query: Decodable { let pages: [Page]? }
        struct Page: Decodable {
            let title: String
            let imageinfo: [Info]?
            let coordinates: [Coordinate]?
        }
        struct Coordinate: Decodable { let lat: Double; let lon: Double }
        struct Info: Decodable {
            let thumburl: String?
            let descriptionurl: String?
            let mime: String?
            let extmetadata: [String: Meta]?
        }
        struct Meta: Decodable {
            let value: String?
            init(from decoder: Decoder) throws {
                // Values are strings, sometimes numbers or booleans.
                let c = try decoder.container(keyedBy: CodingKeys.self)
                if let s = try? c.decode(String.self, forKey: .value) { value = s }
                else if let d = try? c.decode(Double.self, forKey: .value) { value = String(d) }
                else { value = nil }
            }
            enum CodingKeys: String, CodingKey { case value }
        }
        let query: Query?
    }

    static let photoTypes: Set<String> = ["image/jpeg", "image/png", "image/webp", "image/tiff"]

    /// The photos worth showing for a stop: free licence, a photo (not a drawing), naming the stop or
    /// showing public transport. Those naming the stop first, then the nearest.
    static func parse(_ data: Data, stop: LatLon, stopName: String, limit: Int = maxShown) throws -> [StopPhoto] {
        let pages = try JSONDecoder().decode(Response.self, from: data).query?.pages ?? []
        let photos = pages.compactMap { photo(from: $0, stop: stop, stopName: stopName) }
        return Array(photos.sorted { a, b in
            a.namesStop != b.namesStop ? a.namesStop : a.distance < b.distance
        }.prefix(limit))
    }

    private static func photo(from page: Response.Page, stop: LatLon, stopName: String) -> StopPhoto? {
        guard let info = page.imageinfo?.first, let mime = info.mime, photoTypes.contains(mime),
              let thumb = info.thumburl.flatMap(URL.init(string:)), thumb.scheme == "https",
              let pageURL = info.descriptionurl.flatMap(URL.init(string:)), pageURL.scheme == "https" else { return nil }
        let meta = info.extmetadata ?? [:]
        guard let licence = licence(code: meta["License"]?.value, shortName: meta["LicenseShortName"]?.value) else { return nil }
        let author = meta["Artist"]?.value.map(plainText).flatMap { $0.isEmpty ? nil : String($0.prefix(80)) }
        // CC BY needs the author; without one we cannot show the photo correctly.
        if licence.needsAuthor, author == nil { return nil }
        let text = [displayTitle(page.title), meta["ObjectName"]?.value ?? "", plainText(meta["ImageDescription"]?.value ?? "")]
            .joined(separator: " ")
        let names = mentions(text, stopName: stopName)
        guard names || showsTransit(text) else { return nil }
        let distance = page.coordinates?.first.map { LatLon(lat: $0.lat, lon: $0.lon).distance(to: stop) } ?? .infinity
        let licenceURL = meta["LicenseUrl"]?.value.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" || $0.scheme == "http" ? $0 : nil }
        return StopPhoto(id: page.title, thumbnailURL: thumb, pageURL: pageURL, author: author, licence: licence,
                         licenceURL: licenceURL, distance: distance, namesStop: names)
    }

    /// "File:Berlin - U-Bahnhof Hallesches Tor (8195160336).jpg" → "Berlin - U-Bahnhof Hallesches Tor (8195160336)".
    static func displayTitle(_ title: String) -> String {
        var s = title.hasPrefix("File:") ? String(title.dropFirst(5)) : title
        if let dot = s.lastIndex(of: "."), s.distance(from: dot, to: s.endIndex) <= 5 { s = String(s[..<dot]) }
        return s
    }

    /// HTML from Commons ("<a href=…>Name</a>") as plain text, entities decoded, spaces collapsed.
    static func plainText(_ html: String) -> String {
        var s = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (entity, char) in [("&amp;", "&"), ("&quot;", "\""), ("&#039;", "'"), ("&#39;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " ")] {
            s = s.replacingOccurrences(of: entity, with: char)
        }
        return s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: Relevance

    /// Words that mean public transport, in the app's languages.
    static let transitWords = [
        "bahnhof", "hauptbahnhof", "hbf", "haltestelle", "bahnsteig", "gleis", "u-bahn", "s-bahn", "ubahn", "sbahn",
        "straßenbahn", "strassenbahn", "tram", "bus", "station", "stazione", "estación", "estacion", "gare", "stacja",
        "nádraží", "nadrazi", "zastávka", "zastavka", "platform", "metro", "subway", "underground", "railway", "train",
        "entrance", "eingang", "zugang", "perron", "binario", "fermata", "andén", "quai", "peron", "stanice",
    ]

    static func showsTransit(_ text: String) -> Bool {
        let words = Set(tokens(text))
        let folded = fold(text)
        return transitWords.contains { w in w.contains("-") ? folded.contains(fold(w)) : words.contains(fold(w)) }
    }

    /// The text names the stop: every longer word of its name appears ("Hbf" and "Hauptbahnhof" count as the same).
    static func mentions(_ text: String, stopName: String) -> Bool {
        let wanted = tokens(stopName).map(expand).filter { $0.count >= 3 }
        guard !wanted.isEmpty else { return false }
        let have = Set(tokens(text).map(expand))
        return wanted.allSatisfy(have.contains)
    }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "ß", with: "ss")
    }

    private static func tokens(_ s: String) -> [String] {
        fold(s).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func expand(_ token: String) -> String {
        switch token {
        case "hbf": return "hauptbahnhof"
        case "bf", "bhf": return "bahnhof"
        case "str": return "strasse"
        default: return token
        }
    }
}

/// Loads and keeps the photos of each stop: in memory for the session and on disk for a week
/// (photos of a station rarely change). Thumbnails go through the same cached session.
final class StopPhotoLoader: @unchecked Sendable {
    static let shared = StopPhotoLoader()
    static let maxAge: TimeInterval = 7 * 24 * 3600

    let session: URLSession
    private let cache: ResponseCache
    private let lock = NSLock()
    private var memory: [String: [StopPhoto]] = [:]

    init(session: URLSession? = nil, cache: ResponseCache = ResponseCache()) {
        self.cache = cache
        if let session {
            self.session = session
        } else {
            let cfg = URLSessionConfiguration.default
            cfg.timeoutIntervalForRequest = 15
            #if !canImport(FoundationNetworking)
            // Low Data Mode: no photos.
            cfg.allowsConstrainedNetworkAccess = false
            #endif
            cfg.httpAdditionalHeaders = ["User-Agent": AppInfo.userAgent]
            cfg.urlCache = URLCache(memoryCapacity: 8 * 1024 * 1024, diskCapacity: 40 * 1024 * 1024, diskPath: "StopPhotos")
            cfg.requestCachePolicy = .returnCacheDataElseLoad
            self.session = URLSession(configuration: cfg)
        }
    }

    static func key(at point: LatLon, radius: Int) -> String {
        "commons|\(LatLon.format(point.lat, 4)),\(LatLon.format(point.lon, 4))|\(radius)"
    }

    func cached(at point: LatLon, radius: Int) -> [StopPhoto]? {
        lock.lock(); defer { lock.unlock() }
        return memory[Self.key(at: point, radius: radius)]
    }

    /// The photos near a stop; an empty list when there are none or the lookup failed.
    func photos(at point: LatLon, name: String, radius: Int, now: Date = Date()) async -> [StopPhoto] {
        guard point.isValidCoordinate else { return [] }
        let key = Self.key(at: point, radius: radius)
        if let hit = cached(at: point, radius: radius) { return hit }
        // Memory first, then the copy on disk while it is younger than a week.
        if let entry = cache.stale(key), now.timeIntervalSince(entry.date) < Self.maxAge,
           let list = try? StopPhotos.parse(entry.data, stop: point, stopName: name) {
            remember(list, key: key)
            return list
        }
        let url = StopPhotos.requestURL(at: point, radius: radius)
        var req = URLRequest(url: url)
        req.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return [] }
            let list = try StopPhotos.parse(data, stop: point, stopName: name)
            cache.store(key, data: data, url: url.absoluteString, persist: true, now: now)
            remember(list, key: key)
            return list
        } catch {
            return []
        }
    }

    /// A thumbnail's bytes, from the URL cache when it was shown before.
    func thumbnail(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    private func remember(_ list: [StopPhoto], key: String) {
        lock.lock(); defer { lock.unlock() }
        memory[key] = list
    }
}

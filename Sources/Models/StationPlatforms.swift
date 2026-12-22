// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A platform of a station from OpenStreetMap (`railway=platform`, `public_transport=platform`), with the
/// tracks it serves ("11", "12") from `ref`, `local_ref` or `railway:track_ref`, and its floor.
struct StationPlatform: Codable, Equatable, Sendable {
    let refs: [String]
    let coordinate: LatLon
    var level: Double? = nil
}

/// Platform-to-platform walks (#427). Transitous routes a change through the station (`useRoutedTransfers`),
/// but where the feed has one point for the whole station (DELFI "Frankfurt (Main) Hauptbahnhof"), the walk
/// ends there and not at platform 11: 123 m from the S-Bahn instead of about 350 m (checked 21.12.2026).
/// With the platforms from OpenStreetMap the part from that point to the platform of the track is added to the
/// change; where the feed already has the platform, the distance is about zero and nothing changes.
enum PlatformWalk {
    /// Less than this between the walk's end and the platform: the feed has the platform already.
    static let minimumMeters = 60.0
    /// A platform of that track further away belongs to another station.
    static let maximumMeters = 600.0
    /// Indoors one rarely walks straight: stairs, corridors, the way round the tracks.
    static let detour = 1.25
    /// Walking speed for the added part (the router's own, about 4.3 km/h).
    static let speed = 1.2

    /// Track names as signs and OSM write them: "Gleis 11" → "11", "11a" stays, "A-C" sections dropped.
    static func normalize(_ track: String) -> String {
        var t = track.uppercased().trimmingCharacters(in: .whitespaces)
        for word in ["GLEIS ", "GL. ", "TRACK ", "PLATFORM ", "BAHNSTEIG ", "STEIG ", "BINARIO ", "VOIE ", "SPOOR ", "PERON ", "KOLEJ "] where t.hasPrefix(word) {
            t = String(t.dropFirst(word.count))
        }
        if let space = t.firstIndex(of: " ") { t = String(t[..<space]) }
        return t
    }

    /// Every track a platform's tags name: "11;12", "11/12", "11-12" (two tracks, not a range), "11+12".
    static func refs(_ tags: [String: String]) -> [String] {
        let raw = [tags["railway:track_ref"], tags["local_ref"], tags["ref"]].compactMap { $0 }
        var out: [String] = []
        for value in raw {
            for part in value.split(whereSeparator: { ";,/+-".contains($0) }) {
                let n = normalize(String(part))
                if !n.isEmpty, n.count <= 5, !out.contains(n) { out.append(n) }
            }
        }
        return out
    }

    /// The platform of `track` nearest to `point`; tracks like "11a" also find a platform signed "11".
    static func platform(track: String?, near point: LatLon, in platforms: [StationPlatform]) -> StationPlatform? {
        guard let track, !track.isEmpty else { return nil }
        let t = normalize(track)
        let digits = String(t.prefix { $0.isNumber })
        func nearest(_ match: (StationPlatform) -> Bool) -> StationPlatform? {
            platforms.filter(match).filter { $0.coordinate.distance(to: point) <= maximumMeters }
                .min { $0.coordinate.distance(to: point) < $1.coordinate.distance(to: point) }
        }
        if let exact = nearest({ $0.refs.contains(t) }) { return exact }
        guard !digits.isEmpty, digits != t else { return nil }
        return nearest { $0.refs.contains(digits) }
    }

    /// Metres to add to a change: from where the router's walk ends (or starts) to the platform of the track.
    static func extraMeters(at point: LatLon, track: String?, platforms: [StationPlatform]) -> Double {
        guard let p = platform(track: track, near: point, in: platforms) else { return 0 }
        let d = p.coordinate.distance(to: point)
        return d >= minimumMeters ? d * detour : 0
    }

    /// Both ends of a change: from the arriving platform to the walk's start, from its end to the leaving one.
    static func extraMeters(incoming: Leg, walks: [Leg], outgoing: Leg, platforms: [StationPlatform]) -> Double {
        let start = walks.first?.from.coordinate ?? incoming.to.coordinate
        let end = walks.last?.to.coordinate ?? outgoing.from.coordinate
        return extraMeters(at: start, track: incoming.to.track ?? incoming.to.scheduledTrack, platforms: platforms)
            + extraMeters(at: end, track: outgoing.from.track ?? outgoing.from.scheduledTrack, platforms: platforms)
    }
}

/// Platforms around the stations where an itinerary changes trains, from OpenStreetMap via Overpass, once per
/// station and kept on disk (like `StationExits`, same switch "Exit numbers from OpenStreetMap"). Only the
/// station's position is sent.
final class StationPlatforms: @unchecked Sendable {
    static let shared = StationPlatforms(cacheFile: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("station-platforms-v1.json"))

    static let radius = 450.0
    static let cacheLifetime: TimeInterval = 30 * 24 * 3600
    /// Nothing found is asked again after a day (a hiccup, or the station got mapped).
    static let emptyLifetime: TimeInterval = 24 * 3600
    static let cacheLimit = 300

    private struct Entry: Codable { var platforms: [StationPlatform]; var at: Date }

    private let lock = NSLock()
    private var areas: [String: Entry] = [:]
    private var loading: Set<String> = []
    private var failed: [String: Date] = [:]
    private var cacheLoaded = false
    private let cacheFile: URL?
    private let session: URLSession

    init(session: URLSession? = nil, cacheFile: URL? = nil) {
        self.cacheFile = cacheFile
        if let session { self.session = session } else {
            let cfg = URLSessionConfiguration.default
            cfg.timeoutIntervalForRequest = 15
            cfg.urlCache = nil
            self.session = URLSession(configuration: cfg)
        }
    }

    /// About 100 m: platforms of one station share an area.
    static func areaKey(_ p: LatLon) -> String { String(format: "%.3f,%.3f", p.lat, p.lon) }

    /// Rail changes only: buses and trams stop in the street, where the feed's stop is the stop.
    static func needsPlatforms(_ leg: Leg) -> Bool { StationExits.stationModes.contains(leg.mode) }

    /// Reads the disk cache ahead (at launch, off the main thread), so the first route does not wait for it.
    func warm() { lock.withLock { loadCacheLocked() } }

    /// Platforms known around `point`; nil when not loaded.
    func platforms(near point: LatLon) -> [StationPlatform]? {
        lock.lock(); defer { lock.unlock() }
        loadCacheLocked()
        return areas[Self.areaKey(point)]?.platforms
    }

    /// Store found platforms (tests, and after a lookup).
    func store(_ platforms: [StationPlatform], near point: LatLon, at time: Date = Date()) {
        lock.withLock { areas[Self.areaKey(point)] = Entry(platforms: platforms, at: time) }
    }

    /// The extra metres of a change, with what is loaded (0 when nothing is).
    func extraMeters(incoming: Leg, walks: [Leg], outgoing: Leg) -> Double {
        guard Self.needsPlatforms(incoming) || Self.needsPlatforms(outgoing) else { return 0 }
        let at = walks.last?.to.coordinate ?? outgoing.from.coordinate
        guard let list = platforms(near: at) ?? platforms(near: incoming.to.coordinate) else { return 0 }
        return PlatformWalk.extraMeters(incoming: incoming, walks: walks, outgoing: outgoing, platforms: list)
    }

    /// Looks up the stations where the itinerary changes between trains. True when new platforms arrived.
    @discardableResult
    func load(_ it: Itinerary) async -> Bool {
        guard StationExits.enabled else { return false }
        var wanted: [LatLon] = []
        let legs = it.legs
        for i in legs.indices where legs[i].isTransit {
            guard let j = legs[(i + 1)...].firstIndex(where: \.isTransit) else { break }
            guard Self.needsPlatforms(legs[i]) || Self.needsPlatforms(legs[j]) else { continue }
            guard legs[j].from.track != nil || legs[j].from.scheduledTrack != nil || legs[i].to.track != nil else { continue }
            let p = legs[(i + 1)..<j].last?.to.coordinate ?? legs[j].from.coordinate
            if !wanted.contains(where: { Self.areaKey($0) == Self.areaKey(p) }) { wanted.append(p) }
        }
        let fetch: [LatLon] = lock.withLock {
            loadCacheLocked()
            return wanted.filter { p in
                let k = Self.areaKey(p)
                if let e = areas[k], Date().timeIntervalSince(e.at) < (e.platforms.isEmpty ? Self.emptyLifetime : Self.cacheLifetime) { return false }
                if loading.contains(k) { return false }
                if let f = failed[k], Date().timeIntervalSince(f) < 600 { return false }
                loading.insert(k)
                return true
            }
        }
        var found = false
        for p in fetch {
            let k = Self.areaKey(p)
            let result = try? await request(around: p)
            lock.withLock {
                loading.remove(k)
                // A cancelled lookup (the view went away) is not a failure: the next visit may try again at once.
                if let result { areas[k] = Entry(platforms: result, at: Date()); found = found || !result.isEmpty } else if !Task.isCancelled { failed[k] = Date() }
            }
        }
        if !fetch.isEmpty { saveCache() }
        return found
    }

    // MARK: Disk

    private func loadCacheLocked() {
        guard !cacheLoaded else { return }
        cacheLoaded = true
        guard let cacheFile, let data = try? Data(contentsOf: cacheFile),
              let saved = try? JSONDecoder().decode([String: Entry].self, from: data) else { return }
        for (k, v) in saved where areas[k] == nil { areas[k] = v }
    }

    private func saveCache() {
        guard let cacheFile else { return }
        let snapshot: [String: Entry] = lock.withLock {
            Dictionary(uniqueKeysWithValues: areas.sorted { $0.value.at > $1.value.at }.prefix(Self.cacheLimit).map { ($0.key, $0.value) })
        }
        if let data = try? JSONEncoder().encode(snapshot) { try? data.write(to: cacheFile, options: .atomic) }
    }

    // MARK: Overpass

    static func query(around p: LatLon) -> String {
        let at = "\(Int(radius)),\(p.lat),\(p.lon)"
        return "[out:json][timeout:15];"
            + "(nwr(around:\(at))[\"railway\"=\"platform\"];"
            + "nwr(around:\(at))[\"public_transport\"=\"platform\"][\"bus\"!=\"yes\"];);out center tags;"
    }

    private struct Response: Decodable {
        struct Center: Decodable { let lat: Double; let lon: Double }
        struct Element: Decodable {
            let lat: Double?
            let lon: Double?
            let center: Center?
            let tags: [String: String]?
        }
        let elements: [Element]
        /// Overpass answers timeouts and overload with 200, `elements: []` and a remark: that is a failure, not "nothing".
        let remark: String?
    }

    static func parse(_ data: Data) throws -> [StationPlatform] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        if let remark = response.remark, remark.lowercased().contains("error") { throw URLError(.badServerResponse) }
        return response.elements.compactMap { e in
            guard let lat = e.lat ?? e.center?.lat, let lon = e.lon ?? e.center?.lon else { return nil }
            let tags = e.tags ?? [:]
            let refs = PlatformWalk.refs(tags)
            let point = LatLon(lat: lat, lon: lon)
            guard !refs.isEmpty, point.isValidCoordinate else { return nil }
            let level = StationLevels.parse(tags["level"]).first  // finite and sane only (JSON cache cannot hold NaN)
            return StationPlatform(refs: refs, coordinate: point, level: level)
        }
    }

    private func request(around p: LatLon) async throws -> [StationPlatform] {
        var last: Error = URLError(.badServerResponse)
        for url in StationExits.endpoints {
            do {
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                req.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
                var allowed = CharacterSet.alphanumerics
                allowed.insert(charactersIn: "-._~")
                req.httpBody = Data(("data=" + (Self.query(around: p).addingPercentEncoding(withAllowedCharacters: allowed) ?? "")).utf8)
                let (data, response) = try await session.data(for: req)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                return try Self.parse(data)
            } catch {
                // Cancelled (the view went away): stop, don't try the next server.
                if Task.isCancelled || error is CancellationError { throw error }
                last = error
            }
        }
        throw last
    }
}

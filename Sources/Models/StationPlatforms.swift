// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A platform of a station from OpenStreetMap (`railway=platform`, `public_transport=platform`) or its edge at one
/// track (`railway=platform_edge`), with the tracks it serves ("11", "12") from `ref`, `local_ref` or
/// `railway:track_ref`, its floor and its two ends. Without tracks only the ends count (`ExitAdvice`).
struct StationPlatform: Codable, Equatable, Sendable {
    let refs: [String]
    let coordinate: LatLon
    var level: Double? = nil
    /// The two points of its outline furthest apart; nil for a platform mapped as a point.
    var ends: [LatLon]? = nil
    /// The edge at one track, not the whole platform.
    var isEdge: Bool? = nil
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
            platforms.filter { $0.isEdge != true && match($0) }.filter { $0.coordinate.distance(to: point) <= maximumMeters }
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

    // MARK: Where the train stands (ExitAdvice, Publit#289)

    /// A platform signed with the track is this far from the feed's stop point at most; an unsigned one is right beside it.
    static let signedReach = 60.0
    static let unsignedReach = 25.0

    /// The platforms a train may stop at: the one signed with its track ("2" is "2A" and "2B" together), else every
    /// one right beside the stop point that is not signed with other tracks. One outline per track.
    static func outlines(at place: Place, in platforms: [StationPlatform]) -> [PlatformOutline] {
        let track = (place.track ?? place.scheduledTrack).flatMap { $0.isEmpty ? nil : $0 }
        func within(_ metres: Double) -> [StationPlatform] {
            platforms.filter { p in p.ends.map { PathGeometry.distance(place.coordinate, toLine: $0) <= metres } ?? false }
        }
        if let track {
            // "5 D-G": a train in some sections only, and where they are is not known.
            if hasSections(track) { return [] }
            let t = normalize(track), near = within(signedReach)
            var own = near.filter { $0.refs.contains(t) }
            if own.isEmpty, t.allSatisfy(\.isNumber) {
                // One section beside the stop point brings the others along, which may be a train's length away.
                let sections = { (p: StationPlatform) in p.refs.contains { isSection($0, of: t) } }
                if near.contains(where: sections) { own = within(PlatformOutline.lengths.upperBound).filter(sections) }
            }
            let edges = own.filter { $0.isEdge == true }
            if !edges.isEmpty { own = edges }
            if !own.isEmpty { return [outline(own)] }
        }
        let beside = within(unsignedReach).filter { track == nil || $0.refs.isEmpty }
        // "2A" and "2B" together again.
        let signed = Dictionary(grouping: beside.filter { !$0.refs.isEmpty }) { p in p.refs.map { r in
            let digits = r.prefix { $0.isNumber }
            return digits.isEmpty ? r : String(digits)
        } }
        return signed.values.map(outline) + beside.filter(\.refs.isEmpty).map { outline([$0]) }
    }

    private static func outline(_ sections: [StationPlatform]) -> PlatformOutline {
        PlatformOutline(ends: sections.flatMap { $0.ends ?? [] }, level: sections.lazy.compactMap(\.level).first)
    }

    /// "2A" is a section of track 2.
    private static func isSection(_ ref: String, of track: String) -> Bool {
        ref.count > track.count && ref.hasPrefix(track) && ref.dropFirst(track.count).allSatisfy(\.isLetter)
    }

    /// "Gleis 5 D-G" names sections after the track.
    private static func hasSections(_ track: String) -> Bool {
        let words = track.split(separator: " ")
        guard let number = words.firstIndex(where: { $0.contains(where: \.isNumber) }) else { return false }
        return number + 1 < words.count
    }
}

extension PathGeometry {
    /// Metres from `p` to the straight line between two points.
    static func distance(_ p: LatLon, toLine ends: [LatLon]) -> Double {
        guard let a = ends.first, let b = ends.last else { return .infinity }
        let length = a.distance(to: b)
        guard length > 0 else { return p.distance(to: a) }
        let heading = bearing(a, b), along = min(max(ahead(of: a, heading: heading, to: p), 0), length)
        let t = along / length
        return p.distance(to: LatLon(lat: a.lat + (b.lat - a.lat) * t, lon: a.lon + (b.lon - a.lon) * t))
    }
}

/// Platforms around the stations where an itinerary changes trains, from OpenStreetMap via Overpass, once per
/// station and kept on disk (like `StationExits`, same switch "Exit numbers from OpenStreetMap"). Only the
/// station's position is sent.
final class StationPlatforms: @unchecked Sendable {
    static let shared = StationPlatforms(cacheFile: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("station-platforms-v2.json"))
    /// Posted on the main thread when new platforms arrived: the boarding hints are worked out again.
    static let changed = Notification.Name("StationPlatforms.changed")

    static let radius = 450.0
    /// Platforms looked up this close by are the same station's.
    static let sharedRadius = 200.0
    static let cacheLifetime: TimeInterval = 30 * 24 * 3600
    /// Nothing found is asked again after a day (a hiccup, or the station got mapped).
    static let emptyLifetime: TimeInterval = 24 * 3600
    static let cacheLimit = 300

    private struct Entry: Codable { var platforms: [StationPlatform]; var at: Date; var center: LatLon }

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

    /// Platforms known around `point`, also from a lookup for another point of the same station.
    func platforms(around point: LatLon) -> [StationPlatform]? {
        lock.lock(); defer { lock.unlock() }
        loadCacheLocked()
        if let here = areas[Self.areaKey(point)] { return here.platforms }
        return areas.values.filter { $0.center.distance(to: point) <= Self.sharedRadius }
            .min { $0.center.distance(to: point) < $1.center.distance(to: point) }?.platforms
    }

    /// Where a train may stand at `place` (`ExitAdvice.platformLookup`).
    func outlines(at place: Place) -> [PlatformOutline] {
        platforms(around: place.coordinate).map { PlatformWalk.outlines(at: place, in: $0) } ?? []
    }

    /// Store found platforms (tests, and after a lookup).
    func store(_ platforms: [StationPlatform], near point: LatLon, at time: Date = Date()) {
        lock.withLock { areas[Self.areaKey(point)] = Entry(platforms: platforms, at: time, center: point) }
    }

    /// The extra metres of a change, with what is loaded (0 when nothing is).
    func extraMeters(incoming: Leg, walks: [Leg], outgoing: Leg) -> Double {
        guard Self.needsPlatforms(incoming) || Self.needsPlatforms(outgoing) else { return 0 }
        let at = walks.last?.to.coordinate ?? outgoing.from.coordinate
        guard let list = platforms(near: at) ?? platforms(near: incoming.to.coordinate) else { return 0 }
        return PlatformWalk.extraMeters(incoming: incoming, walks: walks, outgoing: outgoing, platforms: list)
    }

    /// Where the itinerary needs platforms: changes between trains with a track, and rides with a boarding hint.
    static func wanted(_ legs: [Leg], exits: StationExits = .shared) -> [LatLon] {
        var wanted: [LatLon] = []
        for i in legs.indices where legs[i].isTransit {
            guard let j = legs[(i + 1)...].firstIndex(where: \.isTransit) else { break }
            guard needsPlatforms(legs[i]) || needsPlatforms(legs[j]) else { continue }
            guard legs[j].from.track != nil || legs[j].from.scheduledTrack != nil || legs[i].to.track != nil else { continue }
            let p = legs[(i + 1)..<j].last?.to.coordinate ?? legs[j].from.coordinate
            if !wanted.contains(where: { areaKey($0) == areaKey(p) }) { wanted.append(p) }
        }
        for i in legs.indices where ExitAdvice.needsPlatform(i, in: legs, exits: exits) {
            let p = legs[i].to.coordinate
            if !wanted.contains(where: { $0.distance(to: p) <= sharedRadius }) { wanted.append(p) }
        }
        return wanted
    }

    /// Looks up the stations of `wanted`. True when new platforms arrived.
    @discardableResult
    func load(_ it: Itinerary) async -> Bool {
        guard StationExits.enabled else { return false }
        let wanted = Self.wanted(it.legs)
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
                if let result { areas[k] = Entry(platforms: result, at: Date(), center: p); found = found || !result.isEmpty } else if !Task.isCancelled { failed[k] = Date() }
            }
        }
        if !fetch.isEmpty { saveCache() }
        if found { await MainActor.run { NotificationCenter.default.post(name: Self.changed, object: nil) } }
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
            + "(nwr(around:\(at))[\"railway\"~\"^platform(_edge)?$\"];"
            + "nwr(around:\(at))[\"public_transport\"=\"platform\"][\"bus\"!=\"yes\"];);out geom;"
    }

    private struct Response: Decodable {
        struct Point: Decodable { let lat: Double; let lon: Double }
        struct Bounds: Decodable { let minlat: Double; let minlon: Double; let maxlat: Double; let maxlon: Double }
        struct Member: Decodable { let geometry: [Point?]? }
        struct Element: Decodable {
            let lat: Double?
            let lon: Double?
            let bounds: Bounds?
            let geometry: [Point?]?
            let members: [Member]?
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
            // The middle of its bounds, as Overpass' own `center`.
            guard let lat = e.lat ?? e.bounds.map({ ($0.minlat + $0.maxlat) / 2 }),
                  let lon = e.lon ?? e.bounds.map({ ($0.minlon + $0.maxlon) / 2 }) else { return nil }
            let tags = e.tags ?? [:]
            let refs = PlatformWalk.refs(tags)
            let point = LatLon(lat: lat, lon: lon)
            let outline = ((e.geometry ?? []) + (e.members ?? []).flatMap { $0.geometry ?? [] })
                .compactMap { $0.map { LatLon(lat: $0.lat, lon: $0.lon) } }.filter(\.isValidCoordinate)
            let ends = PathGeometry.farthest(outline).map { [$0, $1] }
            guard !refs.isEmpty || ends != nil, point.isValidCoordinate else { return nil }
            let level = StationLevels.parse(tags["level"]).first  // finite and sane only (JSON cache cannot hold NaN)
            return StationPlatform(refs: refs, coordinate: point, level: level, ends: ends, isEdge: tags["railway"] == "platform_edge" ? true : nil)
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

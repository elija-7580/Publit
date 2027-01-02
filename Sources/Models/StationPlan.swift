// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Station plan (#443): the platforms, entrances, lifts, escalators and stairs of a station from OpenStreetMap,
// by floor, and the way from one platform to another (step-free with lifts only). No routing through the
// station's corridors: that needs a routing server with the indoor layout (Transitous has it switched off).
// The way here is the nearest lift, escalator or stair between the two floors, with straight lines and a
// detour factor, and says so.

/// One thing on the station plan.
struct StationPlanItem: Codable, Equatable, Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        case platform, entrance, elevator, escalator, stairs
    }

    /// "n123", "w456": the OpenStreetMap element.
    let id: String
    let kind: Kind
    let coordinate: LatLon
    /// Platform tracks ("3/4"), entrance number or name; nil when OSM has none.
    let label: String?
    /// The floors it is on or connects (a lift: all its stops). Empty: not tagged.
    let levels: [Double]

    /// Connects floors: lifts, escalators, stairs.
    var connectsLevels: Bool { kind == .elevator || kind == .escalator || kind == .stairs }

    /// On this floor, or not tagged with one (then it is shown on every floor).
    func isOn(_ level: Double?) -> Bool {
        guard let level else { return true }
        return levels.isEmpty || levels.contains(level)
    }
}

/// The way from one platform to another.
struct StationPlanWay: Equatable, Sendable {
    /// The lift, escalator or stair to take; nil on the same floor (or when the floors are not tagged).
    let via: StationPlanItem?
    let fromLevel: Double?
    let toLevel: Double?
    /// Walking metres, straight lines times the indoor detour.
    let meters: Double
    /// Floors differ, but no lift (step-free) or no connection at all is mapped between them.
    let missingConnection: Bool

    var minutes: Int { max(1, Int((meters / PlatformWalk.speed / 60).rounded(.up))) }
}

struct StationPlan: Equatable, Sendable {
    let items: [StationPlanItem]

    var isEmpty: Bool { items.isEmpty }

    /// Every floor something is on, top floor first.
    var levels: [Double] { Array(Set(items.flatMap(\.levels))).sorted(by: >) }

    var platforms: [StationPlanItem] {
        items.filter { $0.kind == .platform }.sorted { StationPlan.order($0.label) < StationPlan.order($1.label) }
    }

    func count(_ kind: StationPlanItem.Kind) -> Int { items.filter { $0.kind == kind }.count }

    func items(on level: Double?) -> [StationPlanItem] { items.filter { $0.isOn(level) } }

    /// Platforms by number ("2" before "10"), then by name.
    static func order(_ label: String?) -> (Int, String) {
        let l = label ?? ""
        return (Int(l.prefix { $0.isNumber }) ?? Int.max, l)
    }

    /// From platform `a` to platform `b`: the lift, escalator or stair with the shortest walk between their
    /// floors. `stepFree` takes lifts only. A platform on several floors (rare) counts with its first one.
    func way(from a: StationPlanItem, to b: StationPlanItem, stepFree: Bool) -> StationPlanWay {
        let la = a.levels.first, lb = b.levels.first
        let straight = a.coordinate.distance(to: b.coordinate) * PlatformWalk.detour
        guard let la, let lb, la != lb else {
            return StationPlanWay(via: nil, fromLevel: la, toLevel: lb, meters: straight, missingConnection: false)
        }
        let candidates = items.filter { item in
            guard item.connectsLevels, !stepFree || item.kind == .elevator else { return false }
            return StationPlan.connects(item, la, lb)
        }
        func walk(_ c: StationPlanItem) -> Double {
            (a.coordinate.distance(to: c.coordinate) + c.coordinate.distance(to: b.coordinate)) * PlatformWalk.detour
        }
        guard let best = candidates.min(by: { walk($0) < walk($1) }) else {
            return StationPlanWay(via: nil, fromLevel: la, toLevel: lb, meters: straight, missingConnection: true)
        }
        return StationPlanWay(via: best, fromLevel: la, toLevel: lb, meters: walk(best), missingConnection: false)
    }

    /// A lift stops at both floors; a stair or escalator spans them (one flight per floor is often mapped
    /// as "-1;0", so a stair from -1 to 0 also counts for -2 → 0 only when it spans that far).
    static func connects(_ item: StationPlanItem, _ a: Double, _ b: Double) -> Bool {
        guard let lo = item.levels.min(), let hi = item.levels.max(), item.levels.count >= 2 else { return false }
        if item.kind == .elevator { return item.levels.contains(a) && item.levels.contains(b) }
        return lo <= min(a, b) && hi >= max(a, b)
    }
}

/// OpenStreetMap's `level` tag: "0", "-1;0", "0-2" (a range), "-2--1", "1.5". Unparsable parts are skipped.
enum StationLevels {
    static func parse(_ raw: String?) -> [Double] {
        guard let raw else { return [] }
        var out: [Double] = []
        for part in raw.split(separator: ";") {
            let p = part.trimmingCharacters(in: .whitespaces)
            if let v = Double(p) { if sane(v) { out.append(v) }; continue }
            // A range: the dash after the first character ("-2--1": from -2 to -1).
            let body = p.dropFirst()
            guard let dash = body.firstIndex(of: "-") else { continue }
            let lo = Double(p[p.startIndex..<dash]), hi = Double(p[p.index(after: dash)...])
            guard let lo, let hi, sane(lo), sane(hi), lo <= hi, hi - lo <= 20 else { continue }
            var v = lo
            while v <= hi { out.append(v); v += 1 }
        }
        var unique: [Double] = []
        for v in out where !unique.contains(v) { unique.append(v) }
        return unique.sorted()
    }

    /// Real floors only: OSM text can hold "inf", "nan" or "1e20" (a range of those never ends, `Int()` traps).
    static func sane(_ v: Double) -> Bool { v.isFinite && abs(v) <= 200 }

    /// "0", "-1", "1.5" for the floor chip.
    static func name(_ level: Double) -> String {
        level == level.rounded() ? String(Int(level)) : String(level)
    }
}

/// Station plans from OpenStreetMap via Overpass, once per station and kept on disk for a month. Only the
/// station's position is sent, and only when the user opens the plan (same switch as the exit numbers).
final class StationPlans: @unchecked Sendable {
    static let shared = StationPlans(cacheFile: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("station-plans-v1.json"))

    static let radius = 300.0
    static let cacheLifetime: TimeInterval = 30 * 24 * 3600
    static let emptyLifetime: TimeInterval = 24 * 3600
    static let cacheLimit = 60
    /// Stairs outside a station are everywhere: only those tagged as inside (level, indoor, tunnel) count.
    static let maxItems = 400

    private struct Entry: Codable { var items: [StationPlanItem]; var at: Date }

    private let lock = NSLock()
    private var areas: [String: Entry] = [:]
    private var cacheLoaded = false
    private let cacheFile: URL?
    private let session: URLSession

    init(session: URLSession? = nil, cacheFile: URL? = nil) {
        self.cacheFile = cacheFile
        if let session { self.session = session } else {
            let cfg = URLSessionConfiguration.default
            cfg.timeoutIntervalForRequest = 20
            cfg.urlCache = nil
            self.session = URLSession(configuration: cfg)
        }
    }

    static func areaKey(_ p: LatLon) -> String { String(format: "%.3f,%.3f", p.lat, p.lon) }

    /// The cached plan, if fresh enough.
    func cached(near p: LatLon, now: Date = Date()) -> StationPlan? {
        lock.lock(); defer { lock.unlock() }
        loadCacheLocked()
        // An empty plan is kept a day only: the station may be mapped soon, or the answer was a hiccup.
        guard let e = areas[Self.areaKey(p)],
              now.timeIntervalSince(e.at) < (e.items.isEmpty ? Self.emptyLifetime : Self.cacheLifetime) else { return nil }
        return StationPlan(items: e.items)
    }

    func store(_ items: [StationPlanItem], near p: LatLon, at time: Date = Date()) {
        lock.withLock { areas[Self.areaKey(p)] = Entry(items: items, at: time) }
    }

    /// The plan around a station: cached, else from Overpass. Throws when every server failed.
    func plan(near p: LatLon) async throws -> StationPlan {
        if let c = cached(near: p) { return c }
        let items = try await request(around: p)
        store(items, near: p)
        saveCache()
        return StationPlan(items: items)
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
        return "[out:json][timeout:20];("
            + "nwr(around:\(at))[\"railway\"=\"platform\"];"
            + "nwr(around:\(at))[\"public_transport\"=\"platform\"][\"bus\"!=\"yes\"];"
            + "node(around:\(at))[\"railway\"~\"^(subway|train_station)_entrance$\"];"
            + "nwr(around:\(at))[\"highway\"=\"elevator\"];"
            + "way(around:\(at))[\"highway\"=\"steps\"];"
            + ");out center tags;"
    }

    static func parse(_ data: Data) throws -> [StationPlanItem] {
        var out: [StationPlanItem] = []
        var seen: Set<String> = []
        let response = try JSONDecoder().decode(Overpass.Response.self, from: data)
        if let remark = response.remark, remark.lowercased().contains("error") { throw URLError(.badServerResponse) }
        for e in response.elements {
            guard let lat = e.lat ?? e.center?.lat, let lon = e.lon ?? e.center?.lon else { continue }
            let point = LatLon(lat: lat, lon: lon)
            let tags = e.tags ?? [:]
            guard point.isValidCoordinate, let item = item(id: "\(e.type.prefix(1))\(e.id)", at: point, tags: tags),
                  seen.insert(item.id).inserted else { continue }
            out.append(item)
            if out.count >= maxItems { break }
        }
        return out
    }

    /// What an element is on the plan; nil for things that are not (outdoor stairs, bus platforms).
    static func item(id: String, at point: LatLon, tags: [String: String]) -> StationPlanItem? {
        var levels = StationLevels.parse(tags["level"])
        if levels.isEmpty, let r = tags["repeat_on"] { levels = StationLevels.parse(r) }
        switch (tags["railway"], tags["public_transport"], tags["highway"]) {
        case ("subway_entrance", _, _), ("train_station_entrance", _, _):
            let label = StationExits.clean(tags["ref"] ?? "") ?? tags["name"].flatMap(StationExits.cleanName)
            return StationPlanItem(id: id, kind: .entrance, coordinate: point, label: label, levels: levels)
        case ("platform", _, _), (_, "platform", _):
            let refs = PlatformWalk.refs(tags)
            let label = refs.isEmpty ? tags["name"] : refs.joined(separator: "/")
            return StationPlanItem(id: id, kind: .platform, coordinate: point, label: label, levels: levels)
        case (_, _, "elevator"):
            return StationPlanItem(id: id, kind: .elevator, coordinate: point, label: nil, levels: levels)
        case (_, _, "steps"):
            let conveying = tags["conveying"].map { $0 != "no" } ?? false
            let inside = !levels.isEmpty || tags["indoor"].map { $0 != "no" } == true || tags["tunnel"] == "yes"
                || tags["covered"] == "yes"
            guard conveying || inside else { return nil }
            return StationPlanItem(id: id, kind: conveying ? .escalator : .stairs, coordinate: point, label: nil, levels: levels)
        default:
            return nil
        }
    }

    private func request(around p: LatLon) async throws -> [StationPlanItem] {
        try await Overpass.fetch(Self.query(around: p), session: session, parse: Self.parse)
    }
}

/// Station plans and explicitly requested map categories use the same bounded Overpass fallback.
enum Overpass {
    struct Response: Decodable {
        struct Center: Decodable { let lat: Double; let lon: Double }
        struct Element: Decodable {
            let type: String
            let id: Int64
            let lat: Double?
            let lon: Double?
            let center: Center?
            let tags: [String: String]?
        }
        let elements: [Element]
        /// Overpass answers timeouts and overload with 200, `elements: []` and a remark: that is a failure, not "nothing".
        let remark: String?
    }

    static func fetch<Result>(_ query: String, session: URLSession = .shared,
                              parse: (Data) throws -> Result) async throws -> Result {
        var last: Error = URLError(.badServerResponse)
        for url in StationExits.endpoints {
            do {
                try Task.checkCancellation()
                var req = URLRequest(url: url, timeoutInterval: 25)
                req.httpMethod = "POST"
                req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                req.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
                var allowed = CharacterSet.alphanumerics
                allowed.insert(charactersIn: "-._~")
                req.httpBody = Data(("data=" + (query.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")).utf8)
                let (data, response) = try await session.data(for: req)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                return try parse(data)
            } catch {
                // Cancelled (the view went away): stop, don't try the next server.
                if Task.isCancelled || error is CancellationError { throw error }
                last = error
            }
        }
        throw last
    }
}

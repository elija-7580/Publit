import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A way out of a station, from OpenStreetMap: `railway=subway_entrance`, `train_station_entrance`
/// or `public_transport=entrance`. Signed with a number or letter ("A", "B2", "12") in `ref`, or with
/// a name ("Nord", "Bahnhofplatz"); some have neither and only say where the door is.
struct StationEntrance: Codable, Equatable, Sendable {
    let id: Int64
    let ref: String?
    var name: String? = nil
    let coordinate: LatLon

    /// What the sign says: the number, else the name.
    var label: String? { ref ?? name }
}

/// The best exit for walks out of a station, so you do not have to look for a station map:
/// "Take exit B2", and the door on the live map. Metro stations and railway stations alike;
/// OpenStreetMap has the entrances with their number or name. Read from Publit's monthly file of Europe's
/// exits (`tileBase`), elsewhere asked from Overpass, once per station, and kept on disk.
final class StationExits: @unchecked Sendable {
    /// The app's instance keeps what it found on disk (`cacheFile`), so exits show at once, underground
    /// without signal, and when Overpass is busy.
    static let shared = StationExits(cacheFile: StationExits.defaultCacheFile)
    /// Settings → Data → "Exit numbers from OpenStreetMap" (on). Off: no Overpass lookups at all.
    static let enabledKey = "stationExitNumbers"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    /// Entrances further than this from where you get off are another station's.
    static let radius = 250.0
    /// An entrance this close to where the walk reaches the street is the one it uses.
    static let nearExit = 40.0
    /// An entrance this close to the walk's path is on the way.
    static let nearPath = 20.0
    /// The main Overpass instance is often busy (504); the second one answers then.
    static let endpoints = [URL(string: "https://overpass-api.de/api/interpreter")!,
                            URL(string: "https://overpass.kumi.systems/api/interpreter")!,
                            URL(string: "https://overpass.private.coffee/api/interpreter")!]
    /// No door on the way: the signed one at most this much out of the way towards where the walk heads.
    static let maxDetour = 150.0
    /// Where the walk heads, for that: this far along it (or its end).
    static let headingAhead = 300.0

    private let lock = NSLock()
    /// Entrances per station (rounded place where you get off).
    private var areas: [String: [StationEntrance]] = [:]
    /// Walks that leave an underground station, and their station.
    private var walks: [String: String] = [:]
    private var loading: Set<String> = []
    private var failed: [String: Date] = [:]
    private let session: URLSession
    let defaults: UserDefaults
    /// Where found entrances are kept between launches; nil: for this session only (tests).
    private let cacheFile: URL?
    private var cacheLoaded = false
    /// When each area was looked up (for `cacheLifetime`).
    private var fetchedAt: [String: Date] = [:]

    /// Entrances rarely change: an area found is trusted this long, one with none found a few days.
    static let cacheLifetime: TimeInterval = 30 * 24 * 3600
    static let emptyLifetime: TimeInterval = 3 * 24 * 3600
    /// At most this many stations on disk (the oldest go first).
    static let cacheLimit = 400

    static var defaultCacheFile: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("station-exits-v1.json")
    }

    init(session: URLSession? = nil, defaults: UserDefaults = .standard, cacheFile: URL? = nil) {
        self.defaults = defaults
        self.cacheFile = cacheFile
        if let session {
            self.session = session
        } else {
            let cfg = URLSessionConfiguration.default
            cfg.timeoutIntervalForRequest = 15
            cfg.urlCache = nil
            self.session = URLSession(configuration: cfg)
        }
    }

    // MARK: Which walks

    /// Rides that end in a station building or underground: metro and trains (not trams and buses,
    /// which stop in the street).
    static let stationModes: Set<String> = ["SUBWAY", "METRO", "HIGHSPEED_RAIL", "LONG_DISTANCE", "REGIONAL_RAIL",
                                            "REGIONAL_FAST_RAIL", "NIGHT_RAIL", "RAIL", "SUBURBAN"]

    /// The walk after a ride that ends in a station (metro, train, or any ride whose walk starts
    /// below street level), unless it only changes to another platform of that station.
    static func leavesStation(_ legs: [Leg], at i: Int) -> Bool {
        guard legs.indices.contains(i), i > 0, !legs[i].isTransit else { return false }
        let walk = legs[i], before = legs[i - 1]
        guard before.isTransit else { return false }
        let levels = (walk.steps ?? []).flatMap { [$0.fromLevel, $0.toLevel] }.compactMap { $0 }
        let startsBelow = (levels.first ?? 0) < 0
        guard startsBelow || stationModes.contains(before.mode) else { return false }
        // Known levels: it has to come up to the street. Unknown: a short walk to another train is a change.
        if !levels.isEmpty, startsBelow { return levels.contains { $0 >= 0 } }
        if let next = legs[safe: i + 1], stationModes.contains(next.mode), (walk.distance ?? .infinity) < 250 { return false }
        return true
    }

    static func walkKey(_ leg: Leg) -> String { leg.from.coordinate.apiValue + ">" + leg.to.coordinate.apiValue }
    /// About 100 m: platforms of one station share their entrances.
    static func areaKey(_ p: LatLon) -> String { String(format: "%.3f,%.3f", p.lat, p.lon) }

    // MARK: Lookup

    /// Entrances around the station this walk leaves; nil when it does not leave one or nothing is loaded.
    func entrances(for leg: Leg) -> [StationEntrance]? {
        lock.lock(); defer { lock.unlock() }
        loadCacheLocked()
        guard let area = walks[Self.walkKey(leg)] else { return nil }
        return areas[area]
    }

    /// Looks up the stations the itinerary leaves on foot. True when new exit numbers arrived.
    @discardableResult
    func load(_ it: Itinerary) async -> Bool {
        var wanted: [(walk: String, area: String, at: LatLon)] = []
        for i in it.legs.indices where Self.leavesStation(it.legs, at: i) {
            let leg = it.legs[i]
            wanted.append((Self.walkKey(leg), Self.areaKey(leg.from.coordinate), leg.from.coordinate))
        }
        guard Self.enabled, !wanted.isEmpty else { return false }
        let fetch = claim(wanted)
        var found = false
        for f in fetch {
            let result = try? await request(around: f.at)
            found = finish(f.area, result) || found
        }
        return found
    }

    private func claim(_ wanted: [(walk: String, area: String, at: LatLon)]) -> [(area: String, at: LatLon)] {
        lock.withLock {
            loadCacheLocked()
            var fetch: [(area: String, at: LatLon)] = []
            for w in wanted {
                walks[w.walk] = w.area
                if let found = areas[w.area] {
                    // Kept from an earlier look: fresh enough, or looked up again (and kept meanwhile).
                    let age = fetchedAt[w.area].map { Date().timeIntervalSince($0) } ?? 0
                    if age < (found.isEmpty ? Self.emptyLifetime : Self.cacheLifetime) { continue }
                }
                if loading.contains(w.area) { continue }
                if let f = failed[w.area], Date().timeIntervalSince(f) < 300 { continue }
                loading.insert(w.area)
                fetch.append((w.area, w.at))
            }
            return fetch
        }
    }

    private func finish(_ area: String, _ result: [StationEntrance]?) -> Bool {
        let changed: Bool = lock.withLock {
            loading.remove(area)
            // Failed: what is kept from before stays in use.
            guard let result else { failed[area] = Date(); return false }
            let before = areas[area]
            areas[area] = result
            fetchedAt[area] = Date()
            return before != result
        }
        if changed { saveCache() }
        return changed && !(lock.withLock { areas[area] ?? [] }).isEmpty
    }

    // MARK: Kept on disk

    private struct CacheEntry: Codable {
        var at: Date
        var entrances: [StationEntrance]
    }

    /// Reads the disk cache once (call with the lock held).
    private func loadCacheLocked() {
        guard !cacheLoaded else { return }
        cacheLoaded = true
        guard let cacheFile, let data = try? Data(contentsOf: cacheFile),
              let entries = try? JSONDecoder().decode([String: CacheEntry].self, from: data) else { return }
        for (area, entry) in entries where areas[area] == nil {
            areas[area] = entry.entrances
            fetchedAt[area] = entry.at
        }
    }

    private func saveCache() {
        guard let cacheFile else { return }
        let data: Data? = lock.withLock {
            var entries: [String: CacheEntry] = [:]
            for (area, list) in areas { entries[area] = CacheEntry(at: fetchedAt[area] ?? Date(), entrances: list) }
            if entries.count > Self.cacheLimit {
                let keep = entries.sorted { $0.value.at > $1.value.at }.prefix(Self.cacheLimit)
                entries = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
            }
            return try? JSONEncoder().encode(entries)
        }
        if let data { try? data.write(to: cacheFile, options: .atomic) }
    }

    /// For tests and previews.
    func store(_ entrances: [StationEntrance], for leg: Leg, at time: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        let area = Self.areaKey(leg.from.coordinate)
        walks[Self.walkKey(leg)] = area
        areas[area] = entrances
        fetchedAt[area] = time
    }

    func removeAll() {
        lock.lock()
        areas = [:]; walks = [:]; failed = [:]; fetchedAt = [:]; tiles = [:]
        lock.unlock()
        if let cacheFile { try? FileManager.default.removeItem(at: cacheFile) }
    }

    /// For tests: writes what is known to disk now.
    func flush() { saveCache() }

    // MARK: The user's own exit

    /// Exits the user picked, per station and destination ("Always use exit B2" when going home, another
    /// one to work): `preferenceKey` → "<OSM id>|<sign>".
    static let preferredKey = "preferredStationExits"

    /// The station (about 100 m) and where the walk goes (about 1 km): the same exit fits the same trip.
    static func preferenceKey(_ walk: Leg) -> String {
        areaKey(walk.from.coordinate) + ">" + String(format: "%.2f,%.2f", walk.to.coordinate.lat, walk.to.coordinate.lon)
    }

    /// Signed exits of the station this walk leaves, one per sign, in sign order: the ones to choose from.
    func choices(for walk: Leg) -> [StationEntrance] {
        var seen: Set<String> = []
        return (entrances(for: walk) ?? [])
            .filter { e in e.label.map { seen.insert($0).inserted } ?? false }
            .sorted { ($0.label ?? "").localizedStandardCompare($1.label ?? "") == .orderedAscending }
    }

    /// The exit the user picked for this walk's station and destination, if it is still there.
    func preferred(for walk: Leg) -> StationEntrance? {
        guard let saved = (defaults.dictionary(forKey: Self.preferredKey) as? [String: String])?[Self.preferenceKey(walk)],
              let entrances = entrances(for: walk) else { return nil }
        let parts = saved.split(separator: "|", maxSplits: 1).map(String.init)
        if let id = parts.first.flatMap(Int64.init), let e = entrances.first(where: { $0.id == id }) { return e }
        // Same sign, another node (the map was edited).
        guard parts.count == 2 else { return nil }
        return entrances.first { $0.label == parts[1] }
    }

    /// Remembers `entrance` for this walk's station and destination; nil goes back to the automatic choice.
    func setPreferred(_ entrance: StationEntrance?, for walk: Leg) {
        var all = defaults.dictionary(forKey: Self.preferredKey) as? [String: String] ?? [:]
        all[Self.preferenceKey(walk)] = entrance.map { "\($0.id)|\($0.label ?? "")" }
        defaults.set(all, forKey: Self.preferredKey)
        NotificationCenter.default.post(name: Self.preferenceChanged, object: self)
    }

    /// Posted when the user picks an exit: routes and live trips show the new one.
    static let preferenceChanged = Notification.Name("StationExits.preferenceChanged")

    static func query(around p: LatLon) -> String {
        let at = "\(Int(radius)),\(p.lat),\(p.lon)"
        return "[out:json][timeout:10];"
            + "(node(around:\(at))[\"railway\"~\"^(subway_entrance|train_station_entrance)$\"];"
            + "node(around:\(at))[\"public_transport\"=\"entrance\"];);out;"
    }

    // MARK: Publit's own file

    /// Exits of Europe, made once a month from OpenStreetMap (publit-site `tools/exits.py`, ODbL):
    /// `<tile>.json` per 0.25° tile, doors near the edge also in the neighbour tile. Asked first; Overpass only
    /// where no file exists (outside Europe) or it cannot be loaded. Only the tile (about 25 km) is sent.
    static let tileBase = URL(string: "https://publit.eu/exits/v1/")!

    static func tileKey(_ p: LatLon) -> String {
        "\(Int((p.lat * 4).rounded(.down)))_\(Int((p.lon * 4).rounded(.down)))"
    }

    /// Tiles loaded this session (several stations share one).
    private var tiles: [String: [StationEntrance]] = [:]

    private struct TileFile: Decodable {
        struct Door: Decodable {
            let id: Int64
            let lat: Double
            let lon: Double
            let ref: String?
            let name: String?
        }
        let entrances: [Door]
    }

    /// The doors of a tile file, with their signs cleaned like Overpass answers.
    static func parseTile(_ data: Data) throws -> [StationEntrance] {
        try JSONDecoder().decode(TileFile.self, from: data).entrances.compactMap { d in
            let point = LatLon(lat: d.lat, lon: d.lon)
            guard point.isValidCoordinate else { return nil }
            return StationEntrance(id: d.id, ref: d.ref.flatMap(Self.clean), name: d.name.flatMap(Self.cleanName), coordinate: point)
        }
    }

    /// Entrances within `radius` from Publit's file; nil when there is none for this place or it cannot be loaded.
    private func fromTile(around p: LatLon) async -> [StationEntrance]? {
        let key = Self.tileKey(p)
        var all = lock.withLock { tiles[key] }
        if all == nil {
            var req = URLRequest(url: Self.tileBase.appendingPathComponent(key + ".json"))
            req.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await session.data(for: req),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let doors = try? Self.parseTile(data) else { return nil }
            lock.withLock { tiles[key] = doors }
            all = doors
        }
        return all?.filter { $0.coordinate.distance(to: p) <= Self.radius }
    }

    // MARK: Overpass (outside Europe, or when publit.eu cannot be reached)

    /// Publit's file first. Then each Overpass server once, then the main one again after a short wait: it is
    /// often only busy for a moment (429, 504), and the other public servers are down for days at times (seen
    /// 04.12.2026 and still 15.12.2026: both answered "200" with an error page).
    private func request(around p: LatLon) async throws -> [StationEntrance] {
        if let found = await fromTile(around: p) { return found }
        var last: Error = URLError(.badServerResponse)
        for url in Self.endpoints {
            do { return try await request(url, around: p) } catch { last = error }
        }
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        do { return try await request(Self.endpoints[0], around: p) } catch { last = error }
        throw last
    }

    private func request(_ url: URL, around p: LatLon) async throws -> [StationEntrance] {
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
    }

    private struct Response: Decodable {
        struct Element: Decodable {
            let id: Int64
            let lat: Double?
            let lon: Double?
            let tags: [String: String]?
        }
        let elements: [Element]
    }

    static func parse(_ data: Data) throws -> [StationEntrance] {
        let r = try JSONDecoder().decode(Response.self, from: data)
        return r.elements.compactMap { e in
            guard let lat = e.lat, let lon = e.lon else { return nil }
            let point = LatLon(lat: lat, lon: lon)
            guard point.isValidCoordinate else { return nil }
            let tags = e.tags ?? [:]
            // A closed or staff-only door is no way out.
            if tags["access"] == "private" || tags["access"] == "no" || tags["entrance"] == "emergency" { return nil }
            return StationEntrance(id: e.id, ref: (tags["ref"] ?? tags["local_ref"]).flatMap(Self.clean),
                                   name: tags["name"].flatMap(Self.cleanName), coordinate: point)
        }
    }

    /// Names of exits as on the sign, without the word "exit" ("Ausgang Nord" → "Nord"), so they
    /// read in "Take exit …". Long names are descriptions, not signs.
    static func cleanName(_ name: String) -> String? {
        var s = name.trimmingCharacters(in: .whitespaces)
        for word in ["Ausgang", "Eingang", "Zugang", "Exit", "Entrance", "Uscita", "Sortie", "Salida", "Wyjście", "Výstup"] {
            if s.count > word.count + 1, s.lowercased().hasPrefix(word.lowercased() + " ") {
                s = String(s.dropFirst(word.count + 1)).trimmingCharacters(in: .whitespaces)
            } else if let r = s.range(of: " " + word + " ", options: .caseInsensitive), r.upperBound < s.endIndex {
                // "Stephansplatz, Ausgang Graben" or "Karlsplatz – Ausgang 3": the station's name is not the sign.
                s = String(s[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            }
        }
        guard !s.isEmpty, s.count <= 24, !s.contains(";") else { return nil }
        return s
    }

    /// Exit numbers are short ("A", "B2", "12", "A1-A2"); longer refs are internal codes, not signs.
    static func clean(_ ref: String) -> String? {
        let s = ref.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, s.count <= 6, !s.contains(";") else { return nil }
        return s
    }

    // MARK: Choosing

    /// The entrance the walk goes out by: one the route passes through, else the nearest to where it
    /// reaches the street, else the first one along the way. `exit` is where the walk reaches the street.
    /// Among equally good doors a signed one (number or name) wins.
    static func pick(_ entrances: [StationEntrance], path: [LatLon], exit: (point: LatLon, along: Double)?,
                     nodes: Set<Int64>) -> StationEntrance? {
        guard !entrances.isEmpty else { return nil }
        // Signed doors first: `min` keeps the first of equals.
        let entrances = entrances.filter { $0.label != nil } + entrances.filter { $0.label == nil }
        func along(_ e: StationEntrance) -> (along: Double, offset: Double)? { PathGeometry.locate(e.coordinate, on: path) }
        let limit = exit.map { $0.along + nearExit } ?? .infinity
        let passed = entrances.filter { nodes.contains($0.id) }
        if let first = passed.min(by: { (along($0)?.along ?? 0) < (along($1)?.along ?? 0) }) { return first }
        if let exit, let near = entrances.min(by: { $0.coordinate.distance(to: exit.point) < $1.coordinate.distance(to: exit.point) }),
           near.coordinate.distance(to: exit.point) <= nearExit {
            return near
        }
        if let onTheWay = entrances.compactMap({ e in along(e).flatMap { $0.offset <= nearPath && $0.along <= limit ? (e, $0.along) : nil } })
            .min(by: { $0.1 < $1.1 })?.0 {
            return onTheWay
        }
        // No door on the way (the walk's path is rough or starts beside the station): the signed door least out
        // of the way towards where the walk heads, so the number still shows.
        guard let start = path.first, let ahead = PathGeometry.point(at: min(PathGeometry.length(path), headingAhead), on: path),
              start.distance(to: ahead) > nearExit else { return nil }
        let straight = start.distance(to: ahead)
        func detour(_ e: StationEntrance) -> Double { start.distance(to: e.coordinate) + e.coordinate.distance(to: ahead) - straight }
        return entrances.filter { $0.label != nil && detour($0) <= maxDetour }.min { detour($0) < detour($1) }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The timetable of an area (a country) as one file on the phone (docs/offline-timetables.md), written by
/// `tools/offline/build_packs.py`. The file stays on disk and is mapped into memory: opening it costs next to
/// nothing, and iOS keeps only the parts in use.
final class OfflinePack: @unchecked Sendable {
    enum Failure: Error { case damaged, newerFormat }

    /// What the file says about itself; the catalogue on the server carries the same fields.
    struct Info: Codable, Hashable, Sendable {
        let id: String
        let country: String
        let name: String
        let timezone: String
        /// First service day packed ("2026-12-20") and how many follow.
        let firstDay: String
        let days: Int
        /// The last day anything runs.
        let validUntil: String
        let built: String
        let stops: Int
        let lines: Int
        let trips: Int
        /// Who the timetable is from, with the licence, to name in the app.
        let sources: [String]
        /// Larger operators are missing: their timetable may not be passed on.
        var partial: Bool? = nil
        /// South, west, north, east.
        let box: [Double]

        func covers(_ p: LatLon, margin: Double = 0.1) -> Bool {
            box.count == 4 && p.lat >= box[0] - margin && p.lon >= box[1] - margin && p.lat <= box[2] + margin && p.lon <= box[3] + margin
        }
    }

    /// One column of the file.
    struct Column<T>: @unchecked Sendable {
        let base: UnsafePointer<T>
        let count: Int
        subscript(_ i: Int) -> T { base[i] }
    }

    static let version: UInt32 = 1
    static let modes = ["WALK", "TRAM", "SUBWAY", "RAIL", "BUS", "FERRY", "CABLE_CAR", "AERIAL_LIFT", "FUNICULAR", "HIGHSPEED_RAIL",
                        "LONG_DISTANCE", "NIGHT_RAIL", "REGIONAL_RAIL", "SUBURBAN", "COACH", "AIRPLANE", "OTHER"]
    static let none: UInt32 = 0xFFFF_FFFF
    /// Seconds per step of the running times.
    static let unit: Int32 = 10

    let info: Info
    let timeZone: TimeZone
    /// Keeps the mapped bytes alive.
    private let data: NSData

    let stopLat, stopLon: Column<Int32>
    let stopName, stopPlatform, stopId, stopParent: Column<UInt32>
    let routeShort, routeLong, routeColor, routeTextColor, routeAgency: Column<UInt32>
    let routeMode: Column<UInt8>
    let patternRoute, patternHeadsign, patternStops, patternTrips, callStop: Column<UInt32>
    let callFlags: Column<UInt8>
    let tripStart: Column<Int32>
    let tripProfile, tripService, tripName: Column<UInt32>
    let profiles: Column<UInt16>
    let serviceBits: Column<UInt8>
    let serviceBytes: Int
    let stopCalls, atPattern: Column<UInt32>
    let atPosition: Column<UInt16>
    let transferStart, transferStop: Column<UInt32>
    let transferMetres: Column<UInt16>
    /// Search results: stops of one name near each other, sorted by the folded name (`fold`).
    let placeName, placeStop, placeCalls: Column<UInt32>
    private let text: Column<UInt8>
    private let textStart: Column<UInt32>

    var stopCount: Int { stopLat.count }
    var patternCount: Int { patternRoute.count }

    convenience init(url: URL) throws {
        try self.init(data: NSData(contentsOf: url, options: .mappedIfSafe))
    }

    init(data: NSData) throws {
        let size = data.length, base = data.bytes
        guard size >= 16, memcmp(base, "PUBLITOT", 8) == 0 else { throw Failure.damaged }
        guard base.loadUnaligned(fromByteOffset: 8, as: UInt32.self) == Self.version else { throw Failure.newerFormat }
        let count = Int(base.loadUnaligned(fromByteOffset: 12, as: UInt32.self))
        guard count < 200, 16 + 12 * count <= size else { throw Failure.damaged }
        var sections: [UInt32: (offset: Int, bytes: Int)] = [:]
        for i in 0..<count {
            let at = 16 + 12 * i
            let offset = Int(base.loadUnaligned(fromByteOffset: at + 4, as: UInt32.self))
            let bytes = Int(base.loadUnaligned(fromByteOffset: at + 8, as: UInt32.self))
            guard offset % 8 == 0, offset + bytes <= size else { throw Failure.damaged }
            sections[base.loadUnaligned(fromByteOffset: at, as: UInt32.self)] = (offset, bytes)
        }
        func column<T>(_ id: UInt32, _ type: T.Type) throws -> Column<T> {
            guard let s = sections[id], s.bytes % MemoryLayout<T>.stride == 0 else { throw Failure.damaged }
            return Column(base: (base + s.offset).assumingMemoryBound(to: T.self), count: s.bytes / MemoryLayout<T>.stride)
        }
        self.data = data
        guard let meta = sections[1] else { throw Failure.damaged }
        info = try JSONDecoder().decode(Info.self, from: Data(bytes: base + meta.offset, count: meta.bytes))
        guard let tz = TimeZone(identifier: info.timezone), info.days > 0 else { throw Failure.damaged }
        timeZone = tz
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz
        local = calendar
        let first = info.firstDay.split(separator: "-").compactMap { Int($0) }
        let last = info.validUntil.split(separator: "-").compactMap { Int($0) }
        guard first.count == 3, last.count == 3,
              let a = Self.gregorian.date(from: DateComponents(year: first[0], month: first[1], day: first[2])),
              let b = Self.gregorian.date(from: DateComponents(year: last[0], month: last[1], day: last[2])) else { throw Failure.damaged }
        firstDate = (first[0], first[1], first[2])
        firstUTC = a
        lastServiceDay = min(info.days - 1, Int((b.timeIntervalSince(a) / 86_400).rounded()))
        text = try column(2, UInt8.self); textStart = try column(3, UInt32.self)
        stopLat = try column(10, Int32.self); stopLon = try column(11, Int32.self)
        stopName = try column(12, UInt32.self); stopPlatform = try column(13, UInt32.self)
        stopId = try column(14, UInt32.self); stopParent = try column(15, UInt32.self)
        routeShort = try column(20, UInt32.self); routeLong = try column(21, UInt32.self)
        routeMode = try column(22, UInt8.self)
        routeColor = try column(23, UInt32.self); routeTextColor = try column(24, UInt32.self)
        routeAgency = try column(25, UInt32.self)
        patternRoute = try column(30, UInt32.self); patternHeadsign = try column(31, UInt32.self)
        patternStops = try column(32, UInt32.self); patternTrips = try column(33, UInt32.self)
        callStop = try column(34, UInt32.self); callFlags = try column(35, UInt8.self)
        tripStart = try column(40, Int32.self); tripProfile = try column(41, UInt32.self)
        tripService = try column(42, UInt32.self); tripName = try column(43, UInt32.self)
        profiles = try column(44, UInt16.self)
        serviceBits = try column(50, UInt8.self)
        serviceBytes = (info.days + 7) / 8
        stopCalls = try column(60, UInt32.self); atPattern = try column(61, UInt32.self); atPosition = try column(62, UInt16.self)
        transferStart = try column(70, UInt32.self); transferStop = try column(71, UInt32.self); transferMetres = try column(72, UInt16.self)
        placeName = try column(80, UInt32.self); placeStop = try column(81, UInt32.self); placeCalls = try column(82, UInt32.self)
        // The columns belong together: a file that passed its checksum always fits, a cut one must not crash later.
        let n = stopLat.count, trips = tripStart.count
        guard stopLon.count == n, stopName.count == n, stopPlatform.count == n, stopId.count == n, stopParent.count == n,
              stopCalls.count == n + 1, transferStart.count == n + 1, transferStop.count == transferMetres.count,
              atPattern.count == atPosition.count, atPattern.count == callStop.count, callFlags.count == callStop.count,
              patternHeadsign.count == patternRoute.count, patternStops.count == patternRoute.count + 1,
              patternTrips.count == patternRoute.count + 1, Int(patternStops[patternRoute.count]) == callStop.count,
              Int(patternTrips[patternRoute.count]) == trips, tripProfile.count == trips, tripService.count == trips, tripName.count == trips,
              placeStop.count == placeName.count, placeCalls.count == placeName.count,
              routeLong.count == routeShort.count, routeMode.count == routeShort.count, routeColor.count == routeShort.count,
              routeTextColor.count == routeShort.count, routeAgency.count == routeShort.count, textStart.count > 0,
              Int(textStart[textStart.count - 1]) == text.count else { throw Failure.damaged }
    }

    /// Looks at every number that points somewhere else in the file. Reading does not check them again, so a file goes
    /// through this once, before it is installed.
    func check() throws {
        /// Each entry begins where the one before ends, the last one at the end of what they cut into pieces.
        func cuts(_ c: Column<UInt32>, _ count: Int) -> Bool {
            guard c.count > 0, c[0] == 0, Int(c[c.count - 1]) == count else { return false }
            for i in 1..<max(1, c.count) where c[i - 1] > c[i] { return false }
            return true
        }
        func below(_ c: Column<UInt32>, _ limit: Int) -> Bool {
            for i in 0..<c.count where Int(c[i]) >= limit { return false }
            return true
        }
        guard cuts(textStart, text.count), cuts(patternStops, callStop.count), cuts(patternTrips, tripStart.count),
              cuts(stopCalls, atPattern.count), cuts(transferStart, transferStop.count),
              below(patternRoute, routeShort.count), below(callStop, stopCount), below(atPattern, patternCount),
              below(transferStop, stopCount), below(placeStop, stopCount), below(tripService, serviceBits.count / serviceBytes)
        else { throw Failure.damaged }
        for i in 0..<routeMode.count where Int(routeMode[i]) >= Self.modes.count { throw Failure.damaged }
        for i in 0..<atPattern.count {
            let p = Int(atPattern[i])
            if UInt32(atPosition[i]) >= patternStops[p + 1] - patternStops[p] { throw Failure.damaged }
        }
        for p in 0..<patternCount {
            let calls = Int(patternStops[p + 1] - patternStops[p])
            for t in Int(patternTrips[p])..<Int(patternTrips[p + 1]) where Int(tripProfile[t]) + 2 * calls > profiles.count { throw Failure.damaged }
        }
    }

    func string(_ i: UInt32) -> String {
        let i = Int(i)
        guard i > 0, i + 1 < textStart.count else { return "" }
        let a = Int(textStart[i]), b = Int(textStart[i + 1])
        guard a <= b, b <= text.count else { return "" }
        return String(decoding: UnsafeBufferPointer(start: text.base + a, count: b - a), as: UTF8.self)
    }

    /// Empty text is stored as string 0.
    func optional(_ i: UInt32) -> String? { i == 0 ? nil : string(i) }

    func coordinate(_ stop: Int) -> LatLon { LatLon(lat: Double(stopLat[stop]) / 1e6, lon: Double(stopLon[stop]) / 1e6) }

    /// Whether the service runs on the given packed day.
    func runs(service: UInt32, day: Int) -> Bool {
        guard day >= 0, day < info.days else { return false }
        return serviceBits[Int(service) * serviceBytes + (day >> 3)] & (1 << UInt8(day & 7)) != 0
    }

    // MARK: Days

    private static let gregorian: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private let firstDate: (y: Int, m: Int, d: Int)
    private let firstUTC: Date?
    // Calls along the same ride, across rounds and pages, share a service day.
    private var serviceStarts: [Int: Int] = [:]
    private var lastLocalDay: (interval: DateInterval, day: Int)?
    /// Days in the area's own time zone.
    private let local: Calendar

    // Derive the lookback once, on first use. Calls are monotonic within each pattern,
    // so the last trip's last arrival bounds all others. Leave ordinary file opens lazy.
    private let spanLock = NSLock()
    private var cachedSpan: Int?
    var previousServiceDays: Int {
        spanLock.lock()
        defer { spanLock.unlock() }
        if let cachedSpan { return cachedSpan }
        var latest = 0
        for p in 0..<patternCount {
            let t = Int(patternTrips[p + 1]) - 1
            let last = Int(patternStops[p + 1]) - Int(patternStops[p]) - 1
            guard last >= 0, t >= Int(patternTrips[p]), t < tripStart.count else { continue }
            let at = Int(tripProfile[t]) + 2 * last
            guard at < profiles.count else { continue }
            latest = max(latest, Int(tripStart[t]) + Int(profiles[at]) * Int(Self.unit))
        }
        var days = 2
        // At a clock change, a service day can start on the preceding civil date.
        if latest >= 70 * 3600, lastServiceDay >= 0 {
            for d in 0...lastServiceDay {
                let end = Date(timeIntervalSince1970: TimeInterval(start(ofDay: d) + latest))
                days = max(days, day(of: end) - d)
            }
        }
        cachedSpan = days
        return days
    }

    /// The packed day `date` falls on in the area (may lie outside the file).
    func day(of date: Date) -> Int {
        // The forward and reverse searches normally stay on the same local date.
        // Its end is exclusive and can be 23 or 25 hours after its start.
        if let last = lookupLock.withLock({ lastLocalDay }),
           date >= last.interval.start, date < last.interval.end { return last.day }
        let c = local.dateComponents([.year, .month, .day], from: date)
        guard let a = firstUTC,
              let b = Self.gregorian.date(from: DateComponents(year: c.year, month: c.month, day: c.day)) else { return -1 }
        let day = Int((b.timeIntervalSince(a) / 86_400).rounded())
        if let interval = local.dateInterval(of: .day, for: date) {
            lookupLock.withLock { lastLocalDay = (interval, day) }
        }
        return day
    }

    /// When a packed day's times start: noon minus twelve hours, as GTFS counts (right on days with a clock change).
    func start(ofDay day: Int) -> Int {
        if let start = lookupLock.withLock({ serviceStarts[day] }) { return start }
        let noon = local.date(from: DateComponents(year: firstDate.y, month: firstDate.m, day: firstDate.d + day, hour: 12)) ?? .distantPast
        let start = Int(noon.timeIntervalSince1970) - 43_200
        lookupLock.withLock {
            if serviceStarts.count >= 32 { serviceStarts.removeAll(keepingCapacity: true) }
            serviceStarts[day] = start
        }
        return start
    }

    let lastServiceDay: Int

    func covers(day: Int) -> Bool { day >= 0 && day <= lastServiceDay }

    /// The pattern a trip belongs to.
    func pattern(ofTrip trip: Int) -> Int {
        var low = 0, high = patternCount
        while low < high {
            let mid = (low + high) / 2
            if Int(patternTrips[mid + 1]) <= trip { low = mid + 1 } else { high = mid }
        }
        return low
    }

    // MARK: Stops

    // Bound the index to the last few areas of this immutable file. Round outwards to
    // hundredths of a degree so small GPS changes can reuse the same candidate list.
    private struct Window: Equatable {
        let south, north, west, east: Int
        init(_ lat: Int, _ lon: Int, _ dy: Int, _ dx: Int) {
            func floorGrid(_ n: Int) -> Int { (n < 0 ? n - 9999 : n) / 10000 * 10000 }
            south = floorGrid(lat - dy)
            north = -floorGrid(-lat - dy)
            west = floorGrid(lon - dx)
            east = -floorGrid(-lon - dx)
        }
    }
    private let lookupLock = NSLock()
    private var windows: [(Window, [Int32])] = []
    private var platforms: [Data: [Int]] = [:]

    /// Stops within metres of a point, nearest first. Recheck the exact bounds and
    /// distances on every call, including when a stop enters or leaves the walking radius.
    func stops(near p: LatLon, metres: Double) -> [(stop: Int, metres: Double)] {
        let dy = Int(Int32(clamping: Int(metres / 0.111)))
        let dx = Int(Int32(clamping: Int(metres / 0.111 / max(0.05, cos(p.lat * .pi / 180)))))
        let lat = Int(p.lat * 1e6), lon = Int(p.lon * 1e6)
        let box = Window(lat, lon, dy, dx)
        var found: [(Int, Double)] = []
        func consider(_ i: Int) {
            guard abs(Int(stopLat[i]) - lat) <= dy, abs(Int(stopLon[i]) - lon) <= dx else { return }
            let d = coordinate(i).distance(to: p)
            if d <= metres { found.append((i, d)) }
        }
        let cached = lookupLock.withLock { windows.last { $0.0 == box }?.1 }
        if let cached {
            for i in cached { consider(Int(i)) }
        } else {
            var candidates: [Int32] = []
            for i in 0..<stopCount {
                let y = Int(stopLat[i])
                guard y >= box.south, y <= box.north else { continue }
                let x = Int(stopLon[i])
                guard x >= box.west, x <= box.east else { continue }
                if candidates.count <= 2048 { candidates.append(Int32(i)) }
                consider(i)
            }
            // Never reuse a truncated list. Keep the potentially long scan outside the lock.
            if candidates.count <= 2048 {
                lookupLock.withLock {
                    if windows.count == 8 { windows.removeFirst() }
                    windows.append((box, candidates))
                }
            }
        }
        return found.sorted { $0.1 < $1.1 }.map { (stop: $0.0, metres: $0.1) }
    }

    /// The stops with this ID, or the platforms of the station with it.
    func stops(id: String) -> [Int] {
        let key = Data(id.utf8)
        if let hit = lookupLock.withLock({ platforms[key] }) { return hit }
        guard let n = textIndex(of: id) else { return [] }
        let result = (0..<stopCount).filter { stopId[$0] == n || stopParent[$0] == n }
        if key.count <= 512, result.count <= 256 {
            lookupLock.withLock {
                if platforms.count >= 16 { platforms.removeAll(keepingCapacity: true) }
                platforms[key] = result
            }
        }
        return result
    }

    /// Where a text stands in the table (stop IDs are looked up rarely: a walk through the bytes is quick enough).
    private func textIndex(of s: String) -> UInt32? {
        let wanted = Array(s.utf8)
        guard !wanted.isEmpty else { return nil }
        return wanted.withUnsafeBufferPointer { w in
            for i in 1..<max(1, textStart.count - 1) {
                let a = Int(textStart[i])
                if Int(textStart[i + 1]) - a == w.count, memcmp(text.base + a, w.baseAddress!, w.count) == 0 { return UInt32(i) }
            }
            return nil
        }
    }

    // MARK: Search by name

    /// Letters that do not come apart into a base letter and an accent.
    private static let special: [Character: String] = ["ß": "ss", "ł": "l", "ø": "o", "đ": "d", "ð": "d", "æ": "ae", "œ": "oe", "ı": "i", "þ": "th"]

    /// A name as it is searched: lower case, without accents, only letters and digits, "straße" as "str".
    /// The names in the file went through the same (`fold` in tools/offline/build_packs.py).
    static func fold(_ s: String) -> String {
        var plain = ""
        for c in s.lowercased() { plain += special[c] ?? String(c) }
        var out = String.UnicodeScalarView()
        for u in plain.decomposedStringWithCanonicalMapping.unicodeScalars where u.properties.generalCategory != .nonspacingMark {
            out.append(u.properties.isAlphabetic || u.properties.numericType != nil ? u : " ")
        }
        return String(out).split(separator: " ").map { $0.hasSuffix("strasse") ? String($0.dropLast(4)) : String($0) }.joined(separator: " ")
    }

    /// Places whose name has every word typed at the start of one of its words, the best first: names starting
    /// with the text, then busy and near ones.
    func places(named query: String, near: LatLon?, limit: Int) -> [(place: Int, score: Double)] {
        let folded = Self.fold(query)
        let words = folded.split(separator: " ").map { Array($0.utf8) }
        guard !words.isEmpty else { return [] }
        let whole = Array(folded.utf8)
        var found: [(place: Int, score: Double)] = []
        for i in 0..<placeName.count {
            let n = Int(placeName[i])
            guard n + 1 < textStart.count else { continue }
            let name = UnsafeBufferPointer(start: text.base + Int(textStart[n]), count: Int(textStart[n + 1] - textStart[n]))
            guard words.allSatisfy({ Self.hasWord(name, startingWith: $0) }) else { continue }
            var score = log10(Double(placeCalls[i]) + 1)
            if name.starts(with: whole) { score += name.count == whole.count ? 3 : 1 }
            if let near {
                let d = coordinate(Int(placeStop[i])).distance(to: near)
                score += 3 / (1 + d / 20_000)
            }
            found.append((i, score))
        }
        return Array(found.sorted { ($1.score, $0.place) < ($0.score, $1.place) }.prefix(limit))
    }

    private static func hasWord(_ name: UnsafeBufferPointer<UInt8>, startingWith word: [UInt8]) -> Bool {
        var i = 0
        while i + word.count <= name.count {
            if i == 0 || name[i - 1] == 32 {
                var k = 0
                while k < word.count, name[i + k] == word[k] { k += 1 }
                if k == word.count { return true }
            }
            i += 1
        }
        return false
    }
}

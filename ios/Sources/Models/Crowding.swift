// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Expected or live crowding of a ride, from the open sources that publish it (wish #37, issue #315).
/// Every source ends in the same `Info`, shown by `CrowdingRow` (one building block for all of them):
///
/// - Day files on publit.eu, one small file per operating day (`<path>/data/<day>.txt.gz`), made each night
///   by publit-site from open forecasts:
///   - NS (the Netherlands), with vehicle type and coaches: NS' forecast in the open NDOV data (CC0),
///     tools/ns_bezetting.py, path `ns`;
///   - Swiss railways (SBB, BLS, SOB, zb, Thurbo), 2nd class: the Occupancy Forecast of
///     opentransportdata.swiss (open use, name the source), tools/ch_belegung.py, path `ch`.
///   Format:
///
///       D|<operating day>|<source day>
///       S|<station code>|<lat>|<lon>
///       T|<train number>|<first station>|<to>,<occupancy>[,<vehicle type>,<coaches>]|...
///
///   A ride is matched by its train number and the stations nearest to where it is boarded and left.
/// - Live, Norway: Entur's journey planner (open, NLOD, no key; only the `ET-Client-Name` header) gives the
///   occupancy the vehicles report, per stop, for rides in Transitous' Entur feed. Asked only around the
///   time of the ride, since there is no forecast.
///
/// The Android app (`Crowding.kt`) reads the same sources the same way.
enum Crowding {
    /// Scale of the day files (NS' scale): 2 many seats free, 3 few seats free, 4 standing room only,
    /// 5 full (0 = no forecast).
    enum Level: Int, Comparable, Sendable {
        case many = 2, few = 3, standing = 4, full = 5
        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    /// Who says it; also decides the small line under the level.
    enum Source: String, Sendable {
        case ns, switzerland, entur
    }

    struct Section: Equatable, Sendable {
        let to: String
        let level: Level?
        /// "VIRM", "SNG" …; nil when the source does not know.
        let vehicle: String?
        let coaches: Int
    }

    struct Train: Equatable, Sendable {
        let first: String
        let sections: [Section]
        var stations: [String] { [first] + sections.map(\.to) }
    }

    /// What to show for one ride.
    struct Info: Equatable, Sendable {
        /// The busiest part of the ride.
        let level: Level
        let vehicle: String?
        /// At boarding; 0 when unknown.
        let coaches: Int
        /// The train is made shorter or longer on the way.
        let lengthChanges: Bool
        var source: Source = .ns
    }

    /// A source of day files on publit.eu and the rides it covers.
    struct DayProvider: Sendable {
        let source: Source
        /// Folder on publit.eu and in the cache: "ns", "ch".
        let path: String
        /// For the operating day when the trip ID does not carry it.
        let timeZone: String
        let covers: @Sendable (Leg) -> Bool
    }

    static let dayProviders: [DayProvider] = [
        DayProvider(source: .ns, path: "ns", timeZone: "Europe/Amsterdam") {
            ($0.agencyName ?? "").uppercased() == "NS"
        },
        DayProvider(source: .switzerland, path: "ch", timeZone: "Europe/Zurich") { isSwissTrain($0) },
    ]

    /// Swiss trains: Transitous' feed from opentransportdata.swiss ("…_ch-opentransportdataswiss26_…"),
    /// trains only (the forecast has no buses or trams).
    static func isSwissTrain(_ leg: Leg) -> Bool {
        guard let id = leg.tripId, id.contains("_ch-opentransportdataswiss") else { return false }
        switch ModeGroup.of(leg.mode) {
        case .train, .suburban: return true
        default: return false
        }
    }

    /// The day file source for this ride, if it is a train with a plain number ("3024") that one covers.
    static func dayProvider(for leg: Leg) -> DayProvider? {
        guard plainNumber(leg) != nil else { return nil }
        return dayProviders.first { $0.covers(leg) }
    }

    /// A covered train's number ("3024").
    static func trainNumber(_ leg: Leg) -> Int? {
        dayProvider(for: leg) == nil ? nil : plainNumber(leg)
    }

    private static func plainNumber(_ leg: Leg) -> Int? {
        guard leg.isTransit, let n = leg.tripShortName?.trimmingCharacters(in: .whitespaces), !n.isEmpty,
              n.allSatisfy(\.isNumber) else { return nil }
        return Int(n)
    }

    /// The operating day of the ride: the trip ID starts with it ("20261203_08:13_…"), else the
    /// scheduled departure in the provider's time zone.
    static func operatingDay(_ leg: Leg, timeZone: String = "Europe/Amsterdam") -> String {
        if let d = tripIdDay(leg.tripId) { return d }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: timeZone) ?? .current
        let c = cal.dateComponents([.year, .month, .day], from: leg.scheduledStartTime)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func tripIdDay(_ tripId: String?) -> String? {
        guard let id = tripId, id.count > 9, id.dropFirst(8).first == "_" else { return nil }
        let d = id.prefix(8)
        guard d.allSatisfy(\.isNumber) else { return nil }
        return "\(d.prefix(4))-\(d.dropFirst(4).prefix(2))-\(d.suffix(2))"
    }

    /// Indices of the points nearest to boarding and to getting off (each within `radius`, getting off
    /// after boarding). nil if either is missing.
    static func span(_ points: [LatLon?], from: LatLon, to: LatLon, radius: Double = 1500) -> (Int, Int)? {
        func nearest(_ p: LatLon, after: Int) -> Int? {
            var best: (Int, Double)?
            for i in points.indices where i > after {
                guard let s = points[i] else { continue }
                let d = s.distance(to: p)
                if d <= radius, d < (best?.1 ?? .infinity) { best = (i, d) }
            }
            return best?.0
        }
        guard let i = nearest(from, after: -1), let j = nearest(to, after: i) else { return nil }
        return (i, j)
    }

    struct Day: Sendable {
        let date: String
        let stations: [String: LatLon]
        let trains: [Int: Train]

        init(text: String) {
            var date = "", stations: [String: LatLon] = [:], trains: [Int: Train] = [:]
            for line in text.split(separator: "\n") {
                let f = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                switch f.first {
                case "D": if f.count > 1 { date = f[1] }
                case "S":
                    if f.count >= 4, let lat = Double(f[2]), let lon = Double(f[3]) { stations[f[1]] = LatLon(lat: lat, lon: lon) }
                case "T":
                    guard f.count >= 4, let number = Int(f[1]) else { continue }
                    var vehicle: String?, coaches = 0, sections: [Section] = []
                    for part in f[3...] {
                        let p = part.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                        guard p.count >= 2 else { continue }
                        if p.count >= 4 {
                            vehicle = p[2] == "?" ? nil : p[2]
                            coaches = Int(p[3]) ?? 0
                        }
                        sections.append(Section(to: p[0], level: Int(p[1]).flatMap(Level.init(rawValue:)),
                                                vehicle: vehicle, coaches: coaches))
                    }
                    if !sections.isEmpty { trains[number] = Train(first: f[2], sections: sections) }
                default: continue
                }
            }
            self.date = date
            self.stations = stations
            self.trains = trains
        }

        var isEmpty: Bool { trains.isEmpty }

        /// The ride's share of the train: from the station nearest to boarding to the one nearest to
        /// getting off (each within `radius`). nil if the train or a station is not found.
        func info(train number: Int, from: LatLon, to: LatLon, radius: Double = 1500,
                  source: Source = .ns) -> Info? {
            guard let train = trains[number],
                  let s = Crowding.span(train.stations.map { stations[$0] }, from: from, to: to, radius: radius)
            else { return nil }
            let part = Array(train.sections[s.0..<s.1])
            guard let level = part.compactMap(\.level).max() else { return nil }
            let start = part[0]
            let changes = Set(part.map(\.coaches)).count > 1
            return Info(level: level, vehicle: start.vehicle, coaches: start.coaches, lengthChanges: changes,
                        source: source)
        }
    }

    /// Live occupancy in Norway from Entur's journey planner (GraphQL, open data under NLOD).
    enum Entur {
        static let endpoint = URL(string: "https://api.entur.io/journey-planner/v3/graphql")!
        /// Entur asks every client to name itself ("<company>-<application>"); no key.
        static let clientName = "publit-app"

        /// The ServiceJourney ID and operating day of a ride in Transitous' Entur feed
        /// ("20261206_15:18_no-Entur_RUT:ServiceJourney:10c8…").
        static func journey(_ leg: Leg) -> (id: String, day: String)? {
            guard leg.isTransit, let tripId = leg.tripId, let day = Crowding.tripIdDay(tripId),
                  let r = tripId.range(of: "_no-Entur_") else { return nil }
            let id = String(tripId[r.upperBound...])
            guard id.contains(":ServiceJourney:") else { return nil }
            return (id, day)
        }

        /// Entur only knows what the vehicles report now: ask from 30 minutes before the ride until it ends.
        static func isLiveWindow(_ leg: Leg, now: Date) -> Bool {
            now >= leg.startTime.addingTimeInterval(-30 * 60) && now <= leg.endTime.addingTimeInterval(5 * 60)
        }

        static func requestBody(id: String, day: String) -> Data {
            let query = "query($id: String!, $date: Date) { serviceJourney(id: $id) { estimatedCalls(date: $date) "
                + "{ quay { latitude longitude } occupancyStatus } } }"
            let body: [String: Any] = ["query": query, "variables": ["id": id, "date": day]]
            return (try? JSONSerialization.data(withJSONObject: body)) ?? Data()
        }

        struct Call: Equatable, Sendable {
            let position: LatLon?
            let level: Level?
        }

        static func level(_ status: String?) -> Level? {
            switch status {
            case "empty", "manySeatsAvailable": return .many
            case "fewSeatsAvailable": return .few
            case "standingRoomOnly": return .standing
            case "crushedStandingRoomOnly", "full", "notAcceptingPassengers": return .full
            default: return nil
            }
        }

        static func calls(_ data: Data) -> [Call]? {
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let sj = (root["data"] as? [String: Any])?["serviceJourney"] as? [String: Any],
                  let list = sj["estimatedCalls"] as? [[String: Any]] else { return nil }
            return list.map { c in
                let q = c["quay"] as? [String: Any]
                let pos: LatLon? = {
                    guard let lat = q?["latitude"] as? Double, let lon = q?["longitude"] as? Double else { return nil }
                    return LatLon(lat: lat, lon: lon)
                }()
                return Call(position: pos, level: level(c["occupancyStatus"] as? String))
            }
        }

        /// The busiest reported departure between boarding and getting off.
        static func info(_ calls: [Call], from: LatLon, to: LatLon) -> Info? {
            guard let s = Crowding.span(calls.map(\.position), from: from, to: to),
                  let level = calls[s.0..<s.1].compactMap(\.level).max() else { return nil }
            return Info(level: level, vehicle: nil, coaches: 0, lengthChanges: false, source: .entur)
        }
    }
}

/// Keeps the day files and the last live answers. A day file is downloaded once in six hours at most
/// (the forecasts are updated every night), only for rides a provider covers; a failed download keeps
/// what there was. Live answers are asked again after two minutes at the earliest.
final class CrowdingStore: @unchecked Sendable {
    static let shared = CrowdingStore()
    static func remoteURL(path: String, day: String) -> URL { URL(string: "https://publit.eu/\(path)/data/\(day).txt.gz")! }

    private let lock = NSLock()
    private var days: [String: Crowding.Day] = [:]
    private var checked: [String: Date] = [:]
    private var live: [String: (Date, Crowding.Info?)] = [:]
    private let dir: URL?

    init(cacheDirectory: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first) {
        dir = cacheDirectory?.appendingPathComponent("crowding", isDirectory: true)
    }

    /// Synchronous, so it may be used from async code.
    private func locked<T>(_ body: () -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return body()
    }

    private func file(path: String, date: String) -> URL? {
        dir?.appendingPathComponent(path, isDirectory: true).appendingPathComponent("\(date).txt")
    }

    func day(path: String, date: String) -> Crowding.Day? {
        let key = "\(path)/\(date)"
        lock.lock()
        if let d = days[key] { lock.unlock(); return d }
        lock.unlock()
        guard let url = file(path: path, date: date),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let d = Crowding.Day(text: text)
        guard !d.isEmpty else { return nil }
        lock.lock(); days[key] = d; lock.unlock()
        return d
    }

    @discardableResult
    func install(text: String, path: String = "ns") -> Bool {
        let d = Crowding.Day(text: text)
        guard !d.date.isEmpty, !d.isEmpty else { return false }
        lock.lock(); days["\(path)/\(d.date)"] = d; lock.unlock()
        if let url = file(path: path, date: d.date) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
        return true
    }

    /// What is known now for this ride (no download).
    func info(for leg: Leg) -> Crowding.Info? {
        if let p = Crowding.dayProvider(for: leg), let n = Crowding.trainNumber(leg) {
            let date = Crowding.operatingDay(leg, timeZone: p.timeZone)
            return day(path: p.path, date: date)?.info(train: n, from: leg.from.coordinate, to: leg.to.coordinate,
                                                       source: p.source)
        }
        if let j = Crowding.Entur.journey(leg) {
            lock.lock(); defer { lock.unlock() }
            return live["\(j.day)|\(j.id)|\(leg.from.lat),\(leg.from.lon)|\(leg.to.lat),\(leg.to.lon)"]?.1
        }
        return nil
    }

    /// Whether any source can say something about this ride (no download).
    static func covers(_ leg: Leg) -> Bool {
        Crowding.dayProvider(for: leg) != nil || Crowding.Entur.journey(leg) != nil
    }

    /// Downloads what is due for the ride, then answers.
    func load(for leg: Leg, now: Date = .now) async -> Crowding.Info? {
        if let p = Crowding.dayProvider(for: leg) {
            let date = Crowding.operatingDay(leg, timeZone: p.timeZone)
            let key = "\(p.path)/\(date)"
            let due = locked {
                let due = checked[key].map { now.timeIntervalSince($0) > 6 * 3600 } ?? true
                if due { checked[key] = now }
                return due
            }
            if due {
                var req = URLRequest(url: Self.remoteURL(path: p.path, day: date), timeoutInterval: 20)
                req.setValue("Publit", forHTTPHeaderField: "User-Agent")
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   (resp as? HTTPURLResponse)?.statusCode == 200,
                   let raw = DelayHistory.gunzip(data) ?? (data.first == UInt8(ascii: "D") ? data : nil),
                   let text = String(data: raw, encoding: .utf8) {
                    install(text: text, path: p.path)
                }
            }
            return info(for: leg)
        }
        if let j = Crowding.Entur.journey(leg) {
            guard Crowding.Entur.isLiveWindow(leg, now: now) else { return info(for: leg) }
            let key = "\(j.day)|\(j.id)|\(leg.from.lat),\(leg.from.lon)|\(leg.to.lat),\(leg.to.lon)"
            let fresh = locked { live[key].map { now.timeIntervalSince($0.0) < 120 } ?? false }
            if fresh { return info(for: leg) }
            var req = URLRequest(url: Crowding.Entur.endpoint, timeoutInterval: 15)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(Crowding.Entur.clientName, forHTTPHeaderField: "ET-Client-Name")
            req.httpBody = Crowding.Entur.requestBody(id: j.id, day: j.day)
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let calls = Crowding.Entur.calls(data) {
                let answer = Crowding.Entur.info(calls, from: leg.from.coordinate, to: leg.to.coordinate)
                locked { live[key] = (now, answer) }
            }
            return info(for: leg)
        }
        return nil
    }
}

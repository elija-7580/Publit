// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Expected crowding and train length of NS trains (the Netherlands), from NS' own forecast in the
/// open NDOV data (CC0). publit.eu turns it into one small file per day (`ns/data/<day>.txt.gz`,
/// tools/ns_bezetting.py in publit-site); format:
///
///     D|<operating day>|<source day>
///     S|<station code>|<lat>|<lon>
///     T|<train number>|<first station>|<to>,<occupancy>[,<vehicle type>,<coaches>]|...
///
/// A ride is matched by its train number and the stations nearest to where it is boarded and left.
/// The Android app (`NsCrowding.kt`) reads the same file the same way.
enum NSCrowding {
    /// NS' scale: 2 many seats free, 3 few seats free, 4 standing room only, 5 full (0 = no forecast).
    enum Level: Int, Comparable, Sendable {
        case many = 2, few = 3, standing = 4, full = 5
        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    struct Section: Equatable, Sendable {
        let to: String
        let level: Level?
        /// "VIRM", "SNG" …; nil when NS does not know.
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
        func info(train number: Int, from: LatLon, to: LatLon, radius: Double = 1500) -> Info? {
            guard let train = trains[number] else { return nil }
            let codes = train.stations
            func nearest(_ p: LatLon, after: Int) -> Int? {
                var best: (Int, Double)?
                for i in codes.indices where i > after {
                    guard let s = stations[codes[i]] else { continue }
                    let d = s.distance(to: p)
                    if d <= radius, d < (best?.1 ?? .infinity) { best = (i, d) }
                }
                return best?.0
            }
            guard let i = nearest(from, after: -1), let j = nearest(to, after: i) else { return nil }
            let part = Array(train.sections[i..<j])
            guard let level = part.compactMap(\.level).max() else { return nil }
            let start = part[0]
            let changes = Set(part.map(\.coaches)).count > 1
            return Info(level: level, vehicle: start.vehicle, coaches: start.coaches, lengthChanges: changes)
        }
    }

    /// Only NS trains with a plain train number ("3024").
    static func trainNumber(_ leg: Leg) -> Int? {
        guard leg.isTransit, (leg.agencyName ?? "").uppercased() == "NS",
              let n = leg.tripShortName?.trimmingCharacters(in: .whitespaces), !n.isEmpty,
              n.allSatisfy(\.isNumber) else { return nil }
        return Int(n)
    }

    /// The operating day of the ride: the trip ID starts with it ("20261203_08:13_…"), else the
    /// scheduled departure in Amsterdam.
    static func operatingDay(_ leg: Leg) -> String {
        if let id = leg.tripId, id.count > 9, id.dropFirst(8).first == "_" {
            let d = id.prefix(8)
            if d.allSatisfy(\.isNumber) { return "\(d.prefix(4))-\(d.dropFirst(4).prefix(2))-\(d.suffix(2))" }
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Amsterdam") ?? .current
        let c = cal.dateComponents([.year, .month, .day], from: leg.scheduledStartTime)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// Keeps the day files. A day is downloaded once in six hours at most (NS updates its forecast every
/// night), only for rides of NS trains; a failed download keeps what there was.
final class NSCrowdingStore: @unchecked Sendable {
    static let shared = NSCrowdingStore()
    static func remoteURL(_ day: String) -> URL { URL(string: "https://publit.eu/ns/data/\(day).txt.gz")! }

    private let lock = NSLock()
    private var days: [String: NSCrowding.Day] = [:]
    private var checked: [String: Date] = [:]
    private let dir: URL?

    init(cacheDirectory: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first) {
        dir = cacheDirectory?.appendingPathComponent("ns-crowding", isDirectory: true)
        if let dir { try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    }

    func day(_ date: String) -> NSCrowding.Day? {
        lock.lock()
        if let d = days[date] { lock.unlock(); return d }
        lock.unlock()
        guard let dir, let text = try? String(contentsOf: dir.appendingPathComponent("\(date).txt"), encoding: .utf8) else { return nil }
        let d = NSCrowding.Day(text: text)
        guard !d.isEmpty else { return nil }
        lock.lock(); days[date] = d; lock.unlock()
        return d
    }

    @discardableResult
    func install(text: String) -> Bool {
        let d = NSCrowding.Day(text: text)
        guard !d.date.isEmpty, !d.isEmpty else { return false }
        lock.lock(); days[d.date] = d; lock.unlock()
        if let dir { try? text.write(to: dir.appendingPathComponent("\(d.date).txt"), atomically: true, encoding: .utf8) }
        return true
    }

    /// What is known now for this ride (no download).
    func info(for leg: Leg) -> NSCrowding.Info? {
        guard let n = NSCrowding.trainNumber(leg), let d = day(NSCrowding.operatingDay(leg)) else { return nil }
        return d.info(train: n, from: leg.from.coordinate, to: leg.to.coordinate)
    }

    /// Downloads the ride's day if due, then answers.
    func load(for leg: Leg, now: Date = .now) async -> NSCrowding.Info? {
        guard NSCrowding.trainNumber(leg) != nil else { return nil }
        let date = NSCrowding.operatingDay(leg)
        lock.lock()
        let due = checked[date].map { now.timeIntervalSince($0) > 6 * 3600 } ?? true
        if due { checked[date] = now }
        lock.unlock()
        if due {
            var req = URLRequest(url: Self.remoteURL(date), timeoutInterval: 20)
            req.setValue("Publit", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let raw = DelayHistory.gunzip(data) ?? (data.first == UInt8(ascii: "D") ? data : nil),
               let text = String(data: raw, encoding: .utf8) {
                install(text: text)
            }
        }
        return info(for: leg)
    }
}

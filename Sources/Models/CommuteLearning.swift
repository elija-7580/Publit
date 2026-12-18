// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// Smart Commute (#444) learns your regular trips from the trips you finished (`TravelLog`), on the device only:
/// the same start and destination (within a few hundred metres) on at least four days of the last six weeks,
/// arriving within the same hour, becomes a suggestion "Make this a commute?" with its weekdays and arrival time.
enum CommuteLearning {
    /// Suggestions on or off (Settings); on unless switched off.
    static let enabledKey = "commuteSuggestions"
    static let lookback: TimeInterval = 42 * 24 * 3600
    static let minDays = 4
    /// Arrivals this close together count as the same commute.
    static let spanMinutes = 60
    /// Shorter trips are no commute.
    static let minMeters = 500.0

    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    struct Suggestion: Equatable, Sendable {
        var key: String
        var from: TravelLog.End
        var to: TravelLog.End
        var commute: Commute
        /// Trips that make the pattern.
        var trips: Int
    }

    /// A ~300 m square for grouping ends (latitude 1/400°, longitude 1/250°, about square in Central Europe).
    static func cell(_ lat: Double, _ lon: Double) -> String {
        "\(Int((lat * 400).rounded())),\(Int((lon * 250).rounded()))"
    }

    static func key(from: LatLon, to: LatLon) -> String {
        cell(from.lat, from.lon) + ">" + cell(to.lat, to.lon)
    }

    /// The strongest regular trip not in `skip` (keys of dismissed suggestions and of commutes already set up).
    static func suggest(_ log: [TravelLog.Entry], skip: Set<String>, now: Date, calendar: Calendar = .current) -> Suggestion? {
        let recent = log.filter { e in
            guard let f = e.from, let t = e.to, e.end <= now, now.timeIntervalSince(e.end) <= lookback else { return false }
            return f.coordinate.distance(to: t.coordinate) >= minMeters
        }
        let groups = Dictionary(grouping: recent) { key(from: $0.from!.coordinate, to: $0.to!.coordinate) }
        var found: [Suggestion] = []
        for (k, entries) in groups where !skip.contains(k) {
            guard let cluster = densest(entries, calendar: calendar) else { continue }
            let days = Set(cluster.map { calendar.startOfDay(for: $0.end) })
            guard days.count >= minDays else { continue }
            let weekdays = Set(cluster.map { calendar.component(.weekday, from: $0.end) })
            let shown = weekdays.isSubset(of: Commute.workdays) && weekdays.count >= 3 ? Commute.workdays : weekdays
            let minutes = cluster.map { minuteOfDay($0.end, calendar) }.sorted()
            // Arrive by the usual arrival, rounded up to the next 5 minutes.
            let median = minutes[minutes.count / 2]
            let arriveBy = min(23 * 60 + 55, (median + 4) / 5 * 5)
            let newest = cluster.max { $0.end < $1.end }!
            found.append(Suggestion(key: k, from: named(cluster.compactMap(\.from), newest.from!),
                                    to: named(cluster.compactMap(\.to), newest.to!),
                                    commute: Commute(weekdays: shown, arriveBy: arriveBy), trips: cluster.count))
        }
        return found.max { a, b in a.trips != b.trips ? a.trips < b.trips : a.key > b.key }
    }

    static func minuteOfDay(_ date: Date, _ calendar: Calendar) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// The most trips whose arrivals lie within `spanMinutes` of each other (one per day).
    static func densest(_ entries: [TravelLog.Entry], calendar: Calendar) -> [TravelLog.Entry]? {
        // One trip a day: the same way twice a day (there and back again) would count double.
        var perDay: [Date: TravelLog.Entry] = [:]
        for e in entries.sorted(by: { $0.end < $1.end }) { perDay[calendar.startOfDay(for: e.end)] = perDay[calendar.startOfDay(for: e.end)] ?? e }
        let sorted = perDay.values.sorted { minuteOfDay($0.end, calendar) < minuteOfDay($1.end, calendar) }
        var best: ArraySlice<TravelLog.Entry> = []
        var lo = 0
        for hi in sorted.indices {
            while minuteOfDay(sorted[hi].end, calendar) - minuteOfDay(sorted[lo].end, calendar) > spanMinutes { lo += 1 }
            if hi - lo + 1 > best.count { best = sorted[lo...hi] }
        }
        return best.isEmpty ? nil : Array(best)
    }

    /// The name used most often for one end (the newest end's place).
    private static func named(_ ends: [TravelLog.End], _ newest: TravelLog.End) -> TravelLog.End {
        let counts = Dictionary(grouping: ends.map(\.name).filter { !$0.isEmpty }, by: { $0 }).mapValues(\.count)
        var end = newest
        if let name = counts.max(by: { a, b in a.value != b.value ? a.value < b.value : a.key > b.key })?.key { end.name = name }
        return end
    }
}

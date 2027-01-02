// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// What Nearby leaves out or folds away, kept on the device (and in the user's own iCloud when
/// settings sync is on; a hidden line only keeps its place rounded to about 1 km):
/// stops hidden for good (wish #38), kinds of transport shown less (wish #39) and lines hidden
/// for good (tester feedback 12.12.2026: a citizens' bus that fills the board at home).
/// Routes never use any of it: Plan and "Where to now?" still find every stop and bus.
enum NearbyPrefs {
    static let hiddenKey = "nearbyHiddenStops"
    static let lessKey = "nearbyLessModes"
    static let hiddenLinesKey = "nearbyHiddenLines"
    /// Stops folded to their name (wish 74): the card stays, its departures open with a tap.
    static let foldedKey = "nearbyFoldedStops"
    /// Stops ordered by their next departure instead of by distance (#430).
    static let soonestKey = "nearbySoonestFirst"
    /// Only stops with a departure within so many minutes (one of `withinChoices`); 0 is off.
    static let withinKey = "nearbyWithinMinutes"
    static let withinChoices = [30, 60]
    /// A hidden line stays hidden this far from where it was hidden: the "1" of another city is another line.
    static let lineReach: Double = 30_000

    /// A line taken out of Nearby: its name and kind of transport, and where it was hidden.
    struct HiddenLine: Codable, Hashable, Identifiable, Sendable {
        let id: String
        let name: String
        let lat: Double
        let lon: Double

        var coordinate: LatLon { LatLon(lat: lat, lon: lon) }
    }

    /// A stop taken out of Nearby, with enough to list it in Settings and to find it again.
    struct HiddenStop: Codable, Hashable, Identifiable, Sendable {
        let id: String
        let name: String
        let lat: Double
        let lon: Double
        var stopIds: [String] = []

        init(id: String, name: String, lat: Double, lon: Double, stopIds: [String] = []) {
            self.id = id; self.name = name; self.lat = lat; self.lon = lon; self.stopIds = stopIds
        }

        init(_ group: StopGroup) {
            self.init(id: group.id, name: group.name, lat: group.coordinate.lat, lon: group.coordinate.lon,
                      stopIds: group.stopIds)
        }

        var coordinate: LatLon { LatLon(lat: lat, lon: lon) }
    }

    // MARK: Stored values

    static func folded(_ raw: String) -> Set<String> { Set(raw.split(separator: "\n").map(String.init)) }

    /// Folds the stop, or opens it again; the last 200 stay remembered.
    static func togglingFold(_ id: String, in raw: String) -> String {
        var list = raw.split(separator: "\n").map(String.init)
        if let i = list.firstIndex(of: id) { list.remove(at: i) } else { list.append(id) }
        return list.suffix(200).joined(separator: "\n")
    }

    static func hidden(_ raw: String) -> [HiddenStop] {
        guard let data = raw.data(using: .utf8), let list = try? JSONDecoder().decode([HiddenStop].self, from: data) else { return [] }
        return list
    }

    static func encode(_ list: [HiddenStop]) -> String {
        guard let data = try? JSONEncoder().encode(list) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func adding(_ group: StopGroup, to raw: String) -> String {
        var list = hidden(raw)
        guard !list.contains(where: { isSame($0, group) }) else { return raw }
        list.append(HiddenStop(group))
        return encode(list)
    }

    static func removing(_ id: String, from raw: String) -> String {
        encode(hidden(raw).filter { $0.id != id })
    }

    static func less(_ raw: String) -> Set<ModeGroup> {
        Set(raw.split(separator: ",").compactMap { ModeGroup(rawValue: String($0)) })
    }

    static func encode(_ less: Set<ModeGroup>) -> String {
        ModeGroup.allCases.filter(less.contains).map(\.rawValue).joined(separator: ",")
    }

    // MARK: Hidden lines

    /// "bus|bb1": the kind of transport and the line's name without case, spaces and punctuation.
    /// Nil for a departure without a line name (nothing to tell it from the others by).
    static func lineKey(_ st: StopTime) -> String? {
        guard let name = TransitLabels.clean(st.routeShortName) ?? TransitLabels.clean(st.displayName) else { return nil }
        let plain = String(name.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
        return plain.isEmpty ? nil : "\(ModeGroup.of(st.mode).rawValue)|\(plain)"
    }

    static func hiddenLines(_ raw: String) -> [HiddenLine] {
        guard let data = raw.data(using: .utf8), let list = try? JSONDecoder().decode([HiddenLine].self, from: data) else { return [] }
        return list
    }

    static func encode(_ list: [HiddenLine]) -> String {
        guard let data = try? JSONEncoder().encode(list) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func addingLine(_ st: StopTime, to raw: String) -> String {
        var list = hiddenLines(raw)
        guard let key = lineKey(st), !isHidden(st, lines: list) else { return raw }
        // Rounded to about 1 km: enough for the 30 km reach, and the list (synced with iCloud when
        // that is on) does not hold the exact place where the line was hidden, often near home.
        list.append(HiddenLine(id: key, name: st.lineName, lat: coarse(st.place.lat), lon: coarse(st.place.lon)))
        return encode(list)
    }

    static func coarse(_ degrees: Double) -> Double { (degrees * 100).rounded() / 100 }

    static func removingLine(_ line: HiddenLine, from raw: String) -> String {
        encode(hiddenLines(raw).filter { $0 != line })
    }

    static func isHidden(_ st: StopTime, lines: [HiddenLine]) -> Bool {
        guard !lines.isEmpty, let key = lineKey(st) else { return false }
        return lines.contains { $0.id == key && $0.coordinate.distance(to: st.place.coordinate) <= lineReach }
    }

    /// The board without the hidden lines.
    static func visible(_ stopTimes: [StopTime], lines: [HiddenLine]) -> [StopTime] {
        lines.isEmpty ? stopTimes : stopTimes.filter { !isHidden($0, lines: lines) }
    }

    // MARK: Applying them

    /// The same stop: by ID (the group's or one of its stops), else by name within a few metres.
    static func isSame(_ hidden: HiddenStop, _ group: StopGroup) -> Bool {
        if hidden.id == group.id { return true }
        if !Set(hidden.stopIds + [hidden.id]).isDisjoint(with: group.stopIds) { return true }
        return StopGrouping.normalizedName(hidden.name) == StopGrouping.normalizedName(group.name)
            && hidden.coordinate.distance(to: group.coordinate) <= 60
    }

    /// Nearby without the hidden stops.
    static func visible(_ groups: [StopGroup], hidden: [HiddenStop]) -> [StopGroup] {
        guard !hidden.isEmpty else { return groups }
        return groups.filter { g in !hidden.contains { isSame($0, g) } }
    }

    /// Whether every departure of the stop is of a kind shown less.
    static func isLess(_ group: StopGroup, less: Set<ModeGroup>) -> Bool {
        !less.isEmpty && !group.departures.isEmpty && group.departures.allSatisfy { less.contains(ModeGroup.of($0.mode)) }
    }

    /// The stops in their order, those served only by kinds shown less taken out and kept apart.
    /// When nothing else is left, nothing is folded away: an empty board helps nobody.
    static func split(_ groups: [StopGroup], less: Set<ModeGroup>) -> (main: [StopGroup], folded: [StopGroup]) {
        guard !less.isEmpty else { return (groups, []) }
        let main = groups.filter { !isLess($0, less: less) }
        guard !main.isEmpty else { return (groups, []) }
        return (main, groups.filter { isLess($0, less: less) })
    }

    /// The kinds of transport leaving from a stop, in the usual order.
    static func kinds(at group: StopGroup) -> [ModeGroup] {
        let present = Set(group.departures.map { ModeGroup.of($0.mode) })
        return ModeGroup.allCases.filter(present.contains)
    }

    // MARK: Only stops with a departure soon

    /// The stops where something leaves within `minutes`, by live time where known; cancelled departures do not count.
    /// Any value that is no choice means off. A stop with no known departure ahead (none loaded, or an old board
    /// whose departures have all left) stays: nothing known is not "nothing leaves".
    static func within(_ groups: [StopGroup], minutes: Int, now: Date) -> [StopGroup] {
        guard withinChoices.contains(minutes) else { return groups }
        let limit = now.addingTimeInterval(Double(minutes) * 60)
        return groups.filter { group in
            let ahead = StopTime.upcoming(group.departures, now: now)
            return ahead.isEmpty || ahead.contains { !$0.isCancelled && $0.departureTime <= limit }
        }
    }

    // MARK: Next departure first (#430)

    /// The first departure of the stop you can still walk to: no earlier than the walk from here takes.
    static func nextCatchable(_ group: StopGroup, now: Date) -> Date? {
        let walk: TimeInterval
        if let d = group.distance, !Reach.isAtStop(meters: d) {
            walk = TimeInterval(Reach.walkMinutes(meters: d) * 60)
        } else {
            walk = 0
        }
        let earliest = now.addingTimeInterval(walk)
        return group.departures.lazy.map(\.departureTime).filter { $0 >= earliest }.min()
    }

    /// Late at night or in the countryside: the stops where something still leaves soonest come first
    /// (tester feedback 12.12.2026, #430). Equal times go by distance; stops with nothing to catch
    /// keep their order at the end.
    static func bySoonest(_ groups: [StopGroup], now: Date) -> [StopGroup] {
        let keyed = groups.enumerated().map { (index: $0.offset, group: $0.element, next: nextCatchable($0.element, now: now)) }
        return keyed.sorted { a, b in
            switch (a.next, b.next) {
            case let (x?, y?):
                // Within the same minute the closer stop wins.
                let mx = Int(x.timeIntervalSince1970 / 60), my = Int(y.timeIntervalSince1970 / 60)
                if mx != my { return mx < my }
                let da = a.group.distance ?? .infinity, db = b.group.distance ?? .infinity
                if da != db { return da < db }
                return a.index < b.index
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return a.index < b.index
            }
        }.map(\.group)
    }
}

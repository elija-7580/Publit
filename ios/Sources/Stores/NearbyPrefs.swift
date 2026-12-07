// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// What Nearby leaves out or folds away, kept on the device only:
/// stops hidden for good (wish #38) and kinds of transport shown less (wish #39).
/// Routes never use any of it: Plan and "Where to now?" still find every stop and bus.
enum NearbyPrefs {
    static let hiddenKey = "nearbyHiddenStops"
    static let lessKey = "nearbyLessModes"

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
}

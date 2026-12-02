// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// A stop taken off the Nearby board for good (wish #38). The list stays on the device.
struct HiddenStop: Codable, Hashable, Identifiable, Sendable {
    /// The board's ID for the stop when it was hidden (a station ID, or the stop ID of a street stop).
    let id: String
    let name: String
    let lat: Double
    let lon: Double
    /// Platform and stop IDs of the board, to find it again whatever ID heads it next time.
    var stopIds: [String] = []
    /// `true`: one street stop (one side of the road), the stop across the road stays.
    /// `false`: a station, the bus stop of the same name in front of it stays.
    /// `nil`: whatever stands there under this name (chosen by name in the widget's settings).
    var isPole: Bool?
    /// Main destinations of a street stop, to tell the two sides of the road apart in the list.
    var directions: [String] = []

    var coordinate: LatLon { LatLon(lat: lat, lon: lon) }

    init(id: String, name: String, lat: Double, lon: Double, stopIds: [String] = [], isPole: Bool? = nil,
         directions: [String] = []) {
        self.id = id
        self.name = name
        self.lat = lat
        self.lon = lon
        self.stopIds = stopIds
        self.isPole = isPole
        self.directions = directions
    }

    init(_ group: StopGroup) {
        self.init(id: HiddenStops.baseId(group.id), name: group.name, lat: group.coordinate.lat, lon: group.coordinate.lon,
                  stopIds: group.stopIds, isPole: group.isPole, directions: group.directions)
    }
}

enum HiddenStops {
    /// `UserDefaults` key of the list (JSON), on this device only: not part of the account sync.
    static let defaultsKey = "publit.hiddenStops.v1"

    /// `StopGrouping` adds "#n" when two boards share an ID; the number changes from load to load.
    static func baseId(_ id: String) -> String {
        guard let hash = id.lastIndex(of: "#"), id[id.index(after: hash)...].allSatisfy(\.isNumber),
              id.index(after: hash) != id.endIndex else { return id }
        return String(id[..<hash])
    }

    /// Whether `hidden` is the stop behind `group`: by ID, or by name and place when the feed has
    /// given it new IDs. A street stop is only itself (within `StopGrouping.duplicateRadius`), so the
    /// stop across the road stays; a station covers its platforms (`StopGrouping.mergeRadius`).
    static func hides(_ hidden: HiddenStop, _ group: StopGroup) -> Bool {
        let ids = Set(hidden.stopIds + [hidden.id])
        if ids.contains(baseId(group.id)) || group.stopIds.contains(where: ids.contains) { return true }
        if let pole = hidden.isPole, pole != group.isPole { return false }
        guard StopGrouping.normalizedName(hidden.name) == StopGrouping.normalizedName(group.name) else { return false }
        let radius = hidden.isPole == true ? StopGrouping.duplicateRadius : StopGrouping.mergeRadius
        return hidden.coordinate.distance(to: group.coordinate) <= radius
    }

    /// The boards to show: `groups` without the hidden stops, order kept.
    static func visible(_ groups: [StopGroup], hidden: [HiddenStop]) -> [StopGroup] {
        guard !hidden.isEmpty else { return groups }
        return groups.filter { g in !hidden.contains { hides($0, g) } }
    }

    /// `hidden` with `group` added (newest last); a stop that is hidden already is not added twice.
    static func adding(_ group: StopGroup, to hidden: [HiddenStop]) -> [HiddenStop] {
        hidden.contains { hides($0, group) } ? hidden : hidden + [HiddenStop(group)]
    }

    static func removing(_ stop: HiddenStop, from hidden: [HiddenStop]) -> [HiddenStop] {
        hidden.filter { $0 != stop }
    }

    /// An unreadable list counts as empty: nothing is hidden rather than the board failing.
    static func decode(_ data: Data) -> [HiddenStop] {
        (try? JSONDecoder().decode([HiddenStop].self, from: data)) ?? []
    }

    static func encode(_ stops: [HiddenStop]) -> Data {
        (try? JSONEncoder().encode(stops)) ?? Data()
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import AppIntents
import WidgetKit

/// A stop for the "Next departure" complication (#222). Its data lives in the identifier (same form as the
/// iPhone's `StopEntity`), so a complication keeps its stop even when the saved stops change.
struct WatchStopEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Stop"
    static var defaultQuery = WatchStopQuery()

    let id: String
    let stopId: String
    let name: String
    let lat: Double
    let lon: Double

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(stopId: String, name: String, lat: Double, lon: Double) {
        self.stopId = stopId; self.name = name; self.lat = lat; self.lon = lon
        id = "\(lat),\(lon)|\(stopId)|\(name)"
    }

    init(_ stop: ComplicationStop) { self.init(stopId: stop.stopId, name: stop.name, lat: stop.lat, lon: stop.lon) }

    init?(id: String) {
        let parts = id.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        let coords = parts.first?.split(separator: ",").compactMap { Double($0) } ?? []
        guard parts.count == 3, coords.count == 2, LatLon(lat: coords[0], lon: coords[1]).isValidCoordinate,
              !parts[1].isEmpty else { return nil }
        self.init(stopId: parts[1], name: parts[2], lat: coords[0], lon: coords[1])
    }
}

struct WatchStopQuery: EntityStringQuery {
    func entities(for identifiers: [WatchStopEntity.ID]) async throws -> [WatchStopEntity] {
        identifiers.compactMap(WatchStopEntity.init(id:))
    }

    /// The saved stops the watch app left in the App Group, in the order chosen on the iPhone.
    func suggestedEntities() async throws -> [WatchStopEntity] {
        ComplicationStore.read().stops.map(WatchStopEntity.init)
    }

    /// Saved stops whose name matches, then a stop search.
    func entities(matching string: String) async throws -> [WatchStopEntity] {
        let text = string.trimmingCharacters(in: .whitespaces)
        let saved = ComplicationStore.read().stops.map(WatchStopEntity.init)
            .filter { text.isEmpty || $0.name.localizedCaseInsensitiveContains(text) }
        guard text.count >= 2 else { return saved }
        let found = (try? await TransitousClient.shared.geocode(text, near: nil, type: "STOP")) ?? []
        let ids = Set(saved.map(\.stopId))
        return saved + found.filter { $0.isStop && !ids.contains($0.id) }.prefix(10)
            .map { WatchStopEntity(stopId: $0.id, name: $0.name, lat: $0.lat, lon: $0.lon) }
    }
}

/// Settings of the "Next departure" complication: the nearest stop (default) or a saved one, optionally one
/// line and direction, and whether the trip under way takes over. On the watch these come as ready-made
/// choices (`NextDepartureProvider.recommendations`), since watchOS has no settings screen for complications.
struct NextDepartureIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Next departure"
    static var description = IntentDescription("The next departure at the stop nearest to you or at a saved stop.")

    /// Nil: the stop nearest to the watch.
    @Parameter(title: "Stop")
    var stop: WatchStopEntity?

    /// Only this line ("S1"); nil: every line.
    @Parameter(title: "Line")
    var line: String?

    /// Only this direction (as on the board); nil: both.
    @Parameter(title: "Direction")
    var direction: String?

    /// A started trip, or one leaving within half an hour, shows the countdown to its next ride instead.
    @Parameter(title: "Show trip under way", default: true)
    var showTrip: Bool

    init() {}

    init(stop: WatchStopEntity?, line: String? = nil, direction: String? = nil, showTrip: Bool = true) {
        self.stop = stop
        self.line = line
        self.direction = direction
        self.showTrip = showTrip
    }
}

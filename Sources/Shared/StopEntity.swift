import AppIntents
import Foundation

/// A stop for Siri, Shortcuts and the departures widget. All data lives in the identifier,
/// so the widget can restore it without access to the app's saved places.
struct StopEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Stop"
    static var defaultQuery = StopQuery()

    let id: String
    let stopId: String
    // Properties a shortcut can read ("Stops nearby" passes them on, e.g. to a map or a message).
    @Property(title: "Name")
    var name: String
    @Property(title: "Latitude")
    var lat: Double
    @Property(title: "Longitude")
    var lon: Double
    /// Metres from where "Stops nearby" looked; not part of the identifier.
    @Property(title: "Distance (m)")
    var distance: Int?

    var displayRepresentation: DisplayRepresentation {
        guard let distance else { return DisplayRepresentation(title: "\(name)") }
        return DisplayRepresentation(title: "\(name)", subtitle: "\(Fmt.distance(meters: Double(distance)))")
    }

    init(stopId: String, name: String, lat: Double, lon: Double, distance: Int? = nil) {
        id = "\(lat),\(lon)|\(stopId)|\(name)"
        self.stopId = stopId
        self.name = name
        self.lat = lat
        self.lon = lon
        self.distance = distance
    }

    init?(id: String) {
        let parts = id.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        let coords = parts.first?.split(separator: ",").compactMap { Double($0) } ?? []
        guard parts.count == 3, coords.count == 2, LatLon(lat: coords[0], lon: coords[1]).isValidCoordinate, !parts[1].isEmpty else { return nil }
        self.init(stopId: parts[1], name: parts[2], lat: coords[0], lon: coords[1])
    }

    var deepLink: URL { DeepLink.stop(id: stopId, name: name, lat: lat, lon: lon).url }
}

struct StopQuery: EntityStringQuery {
    func entities(for identifiers: [StopEntity.ID]) async throws -> [StopEntity] {
        identifiers.compactMap(StopEntity.init(id:))
    }

    func entities(matching string: String) async throws -> [StopEntity] {
        let text = string.trimmingCharacters(in: .whitespaces)
        guard text.count >= 2 else { return [] }
        return try await TransitousClient.shared.geocode(text, near: nil, type: "STOP")
            .filter(\.isStop)
            .map { StopEntity(stopId: $0.id, name: $0.name, lat: $0.lat, lon: $0.lon) }
    }

    /// The user's saved stops (in the app; the widget cannot read them and offers search instead).
    func suggestedEntities() async throws -> [StopEntity] {
        StopQuery.savedStops()
    }

    private struct Saved: Decodable { let name: String; let lat: Double; let lon: Double; let stopId: String? }

    static func savedStops(defaults: UserDefaults = .standard) -> [StopEntity] {
        guard let data = defaults.data(forKey: "publit.favorites.v1"),
              let items = try? JSONDecoder().decode([Saved].self, from: data) else { return [] }
        return items.compactMap { s in
            s.stopId.map { StopEntity(stopId: $0, name: s.name, lat: s.lat, lon: s.lon) }
        }
    }
}

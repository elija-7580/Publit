// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// P8 of the Publit merge plan: saved stops, places, connections and trips that carry Transitous ids are dropped once, on the
/// first start of the build that talks to Sherlane. Transitous ids do not resolve on our map, so they cannot be kept. Everything
/// else stays as it is. No notice is shown when nothing was dropped.
enum SherlaneTransitousMigration {
    static let doneKey = "publit.sherlane.transitousIdsDropped.v1"

    /// The ids to drop, per store.
    struct Drop: Equatable, Sendable {
        var placeIDs: [String] = []
        var lineIDs: [String] = []
        var connectionIDs: [String] = []
        var tripIDs: [String] = []

        var count: Int { placeIDs.count + lineIDs.count + connectionIDs.count + tripIDs.count }
    }

    /// The ids this app and the Sherlane servers use: `gt-` (map stations and agencies) and `sl-` (Sherlane places). Anything
    /// else that is set is a Transitous id.
    static func isOurID(_ id: String) -> Bool {
        if !id.isEmpty, id.allSatisfy({ $0.isASCII && $0.isNumber }) { return true }
        return id.hasPrefix("gt-") || id.hasPrefix("sl-") || id.hasPrefix("veh:")
    }

    /// A stop id that came from Transitous. A missing id is not a Transitous id: the place keeps its coordinates.
    static func isTransitousID(_ id: String?) -> Bool {
        guard let id else { return false }
        return !isOurID(id)
    }

    /// What to drop. A place, line or connection goes when its stop is a Transitous id. A trip goes when any leg names a
    /// Transitous trip or stop.
    static func plan(
        places: [SavedPlace],
        lines: [SavedLine],
        connections: [SavedConnection],
        trips: [SavedTrip]
    ) -> Drop {
        var drop = Drop()
        drop.placeIDs = places.filter { isTransitousID($0.stopId) }.map(\.id)
        drop.lineIDs = lines.filter { isTransitousID($0.stopId) }.map(\.id)
        drop.connectionIDs = connections.filter { isTransitousID($0.from.stopId) || isTransitousID($0.to.stopId) }.map(\.id)
        drop.tripIDs = trips.filter { trip in
            trip.itinerary.legs.contains { leg in
                isTransitousID(leg.tripId) || isTransitousID(leg.from.stopId) || isTransitousID(leg.to.stopId)
            }
        }.map(\.id)
        return drop
    }

    /// Runs the drop once. Returns true when something was dropped, which is when the notice is shown. The flag is set after the
    /// drop, so a run that is interrupted before it is set runs again.
    @MainActor
    @discardableResult
    static func runOnce(favorites: FavoritesStore, trips: TripStore, defaults: UserDefaults = .standard) -> Bool {
        guard !defaults.bool(forKey: doneKey) else { return false }
        let drop = plan(places: favorites.items, lines: favorites.lines, connections: favorites.connections, trips: trips.trips)
        if !drop.placeIDs.isEmpty { favorites.remove(drop.placeIDs) }
        if !drop.lineIDs.isEmpty { favorites.removeLines(drop.lineIDs) }
        if !drop.connectionIDs.isEmpty { favorites.removeConnections(drop.connectionIDs) }
        for id in drop.tripIDs { trips.remove(id) }
        defaults.set(true, forKey: doneKey)
        return drop.count > 0
    }

    static var noticeText: String {
        L10n.t("Saved stops and trips from before the update could not be kept.")
    }
}

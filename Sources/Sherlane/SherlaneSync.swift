// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import Observation

/// Keeps the saved trips, the favourite stops and the usual routes of this iPhone and of the Sherlane account the same,
/// while the rider is signed in (owner, 2026-12-09). Everything lives on the iPhone first and works signed out; signing in
/// copies what the account lacks up and what this iPhone lacks down (`SherlaneSyncPlan`), and later syncs carry deletions
/// both ways. Signing out keeps everything here and forgets only which item is which on the account.
///
/// A sync that fails changes nothing more and says so (`failure`, with Try again on the account screen); it is never
/// reported as done.
@MainActor
@Observable
final class SherlaneSync {
    static let shared = SherlaneSync()

    private(set) var isRunning = false
    private(set) var lastSynced: Date?
    /// Why the last sync failed, in the rider's words; nil after a sync that worked.
    private(set) var failure: String?

    @ObservationIgnored private weak var trips: TripStore?
    @ObservationIgnored private weak var favorites: FavoritesStore?
    @ObservationIgnored private let usual: UsualRouteStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var soon: Task<Void, Never>?
    @ObservationIgnored private var again = false

    private enum Kind: String, CaseIterable {
        case trips, stops, usual
        var key: String { "sherlane.sync.\(rawValue)" }
    }

    /// What a station key on the account (`stationOnestopId`, the map's GlobalId) is on the map: its number too.
    private struct StationRef: Codable {
        let id: Int
        let globalId: String
    }

    private static let stationsKey = "sherlane.sync.stations"
    /// A sync started by the app (opening it) waits this long after the last one.
    private static let dueAfter: TimeInterval = 10 * 60

    init(usual: UsualRouteStore = .shared, defaults: UserDefaults = .standard) {
        self.usual = usual
        self.defaults = defaults
    }

    func attach(trips: TripStore, favorites: FavoritesStore) {
        self.trips = trips
        self.favorites = favorites
    }

    /// After a local change: one sync a few seconds later, while signed in.
    func syncSoon() {
        guard SherlaneAuth.shared.isSignedIn else { return }
        soon?.cancel()
        soon = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            await self?.run()
        }
    }

    /// On opening the app: a sync when the last one is older than ten minutes.
    func runIfDue(now: Date = .now) async {
        guard SherlaneAuth.shared.isSignedIn else { return }
        if let lastSynced, now.timeIntervalSince(lastSynced) < Self.dueAfter, failure == nil { return }
        await run()
    }

    /// Signing out: everything stays on this iPhone; only the links to the account are forgotten, so a later sign-in (this
    /// account or another) copies again instead of deleting.
    func signedOut() {
        soon?.cancel()
        for kind in Kind.allCases { defaults.removeObject(forKey: kind.key) }
        defaults.removeObject(forKey: Self.stationsKey)
        lastSynced = nil
        failure = nil
    }

    func run() async {
        guard SherlaneAuth.shared.isSignedIn else { return }
        guard !isRunning else { again = true; return }
        isRunning = true
        defer { isRunning = false }
        repeat {
            again = false
            do {
                try await syncUsualRoutes()
                if let trips { try await syncTrips(trips) }
                if let favorites { try await syncStops(favorites) }
                lastSynced = .now
                failure = nil
            } catch {
                if ApiMessages.isCancellation(error) { return }
                failure = ApiMessages.text(for: error)
            }
        } while again && failure == nil
        UsualRouteAlarms.shared.scheduleNext(routes: usual.routes)
    }

    // MARK: State

    private func state(_ kind: Kind) -> SherlaneSyncState {
        guard let data = defaults.data(forKey: kind.key),
              let state = try? JSONDecoder().decode(SherlaneSyncState.self, from: data) else { return SherlaneSyncState() }
        return state
    }

    private func save(_ state: SherlaneSyncState, _ kind: Kind) {
        if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: kind.key) }
    }

    /// The new base: every server key still linked to something here.
    private func rebased(_ state: SherlaneSyncState) -> SherlaneSyncState {
        var copy = state
        copy.base = Set(copy.links.values)
        return copy
    }

    // MARK: Usual routes

    private func syncUsualRoutes() async throws {
        let server = try await SherlaneJourneyService.list(usual: true)
        var state = state(.usual)
        // A route whose account copy names it (its clientId) is linked, also after a sign-out.
        let localIds = Set(usual.routes.map(\.id))
        for journey in server {
            guard let client = SherlaneSyncPlan.uuidKey(journey.clientId), localIds.contains(client),
                  state.links[client] == nil else { continue }
            state.links[client] = String(journey.id)
        }
        let plan = SherlaneSyncPlan.plan(local: usual.routes.map(\.id), server: server.map { String($0.id) }, state: state,
                                         limit: UsualRouteRules.limit)
        let byKey = Dictionary(server.map { (String($0.id), $0) }, uniquingKeysWith: { a, _ in a })

        for id in plan.deleteLocal {
            usual.remove(id)
            UsualRouteAlarms.shared.forget(routeId: id)
            state.links[id] = nil
        }
        for key in plan.deleteRemote {
            try await deleteIgnoringGone { try await SherlaneJourneyService.delete(id: Int(key) ?? 0) }
        }
        for id in plan.kept {
            guard let route = usual.route(id), let key = state.links[id], let journey = byKey[key], let serverId = Int(key) else { continue }
            if route.changedSinceSync == true {
                // Changed here: the account takes the name, the schedule and the price it is compared with.
                _ = try await SherlaneJourneyService.update(id: serverId, SherlaneUpdateJourney(
                    name: route.name, schedule: route.schedule, clearSchedule: route.schedule == nil ? true : nil))
                if let snapshot = route.priceSnapshot { try await SherlaneJourneyService.updatePriceSnapshot(id: serverId, snapshot) }
                usual.markSynced(id)
            } else {
                usual.applyFromAccount(id, name: journey.name, schedule: journey.usualSchedule)
            }
        }
        for id in plan.create {
            guard let route = usual.route(id) else { continue }
            let created = try await SherlaneJourneyService.create(SherlaneCreateJourney(
                clientId: SherlaneSyncPlan.uuidKey(route.id), name: route.name, notes: nil, routeLegs: route.legs,
                priceSnapshot: route.priceSnapshot, kind: SherlaneJourneyKind.usual, schedule: route.schedule))
            state.links[id] = String(created.id)
            usual.markSynced(id)
        }
        for key in plan.adopt {
            guard let serverId = Int(key) else { continue }
            let journey = try await SherlaneJourneyService.get(id: serverId)
            let legs = journey.routeLegs ?? []
            guard legs.contains(where: \.isTransit) else { continue }
            let localId = SherlaneSyncPlan.uuidKey(journey.clientId).flatMap { usual.route($0) == nil ? $0 : nil }
                ?? UUID().uuidString.lowercased()
            let route = UsualRoute(id: localId, name: journey.name, legs: legs, schedule: journey.usualSchedule,
                                   priceSnapshot: journey.priceSnapshot, createdAt: .now, updatedAt: .now)
            if usual.adopt(route) { state.links[localId] = key }
        }
        save(rebased(state), .usual)
    }

    // MARK: Saved trips

    private func syncTrips(_ trips: TripStore) async throws {
        let server = try await SherlaneJourneyService.list(usual: false)
        var state = state(.trips)
        let localIds = Set(trips.trips.map(\.id))
        for journey in server {
            guard let client = SherlaneSyncPlan.uuidKey(journey.clientId) else { continue }
            // The trip saved here has the client id in its own spelling.
            guard let local = localIds.first(where: { SherlaneSyncPlan.uuidKey($0) == client }), state.links[local] == nil else { continue }
            state.links[local] = String(journey.id)
        }
        // Only trips with a UUID id can be matched on the account; others (none are saved that way) stay here only.
        let syncable = trips.trips.filter { SherlaneSyncPlan.uuidKey($0.id) != nil && !$0.itinerary.legs.isEmpty }
        let plan = SherlaneSyncPlan.plan(local: syncable.map(\.id), server: server.map { String($0.id) }, state: state)

        for id in plan.deleteLocal {
            // The trip under way stays, whatever another phone did; it is sent again.
            if trips.activeTripId == id { state.links[id] = nil; continue }
            trips.remove(id)
            state.links[id] = nil
        }
        for key in plan.deleteRemote {
            try await deleteIgnoringGone { try await SherlaneJourneyService.delete(id: Int(key) ?? 0) }
        }
        for id in plan.create {
            guard let trip = trips.trip(id) else { continue }
            do {
                let created = try await SherlaneJourneyService.create(SherlaneCreateJourney(
                    clientId: SherlaneSyncPlan.uuidKey(trip.id), name: trip.title, notes: nil,
                    routeLegs: trip.itinerary.legs.map { SherlaneLeg($0, withPath: true) }, priceSnapshot: nil,
                    kind: nil, schedule: nil))
                state.links[id] = String(created.id)
            } catch let problem as ApiProblem where problem.status == 400 {
                // The account refused this one trip (a field it does not take): it stays here, the others go on.
                HangLog.shared.note("sherlane sync: trip not taken (\(problem.code ?? "400"))")
            }
        }
        for key in plan.adopt {
            guard let serverId = Int(key) else { continue }
            let journey = try await SherlaneJourneyService.get(id: serverId)
            let legs = journey.routeLegs ?? []
            let localId = SherlaneSyncPlan.uuidKey(journey.clientId) ?? UUID().uuidString.lowercased()
            guard let itinerary = SherlaneTripRebuild.itinerary(id: "sherlane-\(serverId)", legs: legs) else { continue }
            let from = legs.first?.fromName ?? journey.name
            let to = legs.last?.toName ?? journey.name
            let saved = trips.insert(SavedTrip(id: localId, itinerary: itinerary, fromName: from, toName: to, savedAt: .now,
                                               plannedArrival: itinerary.endTime))
            state.links[saved.id] = key
        }
        save(rebased(state), .trips)
    }

    // MARK: Favourite stops

    private func syncStops(_ favorites: FavoritesStore) async throws {
        let server = try await SherlaneFavouriteStops.list().filter { ($0.kind ?? SherlaneFavouriteStops.stopKind) == SherlaneFavouriteStops.stopKind }
        var state = state(.stops)
        var refs = stationRefs()
        let stops = favorites.stops.filter { $0.stopId != nil }

        // Each stop here, by its map ids (read once from the map, then remembered).
        for stop in stops where refs[stop.id] == nil {
            guard let stopId = stop.stopId, let key = try? TransitousClient.stationKey(fromSaved: stopId) else { continue }
            if let station: TransitGraphMapping.StationWire = try? await TransitGraphClient.shared.get(
                "stations/\(TransitousClient.pathSegment(key))"), let globalId = station.globalId {
                refs[stop.id] = StationRef(id: station.id, globalId: globalId)
            }
        }
        for stop in stops where state.links[stop.id] == nil {
            guard let ref = refs[stop.id],
                  let row = server.first(where: { $0.stationOnestopId == ref.globalId || $0.stationId == ref.id }) else { continue }
            state.links[stop.id] = String(row.id)
        }
        // A stop the map could not name yet stays here only, and is tried again next time.
        let known = stops.filter { refs[$0.id] != nil || state.links[$0.id] != nil }
        let plan = SherlaneSyncPlan.plan(local: known.map(\.id), server: server.map { String($0.id) }, state: state)
        let byKey = Dictionary(server.map { (String($0.id), $0) }, uniquingKeysWith: { a, _ in a })

        for id in plan.deleteLocal {
            favorites.remove([id])
            state.links[id] = nil
        }
        for key in plan.deleteRemote {
            try await deleteIgnoringGone { try await SherlaneFavouriteStops.remove(id: Int(key) ?? 0) }
        }
        for id in plan.create {
            guard let stop = stops.first(where: { $0.id == id }), let ref = refs[id] else { continue }
            let created = try await SherlaneFavouriteStops.add(SherlaneCreateFavouriteStop(
                stationOnestopId: ref.globalId, stationId: ref.id, name: stop.name, kind: SherlaneFavouriteStops.stopKind))
            state.links[id] = String(created.id)
        }
        for key in plan.adopt {
            guard let row = byKey[key] else { continue }
            // Where the stop is comes from the map; a stop the map does not answer for is left for the next sync.
            guard let station: TransitGraphMapping.StationWire = try? await TransitGraphClient.shared.get("stations/\(row.stationId)") else { continue }
            let place = SavedPlace(id: String(station.id), name: row.name, subtitle: nil, lat: station.latitude,
                                   lon: station.longitude, stopId: String(station.id))
            if !favorites.contains(place) { favorites.toggle(place) }
            let localId = favorites.items.first(where: { place.isSaved(as: $0) })?.id ?? place.id
            refs[localId] = StationRef(id: station.id, globalId: station.globalId ?? row.stationOnestopId)
            state.links[localId] = key
        }
        saveStationRefs(refs)
        save(rebased(state), .stops)
    }

    private func stationRefs() -> [String: StationRef] {
        guard let data = defaults.data(forKey: Self.stationsKey),
              let refs = try? JSONDecoder().decode([String: StationRef].self, from: data) else { return [:] }
        return refs
    }

    private func saveStationRefs(_ refs: [String: StationRef]) {
        if let data = try? JSONEncoder().encode(refs) { defaults.set(data, forKey: Self.stationsKey) }
    }

    /// A delete the account answers 404 for is done already (another phone was first).
    private func deleteIgnoringGone(_ work: () async throws -> Void) async throws {
        do {
            try await work()
        } catch let problem as ApiProblem where problem.status == 404 {
            return
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import Observation

/// Keeps the saved trips, the favourite stops, the usual routes and the tickets of this iPhone and of the Sherlane account the same,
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
    /// The tickets here that are also on the account (pass ids), for the ticket screens.
    private(set) var passesOnAccount: Set<String> = []

    @ObservationIgnored private weak var trips: TripStore?
    @ObservationIgnored private weak var favorites: FavoritesStore?
    @ObservationIgnored private weak var passes: PassStore?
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
    /// The tickets' own state (`SherlaneTicketSyncState`), apart from the other kinds.
    private static let ticketsKey = "sherlane.sync.tickets"
    /// A sync started by the app (opening it) waits this long after the last one.
    private static let dueAfter: TimeInterval = 10 * 60

    init(usual: UsualRouteStore = .shared, defaults: UserDefaults = .standard) {
        self.usual = usual
        self.defaults = defaults
        passesOnAccount = Set(ticketState().links.keys)
    }

    func attach(trips: TripStore, favorites: FavoritesStore, passes: PassStore? = nil) {
        self.trips = trips
        self.favorites = favorites
        self.passes = passes
    }

    /// Whether a ticket here is also on the account (signed in, and synced at least once).
    func isOnAccount(_ passId: String) -> Bool {
        SherlaneAuth.shared.isSignedIn && passesOnAccount.contains(passId)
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
        defaults.removeObject(forKey: Self.ticketsKey)
        passesOnAccount = []
        SherlaneTicketReadingConsent.shared.signedOut()
        // A ticket waiting for an AI reading of the account it left stays as Publit read it.
        if let passes {
            for pass in passes.passes where pass.readingKey != nil { passes.forgetReading(pass.id) }
        }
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
                // Tickets last: a ticket's trip is found through the trips just synced.
                if let passes { try await syncTickets(passes) }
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
            // The account holds this stop already (saved on another device): adopted whatever the 10-stop limit, never dropped.
            if !favorites.contains(place) { favorites.toggle(place, enforcingLimit: false) }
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

    // MARK: Tickets

    private func ticketState() -> SherlaneTicketSyncState {
        guard let data = defaults.data(forKey: Self.ticketsKey),
              let state = try? JSONDecoder().decode(SherlaneTicketSyncState.self, from: data) else { return SherlaneTicketSyncState() }
        return state
    }

    private func saveTicketState(_ state: SherlaneTicketSyncState) {
        if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: Self.ticketsKey) }
        passesOnAccount = Set(state.links.keys)
    }

    /// Tickets (owner, 2026-12-10): they live on this iPhone and work signed out; signed in, the account gets what it lacks
    /// (with the file the ticket came from), this iPhone gets what it lacks (with the file and the code's image), and
    /// deletions and "used" go both ways. A ticket deleted here that the account keeps as a record (used or expired) is
    /// remembered as dropped and never comes back. Edits of a ticket on both sides stay on their side: the account has no
    /// way to change a ticket's details.
    private func syncTickets(_ passes: PassStore) async throws {
        let server = try await SherlaneTicketService.list()
        let local = passes.passes.map { SherlaneTicketSyncPlan.Local(id: $0.id, waitsForReading: $0.waitsForReading) }
        let remote = server.map { SherlaneTicketSyncPlan.Remote(key: String($0.id), clientId: $0.clientId, status: $0.status) }
        let planned = SherlaneTicketSyncPlan.plan(local: local, server: remote, state: ticketState())
        let plan = planned.plan
        var state = planned.state
        let byKey = Dictionary(server.map { (String($0.id), $0) }, uniquingKeysWith: { a, _ in a })

        for id in plan.deleteLocal {
            passes.remove(id)
            state.links[id] = nil
        }
        for key in plan.deleteRemote {
            guard let ticketId = Int(key) else { continue }
            do {
                try await SherlaneTicketService.cancel(id: ticketId)
            } catch let problem as ApiProblem where problem.status == 404 {
                continue
            } catch let problem as ApiProblem where problem.status == 400 {
                // Used or expired: the account keeps it as a record. It stays gone here.
                state.dropped.insert(key)
            }
        }
        // A ticket deleted here is no longer linked: its account ticket is cancelled or dropped now.
        state.links = state.links.filter { passes.pass($0.key) != nil }
        for id in plan.kept {
            guard let pass = passes.pass(id), let key = state.links[id], let ticket = byKey[key], let ticketId = Int(key) else { continue }
            switch SherlaneTicketSyncPlan.statusMove(usedHere: pass.isUsed, remoteStatus: ticket.status) {
            case .markUsedOnAccount:
                do { try await SherlaneTicketService.markUsed(id: ticketId) } catch let problem as ApiProblem where problem.status == 400 {
                    HangLog.shared.note("sherlane sync: ticket status not taken")
                }
            case .markUsedHere:
                passes.markUsed(id, at: ticket.updatedAt.flatMap(SherlaneDates.parse) ?? .now)
            case .none:
                break
            }
        }
        for id in plan.create {
            guard let pass = passes.pass(id) else { continue }
            do {
                let created = try await createOnAccount(pass, passes)
                state.links[id] = String(created.id)
                if pass.isUsed { try? await SherlaneTicketService.markUsed(id: created.id) }
                if pass.readingKey != nil { passes.forgetReading(id) }
            } catch let problem as ApiProblem where problem.status == 400 || problem.status == 409 {
                // The account refused this one ticket (a duplicate, its limit, an upload that is gone): it stays here, the
                // others go on. An AI reading's upload that is gone is forgotten, so the next sync sends the file again.
                if problem.status == 400, pass.readingKey != nil { passes.forgetReading(id) }
                HangLog.shared.note("sherlane sync: ticket not taken (\(problem.code ?? String(problem.status)))")
            }
        }
        let tripLinks = self.state(.trips).links
        for key in plan.adopt {
            guard let ticketId = Int(key) else { continue }
            let ticket = try await SherlaneTicketService.get(id: ticketId)
            let localId = SherlaneSyncPlan.uuidKey(ticket.clientId).flatMap { passes.pass($0) == nil ? $0 : nil } ?? UUID().uuidString
            var pass = SherlaneTicketMapping.pass(from: ticket, id: localId)
            if let journey = ticket.journeyId, let trip = tripLinks.first(where: { $0.value == String(journey) })?.key {
                pass.tripId = trip
            }
            let files = await accountFiles(ticket, pass: &pass)
            let saved = try await passes.add(pass, document: files?.data, kind: files?.kind, page: 0)
            state.links[saved.id] = key
            if let journey = ticket.journeyId { state.trips[key] = String(journey) }
        }
        try await syncTicketTrips(passes, state: &state, byKey: byKey, tripLinks: tripLinks)
        saveTicketState(SherlaneTicketSyncPlan.rebased(state))
    }

    /// Puts one ticket of this iPhone on the account: its file first (the original as imported, else the shown PDF or
    /// image), then the ticket naming that upload. A checked AI reading names its own upload. A file the account refuses
    /// (too large, its upload quota) leaves the ticket without its file, said by the source Manual.
    private func createOnAccount(_ pass: TicketPass, _ passes: PassStore) async throws -> SherlaneImportedTicket {
        var pass = pass
        if pass.timeZone == nil {
            // The times were read or typed in the phone's zone; the ticket keeps that zone from now on.
            pass.timeZone = TimeZone.current.identifier
            passes.update(pass)
        }
        let zone = pass.displayZone
        let source = pass.importSource
        var blobKey: String?
        if let key = pass.readingKey, pass.readingChecked == true {
            blobKey = key
        } else if let file = passes.accountFile(pass) {
            do {
                let upload = try await SherlaneTicketService.upload(file.data, fileName: file.name, mimeType: file.mime, asyncReading: false)
                blobKey = upload.key(forPage: file.page)
            } catch let problem as ApiProblem where [400, 409, 413, 415].contains(problem.status) {
                HangLog.shared.note("sherlane sync: ticket file not taken (\(problem.code ?? String(problem.status)))")
            }
        }
        return try await SherlaneTicketService.create(SherlaneTicketMapping.createRequest(pass, zone: zone, blobKey: blobKey, source: source))
    }

    /// The files of an account ticket for this iPhone: the checked image of its code when Publit cannot draw the code
    /// again, else the original PDF or image. A file that cannot be fetched now leaves the ticket without it (the ticket
    /// then says "Ticket image unavailable"); its details and code still come.
    private func accountFiles(_ ticket: SherlaneImportedTicket, pass: inout TicketPass) async -> (data: Data, kind: TicketPass.Document.Kind)? {
        guard ticket.filesRemovedAt == nil else { return nil }
        if (ticket.gateKind ?? 0) > 0, pass.barcode?.format.canRedraw != true,
           let png = try? await SherlaneTicketService.code(id: ticket.id), !png.isEmpty {
            if var code = pass.barcode {
                code.region = TicketPass.Barcode.Region(x: 0, y: 0, width: 1, height: 1)
                pass.barcode = code
            }
            return (png, .image)
        }
        guard let type = ticket.sourceFileContentType?.lowercased(), type == "application/pdf" || type.hasPrefix("image/"),
              let data = try? await SherlaneTicketService.file(id: ticket.id), !data.isEmpty,
              data.count <= PassStore.maxDocumentBytes else { return nil }
        return (data, type == "application/pdf" ? .pdf : .image)
    }

    /// Which saved trip each linked ticket is on, both ways (`journeys/{id}/tickets`). A ticket whose trip is not on the
    /// account (not synced) is left as it is.
    private func syncTicketTrips(_ passes: PassStore, state: inout SherlaneTicketSyncState, byKey: [String: SherlaneImportedTicket],
                                 tripLinks: [String: String]) async throws {
        for (passId, key) in state.links {
            guard let pass = passes.pass(passId), let ticketId = Int(key) else { continue }
            let account = byKey[key]?.journeyId.map(String.init)
            var here: String?
            if let tripId = pass.tripId {
                guard let journey = tripLinks[tripId] else { continue }
                here = journey
            }
            switch SherlaneTicketSyncPlan.tripMove(here: here, account: account, base: state.trips[key]) {
            case .none:
                state.trips[key] = account
            case .push(let add, let remove):
                do {
                    if let add, let journeyId = Int(add) {
                        try await SherlaneTicketService.addToTrip(journeyId: journeyId, ticketId: ticketId)
                    } else if let remove, let journeyId = Int(remove) {
                        try await SherlaneTicketService.removeFromTrip(journeyId: journeyId, ticketId: ticketId)
                    }
                    state.trips[key] = add
                } catch let problem as ApiProblem where [400, 404, 409].contains(problem.status) {
                    // A usual route or a cancelled trip takes no tickets; the link stays here only.
                    HangLog.shared.note("sherlane sync: ticket trip not taken (\(problem.code ?? String(problem.status)))")
                    state.trips[key] = account
                }
            case .pull(let journey):
                var changed = pass
                if let journey {
                    guard let trip = tripLinks.first(where: { $0.value == journey })?.key else { continue }
                    changed.tripId = trip
                } else {
                    changed.tripId = nil
                }
                passes.update(changed)
                state.trips[key] = journey
            }
        }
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

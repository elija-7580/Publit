// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import Observation

/// A usual route (owner, 2026-12-09): a route ridden again and again, with no date. It lives on this iPhone and works signed
/// out; signed in, it is copied to and from the account as a journey of kind `usual` (`SherlaneSync`). It holds the route's
/// legs as planned (times are only a pattern: each check moves them to the next leave time), an optional weekly schedule,
/// and the price at the time it was saved, which later prices are compared with.
struct UsualRoute: Codable, Identifiable, Equatable, Sendable {
    /// A UUID; sent to the account as the journey's `clientId`.
    let id: String
    var name: String
    var legs: [SherlaneLeg]
    var schedule: SherlaneUsualSchedule?
    var priceSnapshot: SherlanePriceResponse?
    var createdAt: Date
    var updatedAt: Date
    /// Changed here (name, schedule or price snapshot) since it was last sent to the account.
    var changedSinceSync: Bool? = nil

    var transitLegs: [SherlaneLeg] { legs.filter(\.isTransit) }
    var lineLabels: [String] { transitLegs.map(UsualRouteRules.lineLabel) }
    var fromName: String? { transitLegs.first?.fromStopName ?? transitLegs.first?.fromName ?? legs.first?.fromName }
    var toName: String? { transitLegs.last?.toStopName ?? transitLegs.last?.toName ?? legs.last?.toName }
    var summary: String { UsualRouteRules.summary(lineLabels: lineLabels, from: fromName, to: toName) }
    /// The zone the leave time is in: the first transit leg's. Nil when unknown (the route then gets no checks).
    var zone: TimeZone? { UsualRouteSchedule.zone(of: legs) }
}

/// The usual routes on this iPhone, at most 10, in `usual-routes.json` beside the saved trips.
@MainActor
@Observable
final class UsualRouteStore {
    static let shared = UsualRouteStore()

    private(set) var routes: [UsualRoute] = []
    @ObservationIgnored private let file: JSONFile<[UsualRoute]>

    init(directory: URL? = nil) {
        file = JSONFile(name: "usual-routes.json", directory: directory)
        routes = file.loadList() ?? []
    }

    var isFull: Bool { routes.count >= UsualRouteRules.limit }

    func route(_ id: String) -> UsualRoute? { routes.first { $0.id == id } }

    /// Adds a route. False when 10 are kept already (`USUAL_ROUTE_LIMIT`) or the route has no transit leg.
    @discardableResult
    func add(_ route: UsualRoute) -> Bool {
        guard !isFull, !route.transitLegs.isEmpty, !routes.contains(where: { $0.id == route.id }) else { return false }
        routes.append(route)
        persist()
        return true
    }

    /// A route from a planned or saved trip. Nil when the trip has no ride, or 10 routes are kept already.
    @discardableResult
    func add(name: String, itinerary: Itinerary, schedule: SherlaneUsualSchedule?, priceSnapshot: SherlanePriceResponse?,
             now: Date = .now) -> UsualRoute? {
        let route = UsualRoute(id: UUID().uuidString.lowercased(), name: name,
                               legs: itinerary.legs.map { SherlaneLeg($0, withPath: true) },
                               schedule: schedule, priceSnapshot: priceSnapshot, createdAt: now, updatedAt: now,
                               changedSinceSync: true)
        return add(route) ? route : nil
    }

    /// A change made here: it is sent to the account at the next sync.
    func update(_ id: String, now: Date = .now, _ change: (inout UsualRoute) -> Void) {
        guard let i = routes.firstIndex(where: { $0.id == id }) else { return }
        var route = routes[i]
        change(&route)
        route.updatedAt = now
        route.changedSinceSync = true
        guard route != routes[i] else { return }
        routes[i] = route
        persist()
    }

    func remove(_ id: String) {
        routes.removeAll { $0.id == id }
        persist()
    }

    // MARK: Sync (`SherlaneSync` only)

    /// A route the account holds that this iPhone does not. False when 10 are kept already.
    @discardableResult
    func adopt(_ route: UsualRoute) -> Bool {
        var copy = route
        copy.changedSinceSync = false
        return add(copy)
    }

    /// The account's name and schedule for a route not changed here since the last sync (another phone changed it).
    func applyFromAccount(_ id: String, name: String, schedule: SherlaneUsualSchedule?) {
        guard let i = routes.firstIndex(where: { $0.id == id }), routes[i].changedSinceSync != true else { return }
        guard routes[i].name != name || routes[i].schedule != schedule else { return }
        routes[i].name = name
        routes[i].schedule = schedule
        persist()
    }

    func markSynced(_ id: String) {
        guard let i = routes.firstIndex(where: { $0.id == id }), routes[i].changedSinceSync == true else { return }
        routes[i].changedSinceSync = false
        persist()
    }

    private func persist() {
        file.saveInBackground(routes)
    }
}

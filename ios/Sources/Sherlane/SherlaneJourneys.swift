// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// `JourneyKind` as the server writes it: an enum without a string converter is a number (Dated = 0, Usual = 1).
enum SherlaneJourneyKind {
    static let dated = 0
    static let usual = 1
}

/// `JourneyResponse`, the fields Publit reads. Status is `JourneyStatus` as a number (Planned 0, Active 1, Completed 2, Cancelled 3).
struct SherlaneJourney: Decodable, Identifiable, Equatable, Sendable {
    let id: Int
    let clientId: String?
    let name: String
    let notes: String?
    let status: Int?
    let startsAt: String?
    let endsAt: String?
    let routeLegs: [SherlaneLeg]?
    let kind: Int?
    let usualSchedule: SherlaneUsualSchedule?
    let createdAt: String?
    let updatedAt: String?

    var isUsual: Bool { kind == SherlaneJourneyKind.usual }
}

/// `CreateJourneyRequest`, the fields Publit sends. `clientId` is the device's own id for the trip (its UUID): a retried create
/// returns the existing journey instead of a second copy.
struct SherlaneCreateJourney: Encodable, Equatable, Sendable {
    let clientId: String?
    let name: String
    let notes: String?
    let routeLegs: [SherlaneLeg]?
    let kind: Int?
    let schedule: SherlaneUsualSchedule?
}

/// `UpdateJourneyRequest`: a rename, and the usual route's schedule (or its removal). Only the fields given are changed.
struct SherlaneUpdateJourney: Encodable, Equatable, Sendable {
    let name: String?
    let schedule: SherlaneUsualSchedule?
    let clearSchedule: Bool?
}

/// The paged list (`PagedResult<JourneyResponse>`); only its rows are used.
private struct SherlaneJourneyPage: Decodable {
    let data: [SherlaneJourney]
}

/// Saved trips on the account: `journeys` routes. Every call carries the account's token (`SherlaneClient`).
enum SherlaneJourneyService {
    /// The account's dated trips (`kind` omitted), or its usual routes (`kind=1`). Up to 500 a call, the server's maximum.
    static func list(usual: Bool) async throws -> [SherlaneJourney] {
        var query = [URLQueryItem(name: "perPage", value: "500")]
        if usual {
            query.append(URLQueryItem(name: "kind", value: String(SherlaneJourneyKind.usual)))
        }
        let page: SherlaneJourneyPage = try await SherlaneClient.shared.get("journeys", query: query)
        return page.data
    }

    static func create(_ request: SherlaneCreateJourney) async throws -> SherlaneJourney {
        try await SherlaneClient.shared.post("journeys", body: request)
    }

    static func update(id: Int, _ request: SherlaneUpdateJourney) async throws -> SherlaneJourney {
        try await SherlaneClient.shared.patch("journeys/\(id)", body: request)
    }

    static func delete(id: Int) async throws {
        try await SherlaneClient.shared.delete("journeys/\(id)")
    }
}

/// What to do so the device's saved trips and the account's agree. A pure plan; `SherlaneJourneyService` carries it out.
///
/// The rules kept from the MAUI app (`JourneySyncService`): a trip is matched by its id as the server's `ClientId`, so a repeat
/// create never makes a copy; a device trip is pushed once; a server trip is added to the device only when it has legs and the
/// device does not hold it; a trip deleted on the device deletes its server copy; nothing is overwritten from the server.
enum SherlaneJourneySync {
    /// A device trip as the plan sees it. `id` is the trip's id, which is the UUID the server stores as its `ClientId`.
    struct LocalTrip: Equatable, Sendable {
        let id: String
        let hasLegs: Bool
    }

    struct Plan: Equatable, Sendable {
        /// Device trip ids to create on the server.
        var create: [String] = []
        /// Server journey ids to add to the device.
        var adopt: [Int] = []
        /// Server journey ids to delete: the device deleted their trip.
        var deleteRemote: [Int] = []
        /// Device trip ids that are not UUIDs, so no server copy can be matched to them. They stay on the device only.
        var unlinked: [String] = []
    }

    static func plan(local: [LocalTrip], server: [SherlaneJourney], deletedLocally: Set<String>) -> Plan {
        var plan = Plan()
        let localKeys = Set(local.compactMap { key(of: $0.id) })
        let deletedKeys = Set(deletedLocally.compactMap { key(of: $0) })

        // Server trips by their ClientId. Usual routes never sync with the device trips, so they are left out.
        var serverByKey: [String: SherlaneJourney] = [:]
        for journey in server where !journey.isUsual {
            if let clientId = journey.clientId.flatMap({ key(of: $0) }) {
                serverByKey[clientId] = journey
            }
        }

        for trip in local {
            guard let k = key(of: trip.id) else {
                plan.unlinked.append(trip.id)
                continue
            }
            if serverByKey[k] == nil, trip.hasLegs {
                plan.create.append(trip.id)
            }
        }

        for journey in server where !journey.isUsual {
            let k = journey.clientId.flatMap { key(of: $0) }
            if let k, deletedKeys.contains(k) {
                plan.deleteRemote.append(journey.id)
            } else if let k, localKeys.contains(k) {
                continue
            } else if !(journey.routeLegs ?? []).isEmpty {
                plan.adopt.append(journey.id)
            }
        }
        return plan
    }

    /// The lower-case UUID text of an id, or nil when it is not a UUID.
    static func key(of id: String) -> String? {
        UUID(uuidString: id)?.uuidString.lowercased()
    }
}

/// Applies the sync plan for a signed-in rider and creates or changes usual routes. Runs only with a session; without one every
/// call is a no-op and the trips stay on the device.
@MainActor
enum SherlaneJourneySyncRunner {
    /// Pushes the device's dated trips the server does not hold, and deletes the server copies of trips deleted here. Returns the
    /// plan it carried out, or nil when signed out or when the list could not be read (nothing is changed then).
    @discardableResult
    static func sync(trips: [SavedTrip], deletedLocally: Set<String>) async -> SherlaneJourneySync.Plan? {
        guard SherlaneAuth.shared.isSignedIn else { return nil }
        guard let server = try? await SherlaneJourneyService.list(usual: false) else { return nil }
        let local = trips.map { SherlaneJourneySync.LocalTrip(id: $0.id, hasLegs: !$0.itinerary.legs.isEmpty) }
        let plan = SherlaneJourneySync.plan(local: local, server: server, deletedLocally: deletedLocally)
        for id in plan.create {
            guard let trip = trips.first(where: { $0.id == id }) else { continue }
            let request = SherlaneCreateJourney(
                clientId: SherlaneJourneySync.key(of: id),
                name: trip.title,
                notes: nil,
                routeLegs: trip.itinerary.legs.map { SherlaneLeg($0) },
                kind: nil,
                schedule: nil)
            _ = try? await SherlaneJourneyService.create(request)
        }
        for id in plan.deleteRemote {
            try? await SherlaneJourneyService.delete(id: id)
        }
        return plan
    }

    /// Saves a usual route (no tickets, no dates) with its weekly schedule, then schedules its checks in the first transit leg's zone.
    static func saveUsualRoute(name: String, legs: [SherlaneLeg], schedule: SherlaneUsualSchedule) async throws -> SherlaneJourney {
        let request = SherlaneCreateJourney(
            clientId: nil,
            name: name,
            notes: nil,
            routeLegs: legs,
            kind: SherlaneJourneyKind.usual,
            schedule: schedule)
        let saved = try await SherlaneJourneyService.create(request)
        await SherlaneUsualNotifier.reschedule(route: saved, zone: zone(of: legs))
        return saved
    }

    /// The zone of the first transit leg (the place the schedule's leave time is in), or the phone's zone when none names one.
    static func zone(of legs: [SherlaneLeg]) -> TimeZone {
        let named = legs.first(where: { $0.isTransit })?.fromTimeZone ?? legs.first?.fromTimeZone
        return named.flatMap { TimeZone(identifier: $0) } ?? .current
    }
}

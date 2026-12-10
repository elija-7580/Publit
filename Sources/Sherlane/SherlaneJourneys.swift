// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// `JourneyKind` as the server writes it: an enum without a string converter is a number (Dated = 0, Usual = 1).
enum SherlaneJourneyKind {
    static let dated = 0
    static let usual = 1
}

/// A usual route's weekly schedule (`UsualScheduleDto`): weekdays as a bitmask (Monday 1 … Sunday 64), the wall-clock time the
/// rider usually leaves ("HH:mm", in the first transit leg's zone), the lead before it (30, 60 or 120 minutes), and whether
/// the phone notifies about changes.
struct SherlaneUsualSchedule: Codable, Equatable, Hashable, Sendable {
    var days: Int
    var leaveAt: String
    var leadMinutes: Int
    var notify: Bool
}

/// `JourneyResponse`, the fields Publit reads. A list leaves `routeLegs` empty for dated trips (the server fills them on
/// get-by-id); a usual list carries them and the schedule.
struct SherlaneJourney: Decodable, Identifiable, Equatable, Sendable {
    let id: Int
    let clientId: String?
    let name: String
    let notes: String?
    let routeLegs: [SherlaneLeg]?
    let priceSnapshot: SherlanePriceResponse?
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
    let priceSnapshot: SherlanePriceResponse?
    let kind: Int?
    let schedule: SherlaneUsualSchedule?
}

/// `UpdateJourneyRequest`: a rename, and the usual route's schedule (or its removal). Only the fields given are changed.
struct SherlaneUpdateJourney: Encodable, Equatable, Sendable {
    let name: String?
    let schedule: SherlaneUsualSchedule?
    let clearSchedule: Bool?
}

/// The paged list (`PagedResult<JourneyResponse>`); only its rows and the page count are used.
private struct SherlaneJourneyPage: Decodable {
    let data: [SherlaneJourney]
    let hasNextPage: Bool?
}

/// Saved trips and usual routes on the account: `journeys` routes. Every call carries the account's token (`SherlaneClient`).
enum SherlaneJourneyService {
    /// The account's dated trips, or its usual routes. Every page, 500 a page (the server's maximum).
    static func list(usual: Bool) async throws -> [SherlaneJourney] {
        var all: [SherlaneJourney] = []
        var page = 1
        while true {
            var query = [URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "perPage", value: "500")]
            if usual { query.append(URLQueryItem(name: "kind", value: "Usual")) }
            let answer: SherlaneJourneyPage = try await SherlaneClient.shared.get("journeys", query: query)
            all += answer.data
            guard answer.hasNextPage == true, page < 20 else { break }
            page += 1
        }
        return all
    }

    /// One journey with its legs and price snapshot.
    static func get(id: Int) async throws -> SherlaneJourney {
        try await SherlaneClient.shared.get("journeys/\(id)")
    }

    static func create(_ request: SherlaneCreateJourney) async throws -> SherlaneJourney {
        try await SherlaneClient.shared.post("journeys", body: request)
    }

    static func update(id: Int, _ request: SherlaneUpdateJourney) async throws -> SherlaneJourney {
        try await SherlaneClient.shared.patch("journeys/\(id)", body: request)
    }

    /// `PUT journeys/{id}/price-snapshot`: the price a usual route is compared with from now on.
    static func updatePriceSnapshot(id: Int, _ snapshot: SherlanePriceResponse) async throws {
        let _: SherlaneJourney = try await SherlaneClient.shared.put("journeys/\(id)/price-snapshot", body: snapshot)
    }

    static func delete(id: Int) async throws {
        try await SherlaneClient.shared.delete("journeys/\(id)")
    }
}

/// A saved stop on the account (`FavouriteStopResponse`). Kind is `FavouriteStopKind`: Stop 0, Dock 1.
struct SherlaneFavouriteStop: Decodable, Identifiable, Equatable, Sendable {
    let id: Int
    let stationOnestopId: String
    let stationId: Int
    let name: String
    let kind: Int?
}

/// `CreateFavouriteStopRequest`. The station ids are the map's own (`stationOnestopId` is its permanent GlobalId), and a
/// row is only made when the map gave both.
struct SherlaneCreateFavouriteStop: Encodable, Equatable, Sendable {
    let stationOnestopId: String
    let stationId: Int
    let name: String
    let kind: Int
}

/// Favourite stops on the account. A rider signed out keeps the device's own favourites (`FavoritesStore`).
enum SherlaneFavouriteStops {
    static let stopKind = 0

    static func list() async throws -> [SherlaneFavouriteStop] {
        try await SherlaneClient.shared.get("favouritestops")
    }

    /// Adds a stop; idempotent on the server, which answers the row (a new one, or the one already there).
    static func add(_ request: SherlaneCreateFavouriteStop) async throws -> SherlaneFavouriteStop {
        try await SherlaneClient.shared.post("favouritestops", body: request)
    }

    static func remove(id: Int) async throws {
        try await SherlaneClient.shared.delete("favouritestops/\(id)")
    }
}

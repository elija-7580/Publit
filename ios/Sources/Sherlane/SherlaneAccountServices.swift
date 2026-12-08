// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// `FeedbackRequest` (Ballast.Feedback) as Publit sends it. The message is required; the rest is optional.
struct SherlaneFeedbackRequest: Encodable, Equatable, Sendable {
    let message: String
    let subject: String?
    let email: String?
    let category: String?
    let appVersion: String?
    let platform: String?
}

/// Feedback to SherlaneAPI. Anonymous on the server, so no token is sent. The map's report handoff opens this with the station
/// named in the subject (`SherlaneFeedback.stationSubject`).
enum SherlaneFeedback {
    static func send(_ request: SherlaneFeedbackRequest) async throws {
        try await SherlaneClient.shared.postVoid("feedback", body: request, authorized: false)
    }

    /// A crash report the rider chose to send (`PendingCrashReportSheet`): category "Crash", no address.
    static func sendCrash(text: String) async throws {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        try await send(SherlaneFeedbackRequest(
            message: text,
            subject: "Crash",
            email: nil,
            category: "Crash",
            appVersion: version,
            platform: "ios"))
    }

    /// The subject for a report about a station, or nil when the station has no name.
    static func stationSubject(name: String?) -> String? {
        guard let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return "Station: \(name)"
    }
}

/// A saved stop or bike dock on the account (`FavouriteStopResponse`). Kind is `FavouriteStopKind`: Stop 0, Dock 1.
struct SherlaneFavouriteStop: Decodable, Identifiable, Equatable, Sendable {
    let id: Int
    let stationOnestopId: String
    let stationId: Int
    let name: String
    let kind: Int?
}

/// `CreateFavouriteStopRequest`. The station ids are the map's own, and the rows are only made when the map gave both.
struct SherlaneCreateFavouriteStop: Encodable, Equatable, Sendable {
    let stationOnestopId: String
    let stationId: Int
    let name: String
    let kind: Int
}

/// Favourite stops on the account. A rider signed out keeps the device's own favourites (`FavoritesStore`) instead.
enum SherlaneFavouriteStops {
    static let stopKind = 0
    static let dockKind = 1

    static func list() async throws -> [SherlaneFavouriteStop] {
        try await SherlaneClient.shared.get("favouritestops")
    }

    static func add(_ request: SherlaneCreateFavouriteStop) async throws {
        try await SherlaneClient.shared.postVoid("favouritestops", body: request)
    }

    static func remove(id: Int) async throws {
        try await SherlaneClient.shared.delete("favouritestops/\(id)")
    }
}

/// `AppVersionResponse` (Ballast.AppUpdates), the two build numbers Publit reads.
struct SherlaneAppVersionReply: Decodable, Equatable, Sendable {
    let latestBuild: Int
    let minimumBuild: Int
}

/// The update notice. A build below the minimum is told it must update; a build below the latest is told an update exists.
/// Nothing is blocked on the phone: the notice is a banner only.
enum SherlaneUpdateNotice: Equatable, Sendable {
    case required
    case available
}

enum SherlaneAppVersion {
    /// The notice for `currentBuild` against the server's numbers, or nil when the build is current. A minimum of 0 means none.
    static func notice(for reply: SherlaneAppVersionReply, currentBuild: Int) -> SherlaneUpdateNotice? {
        if reply.minimumBuild > 0, currentBuild < reply.minimumBuild { return .required }
        if reply.latestBuild > currentBuild { return .available }
        return nil
    }

    /// This build's number (`CFBundleVersion`), or 0 when it cannot be read.
    static var currentBuild: Int {
        Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0
    }

    /// Asks SherlaneAPI for the numbers (`GET app/version`, anonymous) and returns the notice. Any failure returns nil: a server
    /// problem never says anything wrong to a rider.
    static func check() async -> SherlaneUpdateNotice? {
        guard let reply: SherlaneAppVersionReply = try? await SherlaneClient.shared.get(
            "app/version", query: [URLQueryItem(name: "platform", value: "ios")]) else { return nil }
        return notice(for: reply, currentBuild: currentBuild)
    }
}

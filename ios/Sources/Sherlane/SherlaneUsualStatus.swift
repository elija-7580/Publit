// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import UserNotifications

/// `UsualRouteLegRequest` (TransitGraphAPI). `operatorGlobalId` is required by the map; a leg without it cannot be asked.
struct SherlaneUsualLegRequest: Encodable, Equatable, Sendable {
    let operatorGlobalId: String
    let routeShortName: String?
    let tripShortName: String?
    let fromStationGlobalId: String?
    let toStationGlobalId: String?
    let fromName: String?
    let toName: String?
    let routeType: Int?
}

/// `UsualRouteStatusRequest`: the window to check, as UTC strings with a `Z`.
struct SherlaneUsualStatusRequest: Encodable, Equatable, Sendable {
    let fromUtc: String
    let toUtc: String
    let legs: [SherlaneUsualLegRequest]
}

/// `UsualRouteStatusResponse`, the fields the change check reads. Each state is a string (`UsualRouteLineState`,
/// `UsualRouteStationState`); an absent value is read as not asked, never as a change.
struct SherlaneUsualStatusReply: Decodable, Equatable, Sendable {
    let checkedAt: String?
    let legs: [SherlaneUsualLegStatus]?
    let liveDataAgencies: [String]?
}

struct SherlaneUsualLegStatus: Decodable, Equatable, Sendable {
    let lineState: String?
    let fromStation: SherlaneUsualStationStatus?
    let toStation: SherlaneUsualStationStatus?
}

struct SherlaneUsualStationStatus: Decodable, Equatable, Sendable {
    let state: String?
    let globalId: String?
    let successorGlobalId: String?
    let successorName: String?
}

enum SherlaneUsualStatus {
    /// The request for a route's transit legs over `from`…`to`, or nil when a transit leg has no agency id (nothing can be asked then).
    static func request(for route: SherlaneJourney, from: Date, to: Date) -> SherlaneUsualStatusRequest? {
        let transit = (route.routeLegs ?? []).filter { $0.isTransit }
        guard !transit.isEmpty else { return nil }
        var legs: [SherlaneUsualLegRequest] = []
        for leg in transit {
            guard let operatorId = leg.operatorGlobalId, !operatorId.isEmpty else { return nil }
            legs.append(SherlaneUsualLegRequest(
                operatorGlobalId: operatorId,
                routeShortName: leg.routeShortName,
                tripShortName: leg.tripShortName,
                fromStationGlobalId: leg.fromStationGlobalId,
                toStationGlobalId: leg.toStationGlobalId,
                fromName: leg.fromName,
                toName: leg.toName,
                routeType: nil))
        }
        return SherlaneUsualStatusRequest(fromUtc: SherlaneDates.string(from), toUtc: SherlaneDates.string(to), legs: legs)
    }

    /// Asks the map (`POST journeys/usual-status`, anonymous on the map through the app session). Throws on any failure.
    static func check(_ request: SherlaneUsualStatusRequest) async throws -> SherlaneUsualStatusReply {
        try await TransitGraphClient.shared.post("journeys/usual-status", body: request)
    }

    /// A text that changes only when a line or a station of the route changes. Empty when all is as it was planned:
    /// a line not asked, found, or a station still active is not a change.
    static func changeSignature(_ reply: SherlaneUsualStatusReply) -> String {
        var parts: [String] = []
        for (index, leg) in (reply.legs ?? []).enumerated() {
            if let line = leg.lineState, line != "Found", line != "NotAsked" {
                parts.append("\(index):line:\(line)")
            }
            for (side, station) in [("from", leg.fromStation), ("to", leg.toStation)] {
                if let state = station?.state, !["Active", "NotAsked", "Unknown"].contains(state) {
                    parts.append("\(index):\(side):\(state):\(station?.successorGlobalId ?? "")")
                }
            }
        }
        return parts.joined(separator: "|")
    }

    /// Tells the rider once about a change of `route` (`SherlaneUsualChangeLedger`), by a local notification now.
    /// Returns true when a notification was made.
    @discardableResult
    static func notifyIfChanged(route: SherlaneJourney, reply: SherlaneUsualStatusReply,
                                center: UNUserNotificationCenter = .current()) async -> Bool {
        let signature = changeSignature(reply)
        guard !signature.isEmpty, route.usualSchedule?.notify == true else { return false }
        guard SherlaneUsualChangeLedger.markIfNew(routeID: route.id, signature: signature) else { return false }
        let content = UNMutableNotificationContent()
        content.title = route.name
        content.body = L10n.t("Your usual route has a change. Open it to see what.")
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "sherlane.usual.change.\(route.id).\(abs(signature.hashValue))",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false))
        try? await center.add(request)
        return true
    }
}

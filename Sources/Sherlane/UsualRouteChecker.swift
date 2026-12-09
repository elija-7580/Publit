// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

// MARK: - The map's usual-status contract (TransitGraphAPI `POST journeys/usual-status`)

/// `UsualRouteLegRequest`. `operatorGlobalId` is required by the map; a leg without it is not asked.
struct UsualStatusLegRequest: Encodable, Equatable, Sendable {
    let operatorGlobalId: String
    let routeShortName: String?
    let tripShortName: String?
    let fromStationGlobalId: String?
    let toStationGlobalId: String?
    let fromName: String?
    let toName: String?
}

/// `UsualRouteStatusRequest`: the window to check, as UTC with a `Z` (at most 36 hours, at most 8 legs).
struct UsualStatusRequest: Encodable, Equatable, Sendable {
    let fromUtc: String
    let toUtc: String
    let legs: [UsualStatusLegRequest]
}

struct UsualStatusReply: Decodable, Sendable {
    let checkedAt: String?
    let legs: [UsualStatusLegReply]?
}

struct UsualStatusLegReply: Decodable, Sendable {
    struct Station: Decodable, Sendable {
        let state: String?
        let successorName: String?
    }

    struct AlertReply: Decodable, Sendable {
        let header: String?
        let description: String?
        let sourceName: String?
        let origin: String?
        let activeUntilUtc: String?
    }

    struct GeneralWarning: Decodable, Sendable {
        let sentence: String?
        let header: String?
    }

    struct ReadNotice: Decodable, Sendable {
        let header: String?
        let quotes: [String]?
        let effect: String?
    }

    struct Cancellations: Decodable, Sendable {
        let cancelledTrips: Int
        let scheduledTrips: Int
        let observableTrips: Int
        let source: String?
    }

    let operatorName: String?
    let lineState: String?
    let fromStation: Station?
    let toStation: Station?
    let alertsChecked: Bool?
    let alerts: [AlertReply]?
    let generalWarnings: [GeneralWarning]?
    let readNotices: [ReadNotice]?
    let cancellations: Cancellations?
}

/// The status of a usual route's check: the card's lines and the notifiable items, or why it failed (never "no changes").
struct UsualStatusCheck: Equatable, Sendable {
    let ok: Bool
    let lines: [UsualStatusLine]
    let items: [UsualCheckItem]
    let checkedAt: Date?
}

/// The price check: the new answer and the tickets whose price changed since the save. `ok` is false when it failed.
struct UsualPriceCheck: Equatable, Sendable {
    let ok: Bool
    let answer: SherlanePriceResponse?
    let changes: [UsualPriceChange]
}

/// The status and price checks of a usual route. The card and the background check share it, so both ask the same
/// questions and read the same answers. Each check fails on its own; a failure is never reported as a clear route.
enum UsualRouteChecker {
    /// The most legs the map checks in one call.
    static let legLimit = 8
    /// The longest window the map accepts.
    static let maxWindow: TimeInterval = 36 * 3600

    /// The request for a route's checkable legs over `from`…`to`, or nil when no leg can be checked.
    static func request(_ route: UsualRoute, from: Date, to: Date) -> UsualStatusRequest? {
        let legs = route.transitLegs.filter(UsualRouteRules.isCheckable).prefix(legLimit).map { leg in
            UsualStatusLegRequest(operatorGlobalId: leg.operatorGlobalId ?? "", routeShortName: leg.routeShortName,
                                  tripShortName: leg.tripShortName, fromStationGlobalId: leg.fromStationGlobalId,
                                  toStationGlobalId: leg.toStationGlobalId, fromName: leg.fromStopName ?? leg.fromName,
                                  toName: leg.toStopName ?? leg.toName)
        }
        guard !legs.isEmpty else { return nil }
        let end = min(to, from.addingTimeInterval(maxWindow))
        return UsualStatusRequest(fromUtc: SherlaneDates.string(from), toUtc: SherlaneDates.string(max(end, from.addingTimeInterval(60))),
                                  legs: Array(legs))
    }

    /// The status of a route over `from`…`to`. A leg the map cannot check is said to be not checked; no call is made when no
    /// leg can be checked.
    static func status(_ route: UsualRoute, now: Date, from: Date, to: Date,
                       client: TransitGraphClient = .shared) async -> UsualStatusCheck {
        let transit = route.transitLegs
        guard !transit.isEmpty else {
            let text = L10n.t("This route has no ride to check.")
            return UsualStatusCheck(ok: false, lines: [UsualStatusLine(text: text, warning: true)], items: [], checkedAt: nil)
        }
        guard let request = request(route, from: from, to: to) else {
            let facts = facts(route, reply: nil)
            return UsualStatusCheck(ok: true, lines: UsualRouteRules.statusLines(facts), items: [], checkedAt: now)
        }
        do {
            let reply: UsualStatusReply = try await client.post("journeys/usual-status", body: request)
            let facts = facts(route, reply: reply)
            let checked = reply.checkedAt.flatMap(SherlaneDates.parse) ?? now
            return UsualStatusCheck(ok: true, lines: UsualRouteRules.statusLines(facts),
                                    items: UsualRouteRules.items(facts, day: localDay(now, route.zone)), checkedAt: checked)
        } catch {
            let failed = UsualRouteRules.failedStatus(UsualRouteRules.lineLabel(transit[0]))
            return UsualStatusCheck(ok: false, lines: [failed], items: [], checkedAt: nil)
        }
    }

    /// The price at the route's next usual time (or now, with no schedule), compared with the saved price. A price unknown
    /// on either side is never a change.
    static func price(_ route: UsualRoute, now: Date) async -> UsualPriceCheck {
        guard !route.legs.isEmpty else { return UsualPriceCheck(ok: false, answer: nil, changes: []) }
        let target = route.zone.map { UsualRouteSchedule.pricingDeparture(now: now, zone: $0, schedule: route.schedule) } ?? now
        let legs = UsualRouteSchedule.retime(route.legs, firstStart: target)
        do {
            let answer = try await SherlaneFares.price(legs)
            let changes = UsualRouteRules.priceChanges(saved: UsualRouteRules.priceFacts(route.priceSnapshot),
                                                       now: UsualRouteRules.priceFacts(answer))
            return UsualPriceCheck(ok: true, answer: answer, changes: changes)
        } catch {
            return UsualPriceCheck(ok: false, answer: nil, changes: [])
        }
    }

    /// The facts of every transit leg, in order, with the map's answer for the legs it checked.
    static func facts(_ route: UsualRoute, reply: UsualStatusReply?) -> [UsualLegFact] {
        let transit = route.transitLegs
        let asked = Array(transit.filter(UsualRouteRules.isCheckable).prefix(legLimit))
        var askedIndex = 0
        var facts: [UsualLegFact] = []
        for leg in transit {
            var legReply: UsualStatusLegReply?
            if askedIndex < asked.count, asked[askedIndex] == leg {
                if let legs = reply?.legs, askedIndex < legs.count { legReply = legs[askedIndex] }
                askedIndex += 1
            }
            facts.append(fact(route, leg: leg, reply: legReply))
        }
        return facts
    }

    private static func fact(_ route: UsualRoute, leg: SherlaneLeg, reply: UsualStatusLegReply?) -> UsualLegFact {
        let label = UsualRouteRules.lineLabel(leg)
        let fromName = leg.fromStopName ?? leg.fromName
        let toName = leg.toStopName ?? leg.toName
        guard let reply else {
            return UsualLegFact(lineLabel: label, agencyName: agency(route, leg: leg, reply: nil), lineState: .notAsked,
                                from: station(nil, fromName), to: station(nil, toName), alertsChecked: false,
                                warnings: [], cancellations: nil)
        }
        var warnings: [String] = []
        let zone = leg.fromTimeZone.flatMap(TimeZone.init(identifier:)) ?? .current
        for alert in reply.alerts ?? [] {
            let line = alertLine(alert, zone: zone)
            warnings.append(alert.origin == "general" ? L10n.t("General warning, not a timetable change:") + " " + line : line)
        }
        for general in reply.generalWarnings ?? [] {
            let text = [general.sentence, general.header].compactMap { $0?.trimmingCharacters(in: .whitespaces) }
                .first { !$0.isEmpty } ?? L10n.t("Alert")
            warnings.append(L10n.t("General warning, not a timetable change:") + " " + text)
        }
        for notice in reply.readNotices ?? [] {
            let text = notice.header?.trimmingCharacters(in: .whitespaces).trimmedOrNil
                ?? notice.quotes?.first?.trimmingCharacters(in: .whitespaces).trimmedOrNil ?? L10n.t("Alert")
            warnings.append(L10n.t("Read by AI from a notice, may be wrong:") + " " + text)
        }
        let cancellations = reply.cancellations.map {
            UsualCancellationFact(cancelled: $0.cancelledTrips, scheduled: $0.scheduledTrips, observable: $0.observableTrips,
                                  source: $0.source?.trimmedOrNil ?? agency(route, leg: leg, reply: reply))
        }
        return UsualLegFact(lineLabel: label, agencyName: agency(route, leg: leg, reply: reply),
                            lineState: UsualLineState(rawValue: reply.lineState ?? "") ?? .notAsked,
                            from: station(reply.fromStation, fromName), to: station(reply.toStation, toName),
                            alertsChecked: reply.alertsChecked ?? false, warnings: warnings, cancellations: cancellations)
    }

    private static func alertLine(_ alert: UsualStatusLegReply.AlertReply, zone: TimeZone) -> String {
        let head = alert.header?.trimmingCharacters(in: .whitespaces).trimmedOrNil
            ?? alert.description?.trimmingCharacters(in: .whitespaces).trimmedOrNil ?? L10n.t("Alert")
        var until: String?
        if let end = alert.activeUntilUtc.flatMap(SherlaneDates.parse) {
            let formatter = DateFormatter()
            formatter.timeZone = zone
            formatter.setLocalizedDateFormatFromTemplate("d MMM")
            until = L10n.f("until %@", formatter.string(from: end))
        }
        return [head, alert.sourceName?.trimmedOrNil, until].compactMap { $0 }.joined(separator: " · ")
    }

    private static func station(_ reply: UsualStatusLegReply.Station?, _ name: String?) -> UsualStationFact? {
        guard let name, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        guard let reply else { return UsualStationFact(kind: .active, name: name) }
        return UsualStationFact(kind: UsualStationKind(rawValue: reply.state ?? "") ?? .unknown, name: name,
                                successorName: reply.successorName)
    }

    /// The agency a card line names: the map's name, else the live count's source, else an alert's source, else the saved
    /// price's operator, else nothing (never invented).
    private static func agency(_ route: UsualRoute, leg: SherlaneLeg, reply: UsualStatusLegReply?) -> String {
        if let name = reply?.operatorName?.trimmedOrNil { return name }
        if let source = reply?.cancellations?.source?.trimmedOrNil { return source }
        if let source = reply?.alerts?.compactMap({ $0.sourceName?.trimmedOrNil }).first { return source }
        guard let index = route.legs.firstIndex(of: leg) else { return "" }
        return route.priceSnapshot?.tickets?.first { $0.legIndexes?.contains(index) == true }?.operatorLabel ?? ""
    }

    /// The route's local day ("2026-12-09"), for the cancellation items. The phone's day when the route has no zone.
    static func localDay(_ now: Date, _ zone: TimeZone?) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = zone ?? .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: now)
    }
}

private extension String {
    var trimmedOrNil: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self }
}

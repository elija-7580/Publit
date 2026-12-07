// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// One ride or walk as the Sherlane servers read it: `PriceLegDto` for a price call, and `RouteLegDto` (the same fields plus the
/// planner's ids and the stored path) for a saved trip. Field names are the servers' camelCase names.
///
/// Times are kept as UTC ISO 8601 strings with a `Z`, because the servers read a `DateTime` with an offset into the phone's zone
/// (MAUI GT-377). The planner's own strings are normalised to that form by `normalised()`.
struct SherlaneLeg: Codable, Equatable, Sendable {
    /// The agency's GlobalId (`gt-…`). Pricing and the usual-route check need it; nil when the leg has none.
    var operatorGlobalId: String?
    var mode: String
    var isTransit: Bool
    var startTime: String
    var endTime: String
    var fromLat: Double
    var fromLon: Double
    var toLat: Double
    var toLon: Double
    var routeShortName: String?
    var routeLongName: String?
    var tripShortName: String?
    var fromName: String?
    var toName: String?
    var fromStopName: String?
    var toStopName: String?
    var fromStationGlobalId: String?
    var toStationGlobalId: String?
    var fromCountry: String?
    var toCountry: String?
    var fromTimeZone: String?
    var toTimeZone: String?
    var scheduledStartTime: String?
    var scheduledEndTime: String?
    /// The planner's trip id of the leg (`RouteLegDto.TripId`); nil for a walk.
    var tripId: String?
    var fromStopId: String?
    var toStopId: String?
    /// The stored line and stops as the client's JSON text (`RouteLegDto.Path`, at most 64 KB). Nil when not kept.
    var path: String?
    /// The shared-mobility dock a bike leg starts at (`RouteLegDto.RentalStationId`).
    var rentalStationId: Int?

    /// The start as an instant. Nil when the string is not an ISO 8601 date.
    var startDate: Date? { SherlaneDates.parse(startTime) }
    /// The end as an instant. Nil when the string is not an ISO 8601 date.
    var endDate: Date? { SherlaneDates.parse(endTime) }

    /// The same leg with every time written as UTC (`…Z`). A time that cannot be read is kept as it was.
    func normalised() -> SherlaneLeg {
        var copy = self
        copy.startTime = SherlaneDates.utc(startTime)
        copy.endTime = SherlaneDates.utc(endTime)
        copy.scheduledStartTime = scheduledStartTime.map(SherlaneDates.utc)
        copy.scheduledEndTime = scheduledEndTime.map(SherlaneDates.utc)
        return copy
    }
}

/// ISO 8601 for the wire: parse what the planner and the servers send, write UTC with a `Z`.
enum SherlaneDates {
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let writer: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return f
    }()

    /// The instant an ISO 8601 string names, with or without fractional seconds and any offset. Nil otherwise.
    static func parse(_ text: String) -> Date? {
        fractional.date(from: text) ?? plain.date(from: text)
    }

    /// `text` as UTC with a `Z` when it parses; the original text when it does not.
    static func utc(_ text: String) -> String {
        guard let date = parse(text) else { return text }
        return writer.string(from: date)
    }

    static func string(_ date: Date) -> String {
        writer.string(from: date)
    }
}

/// The planner's legs as the map page hands them over (`/__gtapp/journey?legs=`): a JSON array of flat camelCase legs. A leg
/// missing a required field fails the whole list (a throw), so nothing is priced or saved from a partial guess.
enum SherlaneHandoff {
    /// The legs of one itinerary. Throws on malformed JSON or a leg missing a required field.
    static func legs(fromJSON json: String) throws -> [SherlaneLeg] {
        let data = Data(json.utf8)
        return try JSONDecoder().decode([SherlaneLeg].self, from: data).map { $0.normalised() }
    }
}

extension SherlaneLeg {
    /// A planner leg from a saved or planned trip, in the servers' shape. The agency's GlobalId comes from the map's plan
    /// (`Leg.operatorGlobalId`) and each end's station GlobalId from the map's place (`Place.globalId`); a leg saved before the
    /// map gave them has nil, and pricing and the usual-route check then say so instead of guessing.
    init(_ leg: Leg) {
        self.init(
            operatorGlobalId: leg.operatorGlobalId,
            mode: leg.mode,
            isTransit: leg.isTransit,
            startTime: SherlaneDates.string(leg.startTime),
            endTime: SherlaneDates.string(leg.endTime),
            fromLat: leg.from.lat,
            fromLon: leg.from.lon,
            toLat: leg.to.lat,
            toLon: leg.to.lon,
            routeShortName: leg.routeShortName,
            routeLongName: leg.routeLongName,
            tripShortName: leg.tripShortName,
            fromName: leg.from.name,
            toName: leg.to.name,
            fromStopName: leg.from.name,
            toStopName: leg.to.name,
            fromStationGlobalId: leg.from.globalId,
            toStationGlobalId: leg.to.globalId,
            fromCountry: nil,
            toCountry: nil,
            fromTimeZone: leg.from.tz,
            toTimeZone: leg.to.tz,
            scheduledStartTime: SherlaneDates.string(leg.scheduledStartTime),
            scheduledEndTime: SherlaneDates.string(leg.scheduledEndTime),
            tripId: leg.tripId,
            fromStopId: leg.from.stopId,
            toStopId: leg.to.stopId,
            path: nil,
            rentalStationId: nil
        )
    }
}

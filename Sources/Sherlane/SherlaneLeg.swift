// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// One ride or walk as the Sherlane servers read it: `PriceLegDto` for a price call, and `RouteLegDto` (the same fields plus the
/// planner's ids and the stored path) for a saved trip or usual route. Field names are the servers' camelCase names.
///
/// Times are kept as UTC ISO 8601 strings with a `Z`, because the servers read a `DateTime` with an offset into the server's
/// zone otherwise.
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
    /// The stored line and stops as JSON text (`RouteLegDto.Path`, at most 64 KB, see `SherlaneLegPath`). Nil when not kept.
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

    /// The same leg moved in time by `shift` seconds (its scheduled times too). A time that cannot be read is kept.
    func shifted(by shift: TimeInterval) -> SherlaneLeg {
        func move(_ text: String) -> String {
            guard let date = SherlaneDates.parse(text) else { return text }
            return SherlaneDates.string(date.addingTimeInterval(shift))
        }
        var copy = self
        copy.startTime = move(startTime)
        copy.endTime = move(endTime)
        copy.scheduledStartTime = scheduledStartTime.map(move)
        copy.scheduledEndTime = scheduledEndTime.map(move)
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
        f.timeZone = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0)!
        return f
    }()

    /// The instant an ISO 8601 string names, with or without fractional seconds and any offset. A string without an offset
    /// (the server's `DateTime` of kind Unspecified) is read as UTC, as every server instant is. Nil otherwise.
    static func parse(_ text: String) -> Date? {
        if let date = fractional.date(from: text) ?? plain.date(from: text) { return date }
        // "2026-12-09T07:30:00" or with fractions, no zone: the servers' instants are UTC (CLAUDE.md, time rule 1).
        let trimmed = text.split(separator: ".").first.map(String.init) ?? text
        guard trimmed.count == 19 else { return nil }
        return plain.date(from: trimmed + "Z")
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

extension SherlaneLeg {
    /// A planner leg from a saved or planned trip, in the servers' shape. The agency's GlobalId comes from the map's plan
    /// (`Leg.operatorGlobalId`) and each end's station GlobalId from the map's place (`Place.globalId`); a leg saved before the
    /// map gave them has nil, and pricing and the usual-route check then say so instead of guessing. `withPath` keeps the
    /// leg's line and stops (`SherlaneLegPath`), for a trip the account keeps.
    init(_ leg: Leg, withPath: Bool = false) {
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
            tripShortName: leg.tripShortName.map { String($0.prefix(SherlaneLegPath.maxTripShortNameLength)) },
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
            path: withPath ? SherlaneLegPath.encode(leg) : nil,
            rentalStationId: nil
        )
    }

    /// The leg as a price call sends it: the planner's ids and the stored path are left out (`PriceLegDto` does not carry them).
    var forPricing: SherlaneLeg {
        var copy = self
        copy.tripId = nil
        copy.fromStopId = nil
        copy.toStopId = nil
        copy.path = nil
        copy.rentalStationId = nil
        return copy
    }
}

/// A leg's line and stops as the account keeps them (`RouteLegDto.Path`): `{"line": "<polyline, precision 5>", "stops":
/// [{"name", "lat", "lon", "arr", "dep"}]}`. The server refuses anything else and anything over 64 KB, so a path that would
/// be too big is left out (nil) rather than cut.
enum SherlaneLegPath {
    static let maxBytes = 64 * 1024
    static let maxTripShortNameLength = 64
    static let maxStopNameLength = 200
    /// The map's own precision for a line.
    static let precision = 5

    struct Stop: Codable, Equatable, Sendable {
        let name: String
        let lat: Double
        let lon: Double
        var arr: String?
        var dep: String?
    }

    struct Body: Codable, Equatable, Sendable {
        var line: String?
        var stops: [Stop]?
    }

    /// The path of `leg`: its line and every stop (boarding, in between, alighting). Nil when it would be over the limit.
    static func encode(_ leg: Leg) -> String? {
        let coordinates = leg.legGeometry.coordinates
        let line = coordinates.count > 1 ? Polyline.encode(coordinates, precision: precision) : nil
        let stops = leg.allStops.map { place in
            Stop(name: String(place.name.prefix(maxStopNameLength)), lat: place.lat, lon: place.lon,
                 arr: (place.scheduledArrival ?? place.arrival).map(SherlaneDates.string),
                 dep: (place.scheduledDeparture ?? place.departure).map(SherlaneDates.string))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(Body(line: line, stops: stops)) else { return nil }
        if data.count <= maxBytes { return String(decoding: data, as: UTF8.self) }
        // Too long with its line: the stops alone still let the trip be drawn stop to stop.
        guard let small = try? encoder.encode(Body(line: nil, stops: stops)), small.count <= maxBytes else { return nil }
        return String(decoding: small, as: UTF8.self)
    }

    static func decode(_ text: String?) -> Body? {
        guard let text, let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Body.self, from: data)
    }
}

/// A trip the account keeps, back into the planner's shape, for a trip saved on another phone. The legs, their times and
/// stops come from the account's copy; what it does not keep (colours, live data, walking steps) is absent, never made up.
enum SherlaneTripRebuild {
    /// An itinerary from the account's legs, or nil when a leg's times cannot be read.
    static func itinerary(id: String, legs: [SherlaneLeg]) -> Itinerary? {
        guard !legs.isEmpty else { return nil }
        var built: [[String: Any]] = []
        for leg in legs {
            guard let start = leg.startDate, let end = leg.endDate else { return nil }
            let path = SherlaneLegPath.decode(leg.path)
            let stops = path?.stops ?? []
            var line = path?.line
            if line?.isEmpty ?? true {
                let points = stops.count > 1
                    ? stops.map { LatLon(lat: $0.lat, lon: $0.lon) }
                    : [LatLon(lat: leg.fromLat, lon: leg.fromLon), LatLon(lat: leg.toLat, lon: leg.toLon)]
                line = Polyline.encode(points, precision: SherlaneLegPath.precision)
            }
            var object: [String: Any] = [
                "mode": leg.mode,
                "from": place(name: leg.fromName ?? leg.fromStopName ?? "", lat: leg.fromLat, lon: leg.fromLon,
                              stopId: leg.fromStopId, globalId: leg.fromStationGlobalId, tz: leg.fromTimeZone,
                              departure: leg.scheduledStartTime ?? leg.startTime, arrival: nil),
                "to": place(name: leg.toName ?? leg.toStopName ?? "", lat: leg.toLat, lon: leg.toLon,
                            stopId: leg.toStopId, globalId: leg.toStationGlobalId, tz: leg.toTimeZone,
                            departure: nil, arrival: leg.scheduledEndTime ?? leg.endTime),
                "duration": Int(end.timeIntervalSince(start)),
                "startTime": leg.startTime,
                "endTime": leg.endTime,
                "scheduledStartTime": leg.scheduledStartTime ?? leg.startTime,
                "scheduledEndTime": leg.scheduledEndTime ?? leg.endTime,
                "realTime": false,
                "legGeometry": ["points": line ?? "", "precision": SherlaneLegPath.precision, "length": stops.count],
            ]
            if stops.count > 2 {
                object["intermediateStops"] = stops.dropFirst().dropLast().map { stop in
                    place(name: stop.name, lat: stop.lat, lon: stop.lon, stopId: nil, globalId: nil,
                          tz: leg.fromTimeZone, departure: stop.dep, arrival: stop.arr)
                }
            }
            if let value = leg.routeShortName { object["routeShortName"] = value }
            if let value = leg.routeLongName { object["routeLongName"] = value }
            if let value = leg.tripShortName { object["tripShortName"] = value }
            if let value = leg.tripId { object["tripId"] = value }
            if let value = leg.operatorGlobalId { object["operatorGlobalId"] = value }
            built.append(object)
        }
        guard let first = legs.first?.startDate, let last = legs.last?.endDate else { return nil }
        let transfers = max(0, legs.filter(\.isTransit).count - 1)
        let itinerary: [String: Any] = [
            "id": id,
            "duration": Int(last.timeIntervalSince(first)),
            "startTime": legs[0].startTime,
            "endTime": legs[legs.count - 1].endTime,
            "transfers": transfers,
            "legs": built,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: itinerary) else { return nil }
        return try? TransitousClient.makeDecoder().decode(Itinerary.self, from: data)
    }

    private static func place(name: String, lat: Double, lon: Double, stopId: String?, globalId: String?, tz: String?,
                              departure: String?, arrival: String?) -> [String: Any] {
        var object: [String: Any] = ["name": name, "lat": lat, "lon": lon]
        if let stopId { object["stopId"] = stopId }
        if let globalId { object["globalId"] = globalId }
        if let tz { object["tz"] = tz }
        if let departure { object["departure"] = departure; object["scheduledDeparture"] = departure }
        if let arrival { object["arrival"] = arrival; object["scheduledArrival"] = arrival }
        return object
    }
}

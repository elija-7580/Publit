// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// Turns a GTFS timetable (.zip) into an `OwnFeedIndex` on the device (#171). Reads agency, stops,
/// routes, trips, stop_times, calendar and calendar_dates; everything else in the file is ignored.
enum GTFSImport {
    /// The largest .zip Publit takes, from a file or an address.
    static let maxZipBytes = 50 * 1024 * 1024
    /// The largest single file unpacked from it (a big `stop_times.txt`).
    static let maxFileBytes = 300 * 1024 * 1024

    enum Failure: Error, Equatable, LocalizedError {
        case notZip
        case tooLarge
        case fileTooLarge
        case missing(String)
        case noDepartures

        var errorDescription: String? {
            switch self {
            case .notZip: return L10n.t("This is not a GTFS timetable. Publit needs a .zip file with stops.txt, routes.txt, trips.txt and stop_times.txt.")
            case .tooLarge: return L10n.t("This timetable is larger than 50 MB, the most Publit can import.")
            case .fileTooLarge: return L10n.t("A part of this timetable is too large to unpack on this device.")
            case .missing(let name): return L10n.f("The timetable has no %@.", name)
            case .noDepartures: return L10n.t("The timetable has no departures Publit can read.")
            }
        }
    }

    /// Reads a .zip archive. `source` is the file name or address (the name of a timetable without operator name).
    static func index(zip: Data, id: String, source: String, now: Date = .now) throws -> OwnFeedIndex {
        guard zip.count <= maxZipBytes else { throw Failure.tooLarge }
        let entries: [ZipReader.Entry]
        do { entries = try ZipReader.entries(zip) } catch { throw Failure.notZip }
        func entry(_ name: String) -> ZipReader.Entry? {
            entries.first { !$0.name.hasPrefix("__MACOSX") && ($0.name as NSString).lastPathComponent.lowercased() == name }
        }
        guard entry("stops.txt") != nil || entry("stop_times.txt") != nil else { throw Failure.notZip }
        func file(_ name: String) throws -> Data? {
            guard let entry = entry(name) else { return nil }
            guard entry.size <= maxFileBytes, entry.compressedSize <= maxFileBytes else { throw Failure.fileTooLarge }
            do { return try ZipReader.read(entry, in: zip, maxBytes: maxFileBytes) } catch { throw Failure.notZip }
        }
        return try index(id: id, source: source, now: now, file: file)
    }

    /// Reads the timetable from its files, each fetched by name when needed (so a big archive is
    /// not unpacked all at once).
    static func index(id: String, source: String, now: Date = .now, file: (String) throws -> Data?) throws -> OwnFeedIndex {
        func required(_ name: String) throws -> Data {
            guard let data = try file(name) else { throw Failure.missing(name) }
            return data
        }
        let agencies = try file("agency.txt").map(readAgencies) ?? []
        let timeZone = agencies.lazy.compactMap(\.tz).first(where: { TimeZone(identifier: $0) != nil }) ?? TimeZone.current.identifier
        let stopTable = readStops(try required("stops.txt"))
        let routeTable = readRoutes(try required("routes.txt"), agencies: agencies)
        let calendar = try file("calendar.txt")
        let dates = try file("calendar_dates.txt")
        guard calendar != nil || dates != nil else { throw Failure.missing("calendar.txt") }
        let serviceTable = readServices(calendar: calendar, dates: dates)
        let tripTable = readTrips(try required("trips.txt"), routes: routeTable.index, services: serviceTable.index)
        let times = readStopTimes(try required("stop_times.txt"), trips: tripTable.index, stops: stopTable.index)
        return try build(id: id, source: source, now: now, timeZone: timeZone, agencies: agencies, stops: stopTable.list,
                         routes: routeTable.list, services: serviceTable.list, trips: tripTable.list, times: times)
    }

    // MARK: Files

    struct Agency { let id: String?; let name: String?; let tz: String? }

    private static func readAgencies(_ data: Data) -> [Agency] {
        var list: [Agency] = []
        GTFSCSV.forEachRow(data, columns: ["agency_id", "agency_name", "agency_timezone"]) {
            list.append(Agency(id: $0[0], name: $0[1], tz: $0[2]))
        }
        return list
    }

    private struct RawStop { let id: String; let name: String?; let lat: Double?; let lon: Double?; let station: Bool
                             let parent: String?; let platform: String? }

    private static func readStops(_ data: Data) -> (list: [RawStop], index: [String: Int]) {
        var list: [RawStop] = []
        var index: [String: Int] = [:]
        GTFSCSV.forEachRow(data, columns: ["stop_id", "stop_name", "stop_lat", "stop_lon", "location_type", "parent_station", "platform_code"]) { r in
            guard let id = r[0], index[id] == nil else { return }
            index[id] = list.count
            list.append(RawStop(id: id, name: r[1], lat: r[2].flatMap(Double.init), lon: r[3].flatMap(Double.init),
                                station: r[4] == "1", parent: r[5], platform: r[6]))
        }
        return (list, index)
    }

    private static func readRoutes(_ data: Data, agencies: [Agency]) -> (list: [OwnFeedIndex.Route], index: [String: Int]) {
        var list: [OwnFeedIndex.Route] = []
        var index: [String: Int] = [:]
        let names = Dictionary(agencies.compactMap { a in a.name.map { (a.id ?? "", $0) } }, uniquingKeysWith: { a, _ in a })
        GTFSCSV.forEachRow(data, columns: ["route_id", "agency_id", "route_short_name", "route_long_name", "route_type",
                                            "route_color", "route_text_color"]) { r in
            guard let id = r[0], index[id] == nil else { return }
            index[id] = list.count
            let agency = r[1].flatMap { names[$0] } ?? (agencies.count == 1 ? agencies[0].name : nil)
            list.append(OwnFeedIndex.Route(id: id, shortName: r[2], longName: r[3], mode: GTFSValue.mode(routeType: r[4].flatMap(Int.init)),
                                           color: GTFSValue.color(r[5]), textColor: GTFSValue.color(r[6]), agency: agency))
        }
        return (list, index)
    }

    private struct ServiceDraft { var weekdays = 0; var start: Int?; var end: Int?; var added: [Int] = []; var removed: [Int] = [] }

    private static func readServices(calendar: Data?, dates: Data?) -> (list: [OwnFeedIndex.Service], index: [String: Int]) {
        var drafts: [ServiceDraft] = []
        var index: [String: Int] = [:]
        func slot(_ id: String) -> Int {
            if let i = index[id] { return i }
            index[id] = drafts.count
            drafts.append(ServiceDraft())
            return drafts.count - 1
        }
        let days = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
        if let calendar {
            GTFSCSV.forEachRow(calendar, columns: ["service_id", "start_date", "end_date"] + days) { r in
                guard let id = r[0] else { return }
                let i = slot(id)
                drafts[i].start = GTFSValue.date(r[1])
                drafts[i].end = GTFSValue.date(r[2])
                drafts[i].weekdays = (0..<7).reduce(0) { mask, d in r[3 + d] == "1" ? mask | (1 << d) : mask }
            }
        }
        if let dates {
            GTFSCSV.forEachRow(dates, columns: ["service_id", "date", "exception_type"]) { r in
                guard let id = r[0], let day = GTFSValue.date(r[1]) else { return }
                let i = slot(id)
                if r[2] == "1" { drafts[i].added.append(day) } else if r[2] == "2" { drafts[i].removed.append(day) }
            }
        }
        let list = drafts.map { d in
            OwnFeedIndex.Service(weekdays: d.weekdays, start: d.start, end: d.end, added: d.added.sorted(), removed: d.removed.sorted())
        }
        return (list, index)
    }

    private struct RawTrip { let id: String; let route: Int; let service: Int; let headsign: String?; let shortName: String?; let direction: String? }

    private static func readTrips(_ data: Data, routes: [String: Int], services: [String: Int]) -> (list: [RawTrip], index: [String: Int]) {
        var list: [RawTrip] = []
        var index: [String: Int] = [:]
        GTFSCSV.forEachRow(data, columns: ["trip_id", "route_id", "service_id", "trip_headsign", "trip_short_name", "direction_id"]) { r in
            guard let id = r[0], index[id] == nil, let route = r[1].flatMap({ routes[$0] }), let service = r[2].flatMap({ services[$0] }) else { return }
            index[id] = list.count
            list.append(RawTrip(id: id, route: route, service: service, headsign: r[3], shortName: r[4], direction: r[5]))
        }
        return (list, index)
    }

    /// stop_times.txt as columns: trip, stop, stop_sequence, departure seconds (-1 when none or no pick-up).
    private struct Times { var trip: [Int32] = []; var stop: [Int32] = []; var sequence: [Int32] = []; var seconds: [Int32] = [] }

    private static func readStopTimes(_ data: Data, trips: [String: Int], stops: [String: Int]) -> Times {
        var t = Times()
        GTFSCSV.forEachRow(data, columns: ["trip_id", "stop_id", "stop_sequence", "departure_time", "arrival_time", "pickup_type"]) { r in
            guard let trip = r[0].flatMap({ trips[$0] }), let stop = r[1].flatMap({ stops[$0] }),
                  let seq = r[2].flatMap({ Int32($0) }) else { return }
            let secs = GTFSValue.seconds(r[3]) ?? GTFSValue.seconds(r[4])
            t.trip.append(Int32(trip)); t.stop.append(Int32(stop)); t.sequence.append(seq)
            t.seconds.append(r[5] == "1" ? -1 : Int32(secs ?? -1))
        }
        return t
    }

    // MARK: Index

    private static func build(id: String, source: String, now: Date, timeZone: String, agencies: [Agency], stops raw: [RawStop],
                              routes: [OwnFeedIndex.Route], services: [OwnFeedIndex.Service], trips: [RawTrip],
                              times: Times) throws -> OwnFeedIndex {
        // The last stop of each trip: nobody gets on there, and it names where the trip goes.
        var lastSeq = [Int32](repeating: .min, count: trips.count)
        var lastStop = [Int32](repeating: -1, count: trips.count)
        for i in times.trip.indices {
            let t = Int(times.trip[i])
            if times.sequence[i] > lastSeq[t] { lastSeq[t] = times.sequence[i]; lastStop[t] = times.stop[i] }
        }
        // Departures per raw stop.
        var perStop: [Int: [(Int32, Int32)]] = [:]
        var tripUsed = [Bool](repeating: false, count: trips.count)
        var maxSeconds = 0
        for i in times.trip.indices {
            let t = Int(times.trip[i]), secs = times.seconds[i]
            guard secs >= 0, times.sequence[i] != lastSeq[t] else { continue }
            let s = Int(times.stop[i])
            guard raw[s].lat != nil, raw[s].lon != nil else { continue }
            perStop[s, default: []].append((secs, times.trip[i]))
            tripUsed[t] = true
            maxSeconds = max(maxSeconds, Int(secs))
        }
        guard !perStop.isEmpty else { throw Failure.noDepartures }
        // Keep the stops with departures and the trips' last stops, in file order.
        var keep = Set(perStop.keys)
        for t in trips.indices where tripUsed[t] && lastStop[t] >= 0 { keep.insert(Int(lastStop[t])) }
        let kept = keep.sorted().filter { raw[$0].lat != nil && raw[$0].lon != nil }
        var newIndex: [Int: Int] = [:]
        for (n, s) in kept.enumerated() { newIndex[s] = n }
        let byId = Dictionary(raw.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        let stops = kept.map { s -> OwnFeedIndex.Stop in
            let r = raw[s]
            let parentName = r.parent.flatMap { byId[$0] }.flatMap { raw[$0].name }
            return OwnFeedIndex.Stop(id: r.id, name: r.name ?? parentName ?? r.id, lat: r.lat ?? 0, lon: r.lon ?? 0,
                                     parent: r.parent, platform: r.platform)
        }
        let departures = kept.map { s -> [Int32] in
            (perStop[s] ?? []).sorted { $0.0 < $1.0 }.flatMap { [$0.1, $0.0] }
        }
        let ownTrips = trips.enumerated().map { t, trip in
            OwnFeedIndex.Trip(id: trip.id, route: trip.route, service: trip.service, headsign: trip.headsign, shortName: trip.shortName,
                              direction: trip.direction, last: lastStop[t] >= 0 ? (newIndex[Int(lastStop[t])] ?? -1) : -1)
        }
        let usedTrips = trips.indices.filter { tripUsed[$0] }
        let starts = services.flatMap { [$0.start].compactMap { $0 } + $0.added }
        let ends = services.flatMap { [$0.end].compactMap { $0 } + $0.added }
        let names = agencies.compactMap(\.name).reduce(into: [String]()) { list, n in if !list.contains(n) { list.append(n) } }
        let name = names.isEmpty ? fallbackName(source) : names.prefix(2).joined(separator: ", ") + (names.count > 2 ? " …" : "")
        let feed = OwnFeed(id: id, name: name, source: source, importedAt: now, stopCount: perStop.count,
                           routeCount: Set(usedTrips.map { trips[$0].route }).count, tripCount: usedTrips.count,
                           validFrom: starts.min(), validUntil: ends.max(), timeZone: timeZone)
        return OwnFeedIndex(feed: feed, stops: stops, routes: routes, services: services, trips: ownTrips,
                            departures: departures, maxSeconds: maxSeconds)
    }

    /// "gtfs" from "https://example.org/data/gtfs.zip" or "gtfs.zip".
    static func fallbackName(_ source: String) -> String {
        let last = URL(string: source)?.lastPathComponent ?? (source as NSString).lastPathComponent
        let base = (last as NSString).deletingPathExtension
        return base.isEmpty ? source : base
    }
}

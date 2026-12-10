// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
#if canImport(SQLite3)
import SQLite3
#endif

/// A station of a schedule pack. Its id is the map's station number, the same number the app asks boards by.
struct PackStation: Hashable, Sendable {
    let id: Int
    let onestopId: String?
    let name: String
    let lat: Double
    let lon: Double
}

/// Everything one station's board needs: its boardings, their services and the exceptions on the days asked.
struct ScheduleBoardRows: Sendable {
    let boardings: [ScheduleBoarding]
    let services: [Int64: ScheduleService]
    let exceptions: [Int64: [Int: Bool]]
}

enum SchedulePackError: Error { case unreadable }

#if canImport(SQLite3)
/// Reads one country's `schedule.sqlite` (schema 1), opened read-only: nothing is ever written to it. Each call opens and
/// closes the file, so a pack deleted or replaced on the Offline maps screen is never held open.
struct SchedulePackReader: Sendable {
    let url: URL

    private final class Database {
        let handle: OpaquePointer
        init(_ url: URL) throws {
            var db: OpaquePointer?
            guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let db else {
                if let db { sqlite3_close(db) }
                throw SchedulePackError.unreadable
            }
            handle = db
        }
        deinit { sqlite3_close(handle) }

        func rows(_ sql: String, _ args: [Any] = [], _ row: (OpaquePointer) -> Void) throws {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { throw SchedulePackError.unreadable }
            defer { sqlite3_finalize(stmt) }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            for (i, arg) in args.enumerated() {
                switch arg {
                case let v as Int: sqlite3_bind_int64(stmt, Int32(i + 1), Int64(v))
                case let v as Int64: sqlite3_bind_int64(stmt, Int32(i + 1), v)
                case let v as Double: sqlite3_bind_double(stmt, Int32(i + 1), v)
                case let v as String: sqlite3_bind_text(stmt, Int32(i + 1), v, -1, transient)
                default: sqlite3_bind_null(stmt, Int32(i + 1))
                }
            }
            while true {
                let step = sqlite3_step(stmt)
                if step == SQLITE_ROW { row(stmt); continue }
                if step == SQLITE_DONE { return }
                throw SchedulePackError.unreadable
            }
        }
    }

    private static func text(_ s: OpaquePointer, _ i: Int32) -> String? {
        guard sqlite3_column_type(s, i) != SQLITE_NULL, let c = sqlite3_column_text(s, i) else { return nil }
        return String(cString: c)
    }
    private static func isNull(_ s: OpaquePointer, _ i: Int32) -> Bool { sqlite3_column_type(s, i) == SQLITE_NULL }

    private func open() throws -> Database { try Database(url) }

    func meta() throws -> SchedulePackMeta {
        let db = try open()
        var values: [String: String] = [:]
        try db.rows("SELECT key, value FROM pack_meta") { s in
            if let k = Self.text(s, 0), let v = Self.text(s, 1) { values[k] = v }
        }
        return SchedulePackMeta(values: values)
    }

    private static func station(_ s: OpaquePointer) -> PackStation {
        PackStation(id: Int(sqlite3_column_int64(s, 0)), onestopId: text(s, 1), name: text(s, 2) ?? "",
                    lat: sqlite3_column_double(s, 3), lon: sqlite3_column_double(s, 4))
    }

    func station(id: Int) throws -> PackStation? {
        var found: PackStation?
        try open().rows("SELECT id, onestop_id, name, lat, lon FROM station WHERE id = ?", [id]) { found = Self.station($0) }
        return found
    }

    func station(onestopId: String) throws -> PackStation? {
        var found: PackStation?
        try open().rows("SELECT id, onestop_id, name, lat, lon FROM station WHERE onestop_id = ? LIMIT 1", [onestopId]) { found = Self.station($0) }
        return found
    }

    /// The stations in a box (the caller keeps those within its radius).
    func stations(minLat: Double, minLon: Double, maxLat: Double, maxLon: Double, limit: Int = 500) throws -> [PackStation] {
        var out: [PackStation] = []
        try open().rows("SELECT id, onestop_id, name, lat, lon FROM station WHERE lat BETWEEN ? AND ? AND lon BETWEEN ? AND ? LIMIT \(limit)",
                        [minLat, maxLat, minLon, maxLon]) { out.append(Self.station($0)) }
        return out
    }

    /// The box of all the pack's stations (south, west, north, east), or nil for an empty pack.
    func stationBox() throws -> (Double, Double, Double, Double)? {
        var box: (Double, Double, Double, Double)?
        try open().rows("SELECT MIN(lat), MIN(lon), MAX(lat), MAX(lon) FROM station") { s in
            if !Self.isNull(s, 0) {
                box = (sqlite3_column_double(s, 0), sqlite3_column_double(s, 1), sqlite3_column_double(s, 2), sqlite3_column_double(s, 3))
            }
        }
        return box
    }

    func boardRows(stationId: Int, days: [ServiceDay]) throws -> ScheduleBoardRows {
        let db = try open()
        func columns(_ table: String) throws -> Set<String> {
            var names = Set<String>()
            try db.rows("PRAGMA table_info(\(table))") { s in if let n = Self.text(s, 1) { names.insert(n) } }
            return names
        }
        let hasTimepoint = try columns("pattern_stop").contains("timepoint")
        let hasUnconfirmed = try columns("trip").contains("unconfirmed")

        struct Stop { let pattern: Int64; let seq: Int; let dep: Int; let exact: Bool; let short: String?; let long: String?; let type: Int; let headsign: String? }
        var stops: [Stop] = []
        try db.rows("SELECT ps.pattern_id, ps.seq, ps.dep_offset, \(hasTimepoint ? "ps.timepoint" : "1"), r.short_name, r.long_name, r.route_type, p.headsign " +
                    "FROM pattern_stop ps JOIN pattern p ON p.id = ps.pattern_id JOIN route r ON r.id = p.route_id " +
                    "WHERE ps.place_id = ? AND ps.is_station = 1 AND (ps.pickup IS NULL OR ps.pickup <> 1)", [stationId]) { s in
            stops.append(Stop(pattern: sqlite3_column_int64(s, 0), seq: Int(sqlite3_column_int64(s, 1)), dep: Int(sqlite3_column_int64(s, 2)),
                              exact: Self.isNull(s, 3) || sqlite3_column_int64(s, 3) != 0, short: Self.text(s, 4), long: Self.text(s, 5),
                              type: Int(sqlite3_column_int64(s, 6)), headsign: Self.text(s, 7)))
        }
        guard !stops.isEmpty else { return ScheduleBoardRows(boardings: [], services: [:], exceptions: [:]) }
        let patterns = Array(Set(stops.map(\.pattern))).sorted()

        struct End { let seq: Int; let key: String; let name: String? }
        var first: [Int64: End] = [:], last: [Int64: End] = [:]
        for chunk in patterns.chunked(400) {
            try db.rows("SELECT ps.pattern_id, ps.seq, ps.place_id, ps.is_station, COALESCE(s.name, l.name) FROM pattern_stop ps " +
                        "LEFT JOIN station s ON ps.is_station = 1 AND s.id = ps.place_id " +
                        "LEFT JOIN place_label l ON ps.is_station = 0 AND l.id = ps.place_id " +
                        "WHERE ps.pattern_id IN (\(chunk.map(String.init).joined(separator: ",")))") { s in
                let id = sqlite3_column_int64(s, 0)
                let end = End(seq: Int(sqlite3_column_int64(s, 1)), key: "\(sqlite3_column_int64(s, 2)):\(sqlite3_column_int64(s, 3))", name: Self.text(s, 4))
                if first[id].map({ end.seq < $0.seq }) ?? true { first[id] = end }
                if last[id].map({ end.seq > $0.seq }) ?? true { last[id] = end }
            }
        }

        struct Trip { let id: Int64; let service: Int64; let start: Int; let unconfirmed: Bool }
        var trips: [Int64: [Trip]] = [:]
        for chunk in patterns.chunked(400) {
            try db.rows("SELECT id, pattern_id, service_id, start_time, \(hasUnconfirmed ? "unconfirmed" : "0") FROM trip " +
                        "WHERE pattern_id IN (\(chunk.map(String.init).joined(separator: ",")))") { s in
                trips[sqlite3_column_int64(s, 1), default: []].append(Trip(id: sqlite3_column_int64(s, 0), service: sqlite3_column_int64(s, 2),
                    start: Int(sqlite3_column_int64(s, 3)), unconfirmed: !Self.isNull(s, 4) && sqlite3_column_int64(s, 4) != 0))
            }
        }

        var boardings: [ScheduleBoarding] = []
        for stop in stops {
            guard let f = first[stop.pattern], let l = last[stop.pattern] else { continue }
            for t in trips[stop.pattern] ?? [] {
                boardings.append(ScheduleBoarding(
                    tripId: t.id, serviceId: t.service, startTime: t.start, depOffset: stop.dep, seq: stop.seq,
                    firstSeq: f.seq, lastSeq: l.seq, routeShortName: stop.short, routeLongName: stop.long, routeType: stop.type,
                    headsign: stop.headsign, firstName: f.name, lastName: l.name, loop: f.key == l.key,
                    exactTime: stop.exact, unconfirmed: t.unconfirmed))
            }
        }

        let serviceIds = Array(Set(boardings.map(\.serviceId))).sorted()
        var services: [Int64: ScheduleService] = [:]
        var exceptions: [Int64: [Int: Bool]] = [:]
        let dayList = days.map { String($0.ymd) }.joined(separator: ",")
        for chunk in serviceIds.chunked(400) {
            let ids = chunk.map(String.init).joined(separator: ",")
            try db.rows("SELECT id, mask, start_date, end_date FROM service WHERE id IN (\(ids))") { s in
                let id = sqlite3_column_int64(s, 0)
                services[id] = ScheduleService(id: id, mask: Int(sqlite3_column_int64(s, 1)), startDate: Int(sqlite3_column_int64(s, 2)),
                                               endDate: Int(sqlite3_column_int64(s, 3)))
            }
            if !dayList.isEmpty {
                try db.rows("SELECT service_id, date, added FROM service_exception WHERE service_id IN (\(ids)) AND date IN (\(dayList))") { s in
                    exceptions[sqlite3_column_int64(s, 0), default: [:]][Int(sqlite3_column_int64(s, 1))] = sqlite3_column_int64(s, 2) != 0
                }
            }
        }
        return ScheduleBoardRows(boardings: boardings, services: services, exceptions: exceptions)
    }
}
#endif

private extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// Reads the CSV files of a GTFS timetable (#171): a header line, then one record per line.
/// Handles a UTF-8 byte order mark, CRLF, LF or CR line ends, quoted fields with commas, quotes ("")
/// and line breaks inside, and spaces around unquoted fields. Only the columns asked for are turned
/// into strings, so a big `stop_times.txt` stays fast.
enum GTFSCSV {
    private static let quote = UInt8(ascii: "\"")
    private static let comma = UInt8(ascii: ",")
    private static let lf = UInt8(ascii: "\n")
    private static let cr = UInt8(ascii: "\r")

    /// The column names of the first line (trimmed), in file order.
    static func header(_ data: Data) -> [String] {
        var names: [String] = []
        read(data, columns: [], header: { names = $0 }, row: { _ in })
        return names
    }

    /// Calls `row` once for every record with the values of `columns`, in that order: nil for a
    /// column the file does not have or an empty field.
    static func forEachRow(_ data: Data, columns: [String], _ row: ([String?]) throws -> Void) rethrows {
        try read(data, columns: columns, header: { _ in }, row: row)
    }

    private static func read(_ data: Data, columns: [String], header: ([String]) -> Void,
                             row: ([String?]) throws -> Void) rethrows {
        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let b = raw.bindMemory(to: UInt8.self)
            var parser = Parser(bytes: b)
            parser.skipByteOrderMark()
            var wanted: [Int] = []
            var inHeader = true
            var values = [String?](repeating: nil, count: columns.count)
            var names: [String] = []
            while !parser.atEnd {
                for i in values.indices { values[i] = nil }
                names.removeAll(keepingCapacity: true)
                var field = 0
                var empty = true
                var more = true
                while more {
                    let index = !inHeader && field < wanted.count ? wanted[field] : -1
                    let (text, filled, last) = parser.field(decode: inHeader || index >= 0)
                    if filled { empty = false }
                    if inHeader { names.append(text ?? "") } else if index >= 0 { values[index] = text }
                    field += 1
                    more = !last
                }
                if empty { continue }
                if inHeader {
                    inHeader = false
                    header(names)
                    wanted = names.map { columns.firstIndex(of: $0) ?? -1 }
                } else {
                    try row(values)
                }
            }
        }
    }

    private struct Parser {
        let bytes: UnsafeBufferPointer<UInt8>
        var i = 0
        var scratch: [UInt8] = []

        init(bytes: UnsafeBufferPointer<UInt8>) { self.bytes = bytes }

        var atEnd: Bool { i >= bytes.count }

        mutating func skipByteOrderMark() {
            if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF { i = 3 }
        }

        /// One field from the current position. Returns its text (nil when empty or not wanted),
        /// whether the line had anything in it, and whether it was the last field of the line.
        mutating func field(decode: Bool) -> (String?, Bool, Bool) {
            var text: String?
            var filled = false
            skipSpaces()
            if i < bytes.count, bytes[i] == GTFSCSV.quote {
                filled = true
                i += 1
                scratch.removeAll(keepingCapacity: true)
                while i < bytes.count {
                    let c = bytes[i]
                    if c == GTFSCSV.quote {
                        if i + 1 < bytes.count, bytes[i + 1] == GTFSCSV.quote { scratch.append(c); i += 2; continue }
                        i += 1
                        break
                    }
                    scratch.append(c)
                    i += 1
                }
                // Anything between the closing quote and the comma is dropped.
                while i < bytes.count, !isEnd(bytes[i]) { i += 1 }
                if decode, !scratch.isEmpty { text = String(decoding: scratch, as: UTF8.self) }
            } else {
                let start = i
                while i < bytes.count, !isEnd(bytes[i]) { i += 1 }
                var end = i
                while end > start, bytes[end - 1] == 0x20 || bytes[end - 1] == 0x09 { end -= 1 }
                if end > start {
                    filled = true
                    if decode { text = String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<end]), as: UTF8.self) }
                }
            }
            if i < bytes.count, bytes[i] == GTFSCSV.comma {
                i += 1
                return (text, true, false)
            }
            // End of the line: CRLF, LF or CR.
            if i < bytes.count, bytes[i] == GTFSCSV.cr { i += 1 }
            if i < bytes.count, bytes[i] == GTFSCSV.lf { i += 1 }
            return (text, filled, true)
        }

        private mutating func skipSpaces() {
            while i < bytes.count, bytes[i] == 0x20 || bytes[i] == 0x09 { i += 1 }
        }

        private func isEnd(_ c: UInt8) -> Bool { c == GTFSCSV.comma || c == GTFSCSV.lf || c == GTFSCSV.cr }
    }
}

/// GTFS values: times past midnight ("25:10:00") and service dates ("20261129").
enum GTFSValue {
    /// Seconds after the start of the service day; GTFS times go past 24:00 for trips after midnight.
    static func seconds(_ text: String?) -> Int? {
        guard let text else { return nil }
        var parts: [Int] = []
        var current = 0
        var digits = 0
        for c in text.utf8 {
            if c >= 0x30, c <= 0x39 {
                current = current * 10 + Int(c - 0x30)
                digits += 1
                guard digits <= 3 else { return nil }
            } else if c == UInt8(ascii: ":") {
                guard digits > 0 else { return nil }
                parts.append(current); current = 0; digits = 0
            } else if c != 0x20 {
                return nil
            }
        }
        guard digits > 0 else { return nil }
        parts.append(current)
        guard parts.count == 3, parts[1] < 60, parts[2] < 60 else { return nil }
        return parts[0] * 3600 + parts[1] * 60 + parts[2]
    }

    /// A service date as yyyymmdd (20261129); nil for anything else.
    static func date(_ text: String?) -> Int? {
        guard let text, text.utf8.count == 8, let n = Int(text) else { return nil }
        let month = n / 100 % 100, day = n % 100
        guard n / 10000 >= 1900, (1...12).contains(month), (1...31).contains(day) else { return nil }
        return n
    }

    /// A route colour as six hex digits, or nil.
    static func color(_ text: String?) -> String? {
        guard var t = text?.trimmingCharacters(in: .whitespaces) else { return nil }
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.utf8.count == 6, t.allSatisfy(\.isHexDigit) else { return nil }
        return t.uppercased()
    }

    /// The app's mode name for a GTFS `route_type` (basic and extended types).
    static func mode(routeType: Int?) -> String {
        guard let t = routeType else { return "BUS" }
        switch t {
        case 0: return "TRAM"
        case 1: return "SUBWAY"
        case 2: return "RAIL"
        case 3: return "BUS"
        case 4: return "FERRY"
        case 5: return "CABLE_CAR"
        case 6: return "AERIAL_LIFT"
        case 7: return "FUNICULAR"
        case 11: return "TROLLEYBUS"
        case 12: return "RAIL"
        case 101: return "HIGHSPEED_RAIL"
        case 105: return "NIGHT_RAIL"
        case 109: return "SUBURBAN"
        case 100...117: return "RAIL"
        case 200...209: return "COACH"
        case 400...405: return "SUBWAY"
        case 700...717: return "BUS"
        case 800: return "TROLLEYBUS"
        case 900...906: return "TRAM"
        case 1000, 1200: return "FERRY"
        case 1100: return "AIRPLANE"
        case 1300...1307: return "AERIAL_LIFT"
        case 1400: return "FUNICULAR"
        default: return "BUS"
        }
    }
}

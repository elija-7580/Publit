// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// A booking's calendar file (`.ics`, as rail, coach and ferry sellers attach to their emails), read on this iPhone. The
/// event's start and end are the ticket's validity exactly as the file gives them; the summary, place and description are
/// read by the same rules as a ticket's text. Nothing else is filled in.
enum CalendarTicketImport {
    struct Event: Equatable, Sendable {
        var summary: String?
        var location: String?
        var description: String?
        var start: Date?
        var end: Date?
        /// A date without a time of day (`VALUE=DATE`).
        var allDay = false
        /// The IANA zone the times are in (`TZID`), "UTC" for times ending in `Z`, nil for floating times.
        var zone: String?
    }

    enum Failure: LocalizedError {
        case noEvent
        var errorDescription: String? { L10n.t("This calendar file has no event to read.") }
    }

    /// The ticket of the file's first event, and the zone its times are in (nil: as printed, on this iPhone's clock).
    static func read(ics data: Data, phoneZone: TimeZone = .current) throws -> TicketPass {
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        guard let event = events(text, phoneZone: phoneZone).first else { throw Failure.noEvent }
        let lines = [event.summary, event.location].compactMap { $0 } + (event.description?.components(separatedBy: .newlines) ?? [])
        var calendar = Calendar.current
        calendar.timeZone = event.zone.flatMap(TimeZone.init(identifier:)) ?? phoneZone
        var draft = TicketTextParser.parse(lines: lines.map(TicketTextParser.clean).filter { !$0.isEmpty }, calendar: calendar)
        if draft.title == nil { draft.title = event.summary }
        if let start = event.start { draft.validFrom = start }
        if let end = event.end {
            // An all-day event ends the next day at 00:00 (exclusive): valid until the end of the day before.
            draft.validUntil = event.allDay ? end.addingTimeInterval(-1) : end
        }
        var pass = TicketPass(draft: draft, barcode: nil)
        pass.source = .calendar
        if event.zone != "UTC" { pass.timeZone = event.zone }
        return pass
    }

    /// Every `VEVENT` of a calendar file, with folded lines joined and text values unescaped.
    static func events(_ text: String, phoneZone: TimeZone = .current) -> [Event] {
        var events: [Event] = []
        var current: Event?
        for line in unfolded(text) {
            let (name, params, value) = split(line)
            switch name {
            case "BEGIN" where value.uppercased() == "VEVENT": current = Event()
            case "END" where value.uppercased() == "VEVENT":
                if let event = current { events.append(event) }
                current = nil
            case "SUMMARY": current?.summary = unescape(value).nilIfEmpty
            case "LOCATION": current?.location = unescape(value).nilIfEmpty
            case "DESCRIPTION": current?.description = unescape(value).nilIfEmpty
            case "DTSTART", "DTEND":
                guard current != nil, let time = date(value, params: params, phoneZone: phoneZone) else { continue }
                if name == "DTSTART" {
                    current?.start = time.date
                    current?.allDay = time.allDay
                    current?.zone = time.zone
                } else {
                    current?.end = time.date
                    if current?.zone == nil { current?.zone = time.zone }
                }
            default: continue
            }
        }
        return events
    }

    /// Lines with RFC 5545 folding undone (a line starting with a space or tab continues the one before).
    static func unfolded(_ text: String) -> [String] {
        var out: [String] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n") {
            if let first = raw.first, first == " " || first == "\t", !out.isEmpty {
                out[out.count - 1] += raw.dropFirst()
            } else if !raw.isEmpty {
                out.append(raw)
            }
        }
        return out
    }

    /// `NAME;PARAM=x;PARAM2=y:value` → name, parameters, value. A colon inside a quoted parameter is not the separator.
    static func split(_ line: String) -> (name: String, params: [String: String], value: String) {
        var quoted = false
        var colon: String.Index?
        for index in line.indices {
            let c = line[index]
            if c == "\"" { quoted.toggle() } else if c == ":" && !quoted { colon = index; break }
        }
        guard let colon else { return (line.uppercased(), [:], "") }
        let head = line[..<colon].split(separator: ";").map(String.init)
        var params: [String: String] = [:]
        for part in head.dropFirst() {
            let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
            if pair.count == 2 { params[pair[0].uppercased()] = pair[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        }
        return ((head.first ?? "").uppercased(), params, String(line[line.index(after: colon)...]))
    }

    /// A text value with `\n`, `\,`, `\;` and `\\` undone.
    static func unescape(_ value: String) -> String {
        var out = ""
        var escaping = false
        for c in value {
            if escaping {
                out.append(c == "n" || c == "N" ? "\n" : c)
                escaping = false
            } else if c == "\\" {
                escaping = true
            } else {
                out.append(c)
            }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `20261212T100500Z` (UTC), `20261212T100500` with `TZID` (that zone; an unknown one is read on this iPhone's clock and
    /// said as no zone), floating (this iPhone's clock), or `20261212` with `VALUE=DATE`.
    static func date(_ value: String, params: [String: String], phoneZone: TimeZone) -> (date: Date, allDay: Bool, zone: String?)? {
        let v = value.trimmingCharacters(in: .whitespaces)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        if params["VALUE"]?.uppercased() == "DATE" || (v.count == 8 && !v.contains("T")) {
            let zone = params["TZID"].flatMap(TimeZone.init(identifier:))
            formatter.timeZone = zone ?? phoneZone
            formatter.dateFormat = "yyyyMMdd"
            return formatter.date(from: String(v.prefix(8))).map { ($0, true, zone?.identifier) }
        }
        if v.hasSuffix("Z") {
            formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            return formatter.date(from: v).map { ($0, false, "UTC") }
        }
        let zone = params["TZID"].flatMap(TimeZone.init(identifier:))
        formatter.timeZone = zone ?? phoneZone
        formatter.dateFormat = "yyyyMMdd'T'HHmmss"
        return formatter.date(from: String(v.prefix(15))).map { ($0, false, zone?.identifier) }
    }
}

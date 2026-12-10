// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The facts of a country pack's offline timetable (`schedule.sqlite`, schema 1, `pack_meta`). Every time is a place time in
/// the pack's own zone (`time_zone`); a pack without a zone cannot be read and says it needs an update.
struct SchedulePackMeta: Hashable, Sendable {
    var schemaVersion: String?
    var countryIso: String?
    var built: Date?
    /// The first and last service day the pack holds (`yyyy-MM-dd`), as yyyymmdd numbers.
    var windowStart: Int?
    var windowEnd: Int?
    var timeZone: String?

    init(schemaVersion: String?, countryIso: String?, built: Date?, windowStart: Int?, windowEnd: Int?, timeZone: String?) {
        self.schemaVersion = schemaVersion; self.countryIso = countryIso; self.built = built
        self.windowStart = windowStart; self.windowEnd = windowEnd; self.timeZone = timeZone
    }

    init(values: [String: String]) {
        func day(_ s: String?) -> Int? {
            guard let s, s.count == 10 else { return nil }
            return Int(s.replacingOccurrences(of: "-", with: ""))
        }
        self.init(schemaVersion: values["schema_version"], countryIso: values["country_iso"],
                  built: MapPacks.instant(values["built_utc"]), windowStart: day(values["window_start"]),
                  windowEnd: day(values["window_end"]),
                  timeZone: values["time_zone"].flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 })
    }
}

/// A calendar row: weekdays as bits (bit 0 Monday … bit 6 Sunday) between two dates written yyyymmdd.
struct ScheduleService: Hashable, Sendable {
    let id: Int64
    let mask: Int
    let startDate: Int
    let endDate: Int
}

/// One stop of one trip where a rider can board: its trip, its line and its pattern's ends.
struct ScheduleBoarding: Hashable, Sendable {
    let tripId: Int64
    let serviceId: Int64
    /// Seconds after the service day's start ("noon minus 12 h") at the trip's first stop.
    let startTime: Int
    /// Seconds from the trip's start to its departure here.
    let depOffset: Int
    let seq: Int
    let firstSeq: Int
    let lastSeq: Int
    let routeShortName: String?
    let routeLongName: String?
    let routeType: Int
    let headsign: String?
    let firstName: String?
    let lastName: String?
    /// The first and last stop are the same place (a loop).
    let loop: Bool
    /// False when the timetable marks this stop's time as approximate (`timepoint = 0`).
    var exactTime: Bool = true
    /// The trip's running is not confirmed by its source.
    var unconfirmed: Bool = false
}

struct ScheduleDeparture: Hashable, Sendable {
    let tripId: Int64
    let at: Date
    let routeName: String
    let routeType: Int
    let direction: String
    let approximate: Bool
    let unconfirmed: Bool
}

enum ScheduleState: Sendable { case ok, needsUpdate, unreadable, expired }

/// A day of the calendar in the pack's zone.
struct ServiceDay: Hashable, Sendable {
    let year: Int, month: Int, day: Int
    var ymd: Int { year * 10_000 + month * 100 + day }
}

enum ScheduleBoard {
    /// The schema this build reads.
    static let schemaVersion = "1"

    private static func calendar(_ zone: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }

    /// The place's date of an instant.
    static func day(of date: Date, in zone: TimeZone) -> ServiceDay {
        let d = calendar(zone).dateComponents([.year, .month, .day], from: date)
        return ServiceDay(year: d.year ?? 0, month: d.month ?? 0, day: d.day ?? 0)
    }

    static func adding(_ days: Int, to day: ServiceDay, in zone: TimeZone) -> ServiceDay {
        let c = calendar(zone)
        let noon = c.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? Date()
        return Self.day(of: c.date(byAdding: .day, value: days, to: noon) ?? noon, in: zone)
    }

    /// Whether the pack can answer for `today` (the place's date, yyyymmdd): readable, with a zone, and not past its window.
    static func state(_ meta: SchedulePackMeta?, today: ServiceDay?, zone: TimeZone? = nil) -> ScheduleState {
        guard let meta, meta.schemaVersion == schemaVersion else { return .unreadable }
        guard let id = meta.timeZone, let tz = TimeZone(identifier: id) else { return .needsUpdate }
        guard let today, let end = meta.windowEnd else { return .ok }
        // After-midnight trips of the last day run into the next morning: the pack is old only after that.
        let endDay = ServiceDay(year: end / 10_000, month: end / 100 % 100, day: end % 100)
        return today.ymd > adding(1, to: endDay, in: zone ?? tz).ymd ? .expired : .ok
    }

    /// Whether a service runs on `day`: an exception decides (added or removed), else the date range and the weekday bit.
    static func runsOn(_ service: ScheduleService, day: ServiceDay, exceptions: [Int64: [Int: Bool]]) -> Bool {
        let d = day.ymd
        if let decided = exceptions[service.id]?[d] { return decided }
        guard d >= service.startDate, d <= service.endDate else { return false }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        guard let date = c.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) else { return false }
        // Calendar weekdays: 1 Sunday … 7 Saturday; the pack's bit 0 is Monday.
        let bit = (c.component(.weekday, from: date) + 5) % 7
        return (service.mask >> bit) & 1 == 1
    }

    /// The start of a service day, as GTFS counts it: noon of that date in the zone, less twelve hours. On the days the clocks
    /// change it is not midnight, which keeps every time of the day at its wall-clock reading.
    static func serviceDayStart(_ day: ServiceDay, zone: TimeZone) -> Date {
        let noon = calendar(zone).date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? Date()
        return noon.addingTimeInterval(-12 * 3600)
    }

    /// The service days a departure from `from` onwards may belong to: yesterday's late trips, today's, tomorrow's if begun.
    static func serviceDays(from: Date, zone: TimeZone) -> [ServiceDay] {
        let today = day(of: from, in: zone)
        var days = [adding(-1, to: today, in: zone), today]
        let tomorrow = adding(1, to: today, in: zone)
        if serviceDayStart(tomorrow, zone: zone) <= from { days.append(tomorrow) }
        return days
    }

    /// The direction shown: "first → last", a loop as "first ↻", a single-stop pattern its headsign.
    static func direction(_ b: ScheduleBoarding) -> String {
        let first = b.firstName.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        let last = b.lastName.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        if b.firstSeq == b.lastSeq { return b.headsign ?? "" }
        if b.loop, let first { return "\(first) ↻" }
        if let first, let last { return "\(first) → \(last)" }
        return b.headsign ?? ""
    }

    /// A boarding a rider can use: not the last stop of its pattern, unless the pattern has only that stop.
    static func boardable(_ b: ScheduleBoarding) -> Bool { b.seq != b.lastSeq || b.firstSeq == b.lastSeq }

    /// The line's name: its short name, else its long name.
    static func routeName(_ b: ScheduleBoarding) -> String {
        if let s = b.routeShortName, !s.trimmingCharacters(in: .whitespaces).isEmpty { return s }
        if let l = b.routeLongName, !l.trimmingCharacters(in: .whitespaces).isEmpty { return l }
        return ""
    }

    /// The departures between `from` and `until`, earliest first, at most `limit`. Each boarding is placed on every service
    /// day its service runs, and kept when its time falls in the window. The same trip at the same time is listed once.
    static func departures(_ boardings: [ScheduleBoarding], services: [Int64: ScheduleService], exceptions: [Int64: [Int: Bool]],
                           zone: TimeZone, from: Date, until: Date, limit: Int) -> [ScheduleDeparture] {
        let days = serviceDays(from: from, zone: zone).map { ($0, serviceDayStart($0, zone: zone)) }
        var seen = Set<String>()
        var out: [ScheduleDeparture] = []
        for b in boardings where boardable(b) {
            guard let service = services[b.serviceId] else { continue }
            for (day, start) in days where runsOn(service, day: day, exceptions: exceptions) {
                let at = start.addingTimeInterval(TimeInterval(b.startTime + b.depOffset))
                guard at >= from, at <= until, seen.insert("\(b.tripId)|\(Int(at.timeIntervalSince1970))").inserted else { continue }
                out.append(ScheduleDeparture(tripId: b.tripId, at: at, routeName: routeName(b), routeType: b.routeType,
                                             direction: direction(b), approximate: !b.exactTime, unconfirmed: b.unconfirmed))
            }
        }
        out.sort { $0.at != $1.at ? $0.at < $1.at : $0.routeName < $1.routeName }
        return Array(out.prefix(Swift.max(0, limit)))
    }

    /// TransitGraph's route type numbers (GTFS route_type and its own 100+, 200) as the names the map's boards send.
    static func routeTypeName(_ type: Int) -> String {
        switch type {
        case 0: return "Tram"
        case 1: return "Subway"
        case 2: return "Train"
        case 3: return "Bus"
        case 4: return "Ferry"
        case 5: return "CableTram"
        case 6: return "CableCar"
        case 7: return "Funicular"
        case 11: return "Trolleybus"
        case 12: return "Monorail"
        case 100: return "Bicycle"
        case 101: return "Scooter"
        case 200: return "Airplane"
        default: return "Other"
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// A saved bike or scooter dock (the dock kind of a favourite, Android `SavedDock`). It lives in `FavoritesStore` beside the
/// saved stops, under its own key, so a dock never shows as a stop with departures or as a place to route to. `key` is the
/// map's durable dock key (`dock:{agencyGlobalId}:{stationId}`), which outlives a database reset that changes the dock's
/// number. Kept on this phone only: the account sync carries stops, not docks (10.12.2026).
struct SavedDock: Codable, Hashable, Identifiable, Sendable {
    var key: String
    var name: String
    var lat: Double
    var lon: Double
    /// What the dock holds when it was saved (GBFS `form_factor`); the live answer's own wins once it is in.
    var formFactor: String?

    var id: String { key }
    var coordinate: LatLon { LatLon(lat: lat, lon: lon) }
}

/// One dock's live count (`GET mobility/stations/live`, the map's `MobilityDockLiveResponse`). A `Gone` answer carries nils.
struct DockLiveWire: Decodable, Equatable, Sendable {
    let key: String
    let id: Int?
    let name: String?
    let formFactor: String?
    let availableVehicles: Int?
    let capacity: Int?
    /// An ISO UTC time ending in `Z`, or nil when no poll has confirmed the counts.
    let lastUpdatedUtc: String?
    /// `Ok` or `Gone`.
    let status: String
    let lat: Double?
    let lon: Double?
}

/// A dock's recorded history (`GET mobility/stations/{id}/history`, the map's `MobilityStationHistoryResponse`).
struct DockHistoryWire: Decodable, Equatable, Sendable {
    struct Hour: Decodable, Equatable, Sendable {
        let dayKind: String
        let localHour: Int
        let usualLow: Int
        let usualHigh: Int
        let emptyDays: Int
        let days: Int
    }

    /// A stretch of whole hours in which the dock was empty on every reading (read, not shown yet).
    struct EmptyRun: Decodable, Equatable, Sendable {
        let startLocalDate: String
        let startLocalHour: Int
        let hours: Int
    }

    struct HourFact: Decodable, Equatable, Sendable {
        let dayKind: String
        let localHour: Int
        let lowDays: Int
        let fullDays: Int
        let days: Int
    }

    struct LowStreak: Decodable, Equatable, Sendable {
        let localHour: Int
        let days: Int
        let lastLocalDate: String
    }

    let stationId: Int
    let name: String
    let formFactor: String
    /// The zone the local hours are in; nil when the dock has none (status `NoTimeZone`).
    let timeZone: String?
    let lookbackDays: Int
    let daysRecorded: Int
    /// `Ok`, `NotEnoughHistory`, `NoTimeZone` or `NotRecorded`.
    let status: String
    let hours: [Hour]
    let emptyRuns: [EmptyRun]
    let hourFacts: [HourFact]
    let lowStreaks: [LowStreak]
}

/// `GET mobility/stations?format=geojson`: the docks of an area, each with its durable key. Only what the app reads.
struct DocksGeoJsonWire: Decodable, Sendable {
    struct Feature: Decodable, Sendable {
        let properties: Properties?
    }

    struct Properties: Decodable, Equatable, Sendable {
        let id: Int?
        let stationId: String?
        let dockKey: String?
        let name: String?
    }

    let features: [Feature]
}

/// The usual day of a dock as bars: one per local hour, the hour the dock is in now, and the kind of day they are for.
struct DockDayBars: Equatable, Sendable {
    /// `Weekday` or `Weekend`, by the dock's own date now.
    let dayKind: String
    /// The local hour now, in the dock's zone.
    let nowHour: Int
    /// 24 heights from 0 to 1; nil for an hour with no counted history.
    let fractions: [Double?]
}

/// The rules of a saved dock's card on Nearby (pure, unit-tested; Android `DockCards`). Facts from the recorded data only: the
/// live count, the usual count by hour in the dock's own zone, and one fact line with its counts, never a level word or advice
/// (owner, 2026-11-22, the MAUI app's `DockFacts`).
enum DockCards {
    /// The server calls an hour "low" when it averaged under this many vehicles.
    static let lowBelow = 2

    /// The key named no dock (`Gone`), or the answer did not name it at all.
    static func isGone(_ live: DockLiveWire?) -> Bool { live == nil || live?.status == "Gone" }

    /// The answer for `key` in a live read (matched by key, not by position).
    static func live(_ answers: [DockLiveWire], for key: String) -> DockLiveWire? { answers.first { $0.key == key } }

    /// The plural text key of a form factor's count.
    static func countKey(_ formFactor: String?) -> String {
        switch formFactor?.trimmingCharacters(in: .whitespaces).lowercased() {
        case "bicycle": return "%lld bikes"
        case "cargo_bicycle": return "%lld cargo bikes"
        case "scooter_standing", "scooter_seated": return "%lld scooters"
        case "moped": return "%lld mopeds"
        case "car": return "%lld cars"
        default: return "%lld vehicles"
        }
    }

    /// "12 bikes", "1 scooter": the count with the word of its form factor.
    static func count(_ formFactor: String?, _ n: Int) -> String { L10n.f(countKey(formFactor), n) }

    /// A scooter dock (for its symbol).
    static func isScooter(_ formFactor: String?) -> Bool { formFactor?.lowercased().hasPrefix("scooter") == true }

    /// The live count line: "12 bikes", or "No count yet" when the live feed gave none.
    static func liveLine(_ live: DockLiveWire, savedFormFactor: String?) -> String {
        guard let n = live.availableVehicles else { return L10n.t("No count yet") }
        return count(live.formFactor ?? savedFormFactor, n)
    }

    /// "Updated 08:41": when the counts were confirmed, an event time in the viewer's zone (`viewer` nil: the phone's).
    static func updatedLine(_ live: DockLiveWire, viewer: String? = nil) -> String? {
        guard let s = live.lastUpdatedUtc, let at = DateParsing.parse(s) else { return nil }
        return L10n.f("Updated %@", Fmt.time(at, tz: viewer))
    }

    /// The dock's zone, or nil when the answer names none or one this phone does not know (never guessed).
    static func zone(_ history: DockHistoryWire) -> TimeZone? { history.timeZone.flatMap(TimeZone.init(identifier:)) }

    /// The bars of the dock's usual day for the kind of day it is now in the dock's zone: each hour's bar is the middle of its
    /// usual range, scaled to the larger of the capacity and the tallest bar. Nil when the history is not `Ok`, its zone is
    /// unknown, or no hour of today's kind of day is counted.
    static func bars(_ history: DockHistoryWire, capacity: Int?, now: Date) -> DockDayBars? {
        guard history.status == "Ok", let zone = zone(history) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let weekday = cal.component(.weekday, from: now)
        let dayKind = weekday == 1 || weekday == 7 ? "Weekend" : "Weekday"
        var mids = [Double?](repeating: nil, count: 24)
        for row in history.hours where (0...23).contains(row.localHour) && row.dayKind.caseInsensitiveCompare(dayKind) == .orderedSame {
            mids[row.localHour] = Double(row.usualLow + row.usualHigh) / 2
        }
        let counted = mids.compactMap { $0 }
        guard !counted.isEmpty else { return nil }
        let top = max(Double(capacity ?? 0), counted.max() ?? 0)
        let scale = top > 0 ? top : 1
        return DockDayBars(dayKind: dayKind, nowHour: cal.component(.hour, from: now),
                           fractions: mids.map { $0.map { min(max($0 / scale, 0), 1) } })
    }

    /// "Usual on weekdays, last 28 days": what the bars are, with the days they are counted over.
    static func barsTitle(_ bars: DockDayBars, _ history: DockHistoryWire) -> String {
        L10n.f(bars.dayKind == "Weekend" ? "Usual on weekends, last %lld days" : "Usual on weekdays, last %lld days", history.lookbackDays)
    }

    /// Why there are no bars, said as it is: not enough history, none recorded, or the zone unknown. Nil when there are bars,
    /// or for a status this build does not know (nothing is made up for it).
    static func note(_ history: DockHistoryWire, capacity: Int?, now: Date) -> String? {
        switch history.status {
        case "Ok":
            if zone(history) == nil { return L10n.t("No history: this dock's time zone is unknown.") }
            return bars(history, capacity: capacity, now: now) == nil ? L10n.t("Not enough history yet") : nil
        case "NotEnoughHistory": return L10n.t("Not enough history yet")
        case "NotRecorded": return L10n.t("No history is recorded for this dock.")
        case "NoTimeZone": return L10n.t("No history: this dock's time zone is unknown.")
        default: return nil
        }
    }

    /// The one fact line under the bars (the MAUI app's `DockFacts`): the longest current run of low hours first
    /// ("Under 2 bikes at 8h on the last 5 days"); otherwise the hour that was full on the most counted days
    /// ("Full at 17h on 6 of 9 weekdays"). Counts only. Nil when the history is not `Ok` or holds no such fact; a dock whose
    /// capacity is unknown has no full days, so it shows only a low run, if any.
    static func fact(_ history: DockHistoryWire) -> String? {
        guard history.status == "Ok" else { return nil }
        // The first of the longest runs (the server lists them longest first).
        var streak: DockHistoryWire.LowStreak?
        for s in history.lowStreaks where s.days > 0 && s.days > (streak?.days ?? 0) { streak = s }
        if let streak {
            return L10n.f("Under %@ at %lldh on the last %lld days", count(history.formFactor, lowBelow), streak.localHour, streak.days)
        }
        let full = history.hourFacts.filter { $0.fullDays > 0 && $0.days > 0 }
            .sorted { $0.fullDays != $1.fullDays ? $0.fullDays > $1.fullDays : $0.localHour < $1.localHour }
            .first
        guard let full else { return nil }
        let weekend = full.dayKind.caseInsensitiveCompare("Weekend") == .orderedSame
        return L10n.f(weekend ? "Full at %lldh on %lld of %lld weekend days" : "Full at %lldh on %lld of %lld weekdays",
                      full.localHour, full.fullDays, full.days)
    }
}

/// Finding a dock's durable key and saving it (pure, unit-tested).
enum DockKeys {
    /// The GBFS station id a key ends with (`dock:{agency}:{stationId}`), or nil for a key of another shape.
    static func stationId(of key: String) -> String? {
        guard key.hasPrefix("dock:") else { return nil }
        let rest = key.dropFirst("dock:".count)
        guard let colon = rest.firstIndex(of: ":"), colon > rest.startIndex else { return nil }
        let id = rest[rest.index(after: colon)...]
        return id.isEmpty ? nil : String(id)
    }

    /// The dock of an area answer that is the tapped one: its GBFS `stationId`, and when two operators share that id, also its
    /// `name`. Nil when none, or still more than one, fits: then nothing is saved rather than the wrong dock.
    static func match(_ features: [DocksGeoJsonWire.Feature], stationId: String, name: String) -> DocksGeoJsonWire.Properties? {
        let same = features.compactMap(\.properties).filter { $0.stationId == stationId && !($0.dockKey ?? "").isEmpty }
        if same.count <= 1 { return same.first }
        let named = same.filter {
            ($0.name ?? "").trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name.trimmingCharacters(in: .whitespaces)) == .orderedSame
        }
        return named.count == 1 ? named[0] : nil
    }

    /// The saved dock that is this map dock: the same GBFS station id within 150 m (the map's dock has no key of its own).
    static func saved(_ docks: [SavedDock], stationId: String, at: LatLon) -> SavedDock? {
        docks.first { Self.stationId(of: $0.key) == stationId && $0.coordinate.distance(to: at) < 150 }
    }
}

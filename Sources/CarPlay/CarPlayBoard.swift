// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// What Publit shows in CarPlay (driving task app): plain text for the list and information templates,
/// kept apart from the CarPlay scene so it can be tested. Read only: no typing, no maps, no purchases.
///
/// Apple's rules for driving task apps (CarPlay Developer Guide, Oct 2026): at most 2 templates deep
/// up to iOS 26.3 (root list, then one pushed template), data refreshed at most every 10 seconds,
/// lists prepared for 12 items in some cars.
enum CarPlayBoard {
    /// Some cars show only 12 list items.
    static let maxItems = 12
    /// Saved stops in the start list.
    static let maxSaved = 6
    /// Stations near the car in the start list.
    static let maxNearby = 5
    /// Lists and the trip card refresh this often (Apple: not more than once every 10 seconds).
    static let refreshSeconds: TimeInterval = 30

    /// "S1 · Wien Floridsdorf", or the line alone when the direction is unknown.
    static func title(line: String, direction: String?) -> String {
        guard let d = direction?.trimmingCharacters(in: .whitespaces), !d.isEmpty else { return line }
        return line + " · " + d
    }

    /// "12:45 · +3 min · Pl. 2", "Cancelled", or "Now" for a vehicle leaving within the minute.
    static func detail(time: Date, delayMinutes: Int, cancelled: Bool, platform: String?, tz: String?,
                       now: Date = .now) -> String {
        if cancelled { return L10n.t("Cancelled") + " · " + Formatting.time(time, tz: tz) }
        var parts: [String] = []
        let minutes = Int((time.timeIntervalSince(now) / 60).rounded(.down))
        parts.append(minutes <= 0 ? L10n.t("Now") : Formatting.time(time, tz: tz))
        if minutes > 0, minutes < 60 { parts.append(L10n.f("%lld min", minutes)) }
        if delayMinutes > 0 { parts.append(L10n.f("+%lld min", delayMinutes)) }
        if let p = platform?.trimmingCharacters(in: .whitespaces), !p.isEmpty { parts.append(L10n.f("Pl. %@", p)) }
        return parts.joined(separator: " · ")
    }

    static func title(_ st: StopTime) -> String { title(line: st.lineName, direction: st.shownDirection) }

    static func detail(_ st: StopTime, now: Date = .now) -> String {
        detail(time: st.departureTime, delayMinutes: st.delayMinutes, cancelled: st.isCancelled,
               platform: st.place.track, tz: st.place.tz, now: now)
    }

    /// The departures of one stop, as many as a car shows.
    static func rows(_ list: [StopTime], limit: Int = maxItems, now: Date = .now) -> [StopTime] {
        Array(StopTime.upcoming(list, now: now).prefix(max(1, min(limit, maxItems))))
    }

    /// Saved stops for the start list: nearest first when the car's position is known, else in the saved order.
    static func savedStops(_ stops: [SavedPlace], near here: LatLon?) -> [SavedPlace] {
        let usable = stops.filter { $0.stopId != nil }
        guard let here else { return Array(usable.prefix(maxSaved)) }
        return Array(usable.sorted {
            LatLon(lat: $0.lat, lon: $0.lon).distance(to: here) < LatLon(lat: $1.lat, lon: $1.lon).distance(to: here)
        }.prefix(maxSaved))
    }

    /// One line of the trip card: a label and its value.
    struct Fact: Equatable {
        let title: String
        let value: String
    }
}

#if canImport(ActivityKit)
extension CarPlayBoard {
    /// The trip card from the Live Activity the app keeps up to date: line, where to board, platform,
    /// delay, the next vehicle and the arrival. Empty values are left out.
    static func facts(_ s: TripActivityAttributes.ContentState) -> [Fact] {
        var out: [Fact] = []
        func add(_ title: String, _ value: String?) {
            if let v = value?.trimmingCharacters(in: .whitespaces), !v.isEmpty { out.append(Fact(title: title, value: v)) }
        }
        if let line = s.lineName { add(L10n.t("Line"), title(line: line, direction: s.direction)) }
        if let board = s.boardAt {
            add(L10n.t("Departure"), s.legTime.map { board + " · " + Formatting.time($0) } ?? board)
        }
        if let p = s.platform {
            add(s.platformChanged == true ? L10n.t("Platform changed") : L10n.t("Platform"), p)
        }
        add(L10n.t("Delay"), s.delayMinutes > 0 ? L10n.f("+%lld min", s.delayMinutes) : nil)
        add(L10n.t("Next"), s.then)
        add(L10n.t("Destination"), s.destination.map { $0 + " · " + Formatting.time(s.arrival) } ?? Formatting.time(s.arrival))
        return out
    }

    /// The start list's trip row: the headline ("Leave in 6 min") and a short line below it.
    static func tripRow(_ s: TripActivityAttributes.ContentState) -> (text: String, detail: String) {
        var parts: [String] = []
        if let line = s.lineName { parts.append(title(line: line, direction: s.direction)) }
        if let p = s.platform, !p.isEmpty { parts.append(L10n.f("Pl. %@", p)) }
        if s.delayMinutes > 0 { parts.append(L10n.f("+%lld min", s.delayMinutes)) }
        if parts.isEmpty, !s.detail.isEmpty { parts.append(s.detail) }
        return (s.headline, parts.joined(separator: " · "))
    }
}
#endif

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// Every connection of one day at a glance (Dec 2026, like the DB Navigator's day view): the routes
/// between two places from the start of the day (or now) to its end, page by page, and how many leave
/// in each hour.
enum DayOverview {
    /// At most this many pages of routes (about 5 each): enough for a day on most lines, bounded on busy ones.
    static let maxPages = 12

    /// The day's window: from midnight, or from now when the day is today, to the next midnight.
    static func window(day: Date, now: Date = .now, calendar: Calendar = .current) -> (start: Date, end: Date) {
        let midnight = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: midnight) ?? midnight.addingTimeInterval(86_400)
        return (max(midnight, min(now, end)), end)
    }

    /// Routes leaving in [start, end), each ride once, in departure order. `fetch` gets the first page
    /// (cursor nil, departing from `start`) and then the next ones by their cursor.
    static func collect(start: Date, end: Date, maxPages: Int = maxPages,
                        fetch: (String?) async throws -> PlanResponse) async throws -> [Itinerary] {
        var all: [Itinerary] = []
        var seen = Set<String>()
        var cursor: String? = nil
        for _ in 0..<maxPages {
            let res = try await fetch(cursor)
            try Task.checkCancellation()
            let fresh = res.itineraries.withoutDetours.filter { !$0.isDirect && !seen.contains($0.rideKey) }
            for it in fresh { seen.insert(it.rideKey) }
            all += fresh
            guard let next = res.nextPageCursor, next != cursor,
                  let last = res.itineraries.map(\.startTime).max(), last < end, !res.itineraries.isEmpty else { break }
            cursor = next
        }
        return all.filter { $0.startTime >= start.addingTimeInterval(-60) && $0.startTime < end }
            .sorted { $0.startTime != $1.startTime ? $0.startTime < $1.startTime : $0.endTime < $1.endTime }
    }

    /// Departures per hour of the day (24 counts, local time).
    static func perHour(_ list: [Itinerary], calendar: Calendar = .current) -> [Int] {
        var counts = Array(repeating: 0, count: 24)
        for it in list { counts[calendar.component(.hour, from: it.startTime)] += 1 }
        return counts
    }

    /// The routes by the hour they leave in, hours without a route left out.
    static func byHour(_ list: [Itinerary], calendar: Calendar = .current) -> [(hour: Int, routes: [Itinerary])] {
        Dictionary(grouping: list) { calendar.component(.hour, from: $0.startTime) }
            .sorted { $0.key < $1.key }
            .map { (hour: $0.key, routes: $0.value) }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// "Your year in review" (Dec 2026): the year of "Your statistics" told as a story, page by page, with a
/// picture to share at the end. Built from the same travel log as the statistics, on the device only.
struct YearReview: Equatable, Sendable {
    /// Fewer trips make no story.
    static let minTrips = 3
    /// Around the Earth at the equator.
    static let earthMeters = 40_075_000.0

    enum Page: String, CaseIterable, Sendable {
        case intro, distance, time, months, lines, modes, when, countries, punctuality, co2, share
    }

    var year: Int
    var summary: TravelStats.Summary
    /// Trips on each day of the year (0 is 1 January).
    var days: [Int]
    /// Weekday of 1 January, 0 Monday … 6 Sunday (where the calendar grid starts).
    var firstWeekday: Int
    /// The longest trip of the year, metres by public transport.
    var longestMeters: Double

    var daysWithTrips: Int { days.reduce(0) { $0 + ($1 > 0 ? 1 : 0) } }
    /// 0.08 is 8 % of the way around the Earth, 1.3 is once around and a third more.
    var earthShare: Double { summary.meters / Self.earthMeters }

    /// The month with the most trips (the earlier one on a tie).
    var busiestMonth: TravelStats.Bar? {
        summary.bars.filter { $0.trips > 0 }.max { a, b in a.trips != b.trips ? a.trips < b.trips : a.index > b.index }
    }

    /// The mode with the most kilometres and its share of all of them.
    var topMode: (mode: TravelStats.ModeShare, share: Double)? {
        let total = summary.modes.reduce(0) { $0 + $1.meters }
        guard total > 0, let top = summary.modes.max(by: { $0.meters < $1.meters }) else { return nil }
        return (top, top.meters / total)
    }

    /// The weekday (0 Monday … 6 Sunday) with the most trips, the earlier one on a tie.
    var favouriteWeekday: Int {
        let sums = (0..<7).map { d in summary.heat.reduce(0) { $0 + $1[d] } }
        return Self.firstMax(sums)
    }

    /// The part of the day with the most trips (0 6–9, 1 9–16, 2 16–19, 3 evening and night).
    var favouritePart: Int { Self.firstMax(summary.heat.map { $0.reduce(0, +) }) }

    static func firstMax(_ values: [Int]) -> Int {
        var best = 0
        for (i, v) in values.enumerated() where v > values[best] { best = i }
        return best
    }

    /// The pages worth showing: lines, modes, countries, punctuality and CO₂ only when there is something to say.
    var pages: [Page] {
        var p: [Page] = [.intro, .distance, .time, .months]
        if !summary.lines.isEmpty { p.append(.lines) }
        if topMode != nil { p.append(.modes) }
        p.append(.when)
        if !summary.countries.isEmpty { p.append(.countries) }
        if summary.punctuality.measured >= 3 { p.append(.punctuality) }
        if summary.savedGrams >= 1000 { p.append(.co2) }
        p.append(.share)
        return p
    }

    /// The year to look back on: in January the year that just ended (when it has enough trips), otherwise
    /// this year so far. Nil when that year has fewer than `minTrips` trips.
    static func year(_ log: [TravelLog.Entry], now: Date = .now, calendar: Calendar = .current) -> Int? {
        let current = calendar.component(.year, from: now)
        func trips(_ y: Int) -> Int { log.reduce(0) { $0 + (calendar.component(.year, from: $1.start) == y ? 1 : 0) } }
        if calendar.component(.month, from: now) == 1, trips(current - 1) >= minTrips { return current - 1 }
        return trips(current) >= minTrips ? current : nil
    }

    static func make(_ log: [TravelLog.Entry], lost: [LostTime.Entry], year: Int,
                     now: Date = .now, calendar: Calendar = .current) -> YearReview {
        let jan1 = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? now
        let nextJan1 = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? now
        // A moment inside that year, so "Year" of the statistics means the year looked back on.
        let inside = calendar.component(.year, from: now) == year ? now : nextJan1.addingTimeInterval(-3600)
        let summary = TravelStats.summary(log, lost: lost, period: .year, now: inside, calendar: calendar)
        let count = max(365, calendar.dateComponents([.day], from: jan1, to: nextJan1).day ?? 365)
        var days = Array(repeating: 0, count: count)
        var longest = 0.0
        for e in log where calendar.component(.year, from: e.start) == year {
            let d = calendar.dateComponents([.day], from: jan1, to: calendar.startOfDay(for: e.start)).day ?? 0
            if days.indices.contains(d) { days[d] += 1 }
            longest = max(longest, e.meters)
        }
        let first = (calendar.component(.weekday, from: jan1) + 5) % 7
        return YearReview(year: year, summary: summary, days: days, firstWeekday: first, longestMeters: longest)
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The rows of the Trips tab: the trips saved on this device and the account's dated journeys, in one list.
/// Platform-free, so the merge, the states and the search are tested in the SwiftPM core as well.
struct TripsRow: Equatable, Identifiable, Sendable {
    enum Source: Equatable, Sendable {
        /// A trip saved on this device.
        case device
        /// A dated journey of the signed-in account.
        case account
    }

    let id: String
    let title: String
    let start: Date
    let end: Date
    let source: Source
}

/// The Trips tab's segments.
enum TripsSegment: Hashable, Sendable {
    case upcoming, past
}

/// What the list shows: each state has its own screen (loading, failed with Retry, empty, no match, content).
enum TripsListState: Equatable, Sendable {
    case loading, failed, empty, noMatch, content
}

enum TripsRules {
    /// Trips still to come (their end is not past), soonest first.
    static func upcoming(_ rows: [TripsRow], now: Date) -> [TripsRow] {
        rows.filter { $0.end >= now }.sorted { $0.start < $1.start }
    }

    /// Trips that are over, newest first.
    static func past(_ rows: [TripsRow], now: Date) -> [TripsRow] {
        rows.filter { $0.end < now }.sorted { $0.start > $1.start }
    }

    /// The next trip: the followed one when it is among the upcoming trips, else the soonest. `upcoming` is in start order.
    static func nextTrip<T>(_ upcoming: [T], followedId: String?, id: (T) -> String) -> T? {
        if let followedId, let followed = upcoming.first(where: { id($0) == followedId }) { return followed }
        return upcoming.first
    }

    /// The Upcoming list's order: the next trip first, then the rest in start order.
    static func nextFirst(_ upcoming: [TripsRow], followedId: String?) -> [TripsRow] {
        guard let next = nextTrip(upcoming, followedId: followedId, id: { $0.id }) else { return upcoming }
        return [next] + upcoming.filter { $0.id != next.id }
    }

    /// The ticket offered with the next trip: only when exactly one is valid for it.
    static func singleTicket<T>(_ tickets: [T]) -> T? {
        tickets.count == 1 ? tickets[0] : nil
    }

    /// The search: every word of the query must appear in one of the texts, ignoring case and accents.
    static func matches(_ query: String, in texts: [String]) -> Bool {
        let words = query.split(whereSeparator: { $0.isWhitespace }).map { fold(String($0)) }
        guard !words.isEmpty else { return true }
        let haystack = texts.map(fold).joined(separator: " ")
        return words.allSatisfy { haystack.contains($0) }
    }

    /// The state of a list. `total` is what exists before the search, `matching` what the search keeps.
    static func state(total: Int, matching: Int, loading: Bool, failed: Bool) -> TripsListState {
        if total == 0 {
            if loading { return .loading }
            if failed { return .failed }
            return .empty
        }
        return matching == 0 ? .noMatch : .content
    }

    /// The device trip that a dated account journey is: the journey's client id is the device trip's UUID, compared
    /// case-insensitively. Nil when the journey has no UUID or no device trip has it (the journey is opened by its prices).
    static func deviceTripId(clientId: String?, among tripIds: [String]) -> String? {
        guard let key = uuidKey(clientId) else { return nil }
        return tripIds.first { uuidKey($0) == key }
    }

    private static func uuidKey(_ text: String?) -> String? {
        guard let text else { return nil }
        return UUID(uuidString: text)?.uuidString.lowercased()
    }

    /// An ISO 8601 date of the account (with or without fractional seconds), nil for anything else.
    static func date(_ text: String?) -> Date? {
        guard let text, !text.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: text)
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

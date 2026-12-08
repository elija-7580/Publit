// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The sections of Home, in the order they show, and the rules that decide which of them show.
/// Home holds only alerts for saved stops, saved stops and nearby stops; the next trip, the usual routes and the
/// tickets are on Trips and Tickets. Platform-free, so the rules are tested in the SwiftPM core as well.
enum HomeSection: Int, CaseIterable, Sendable {
    /// Notices of the saved stops, one group per agency; shown only when a saved stop has one.
    case stopAlerts
    /// Saved stops with their next departures, one card per stop, paged.
    case savedStops
    /// Stops within 500 m, not already saved. Without location the section says so.
    case nearby
}

/// What Home knows when it decides which sections to show.
struct HomeInput: Equatable, Sendable {
    var savedStopCount = 0
    var nearbyCount = 0
    /// Agencies with a notice at a saved stop (one group per agency).
    var stopAlertCount = 0
}

enum HomeRules {
    /// The radius of the "nearby" stops, metres.
    static let nearbyRadius: Double = 500
    /// At most this many nearby stops on Home (the rest are on the nearby board).
    static let nearbyLimit = 3
    /// A usual route's check is repeated when the last one is at least this old (seconds).
    static let usualRouteCheckAge: TimeInterval = 180

    /// The sections that show, in order. Nearby always shows: with no location it holds the prompt to turn it on.
    static func visible(_ input: HomeInput) -> [HomeSection] {
        var sections: [HomeSection] = []
        if input.stopAlertCount > 0 { sections.append(.stopAlerts) }
        if input.savedStopCount > 0 { sections.append(.savedStops) }
        sections.append(.nearby)
        return sections
    }

    /// Nothing saved and nothing near: Home says how to get something on it.
    static func isEmpty(_ input: HomeInput) -> Bool {
        input.savedStopCount == 0 && input.nearbyCount == 0
    }

    /// Whether a usual route's card checks the route now: never checked, or the last check is `usualRouteCheckAge` old or older.
    static func usualRouteNeedsCheck(checkedAt: Date?, now: Date) -> Bool {
        guard let checkedAt else { return true }
        return now.timeIntervalSince(checkedAt) >= usualRouteCheckAge
    }

    /// The nearby stops Home shows: the nearest first, none already saved, at most `nearbyLimit`.
    static func nearby<S>(_ stops: [S], savedIds: Set<String>, id: (S) -> String) -> [S] {
        Array(stops.filter { !savedIds.contains(id($0)) }.prefix(nearbyLimit))
    }
}

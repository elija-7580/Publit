// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The sections of Home, in the order they show, and the rules that decide which of them show.
/// Platform-free, so the rules are tested in the SwiftPM core as well.
enum HomeSection: Int, CaseIterable, Sendable {
    /// The next saved trip (the followed one, else the soonest).
    case nextTrip
    /// The tickets valid right now.
    case validTickets
    /// Saved stops and docks with their next departures.
    case savedStops
    /// The account's usual routes.
    case usualRoutes
    /// Stops within 500 m, not already saved.
    case nearby
    /// "Where to?", Home and Work, own shortcuts.
    case whereTo
    /// Saved lines and connections (what Saved used to hold).
    case saved
    /// Notices of the saved stops, one group per agency; shown only when a saved stop has one.
    case stopAlerts
}

/// What Home knows when it decides which sections to show.
struct HomeInput: Equatable, Sendable {
    var hasNextTrip = false
    var validTicketCount = 0
    var savedStopCount = 0
    var usualRouteCount = 0
    var nearbyCount = 0
    var savedLineOrConnectionCount = 0
    /// Saved places that are not stops (Home, Work, shortcuts and places).
    var savedPlaceCount = 0
    /// Agencies with a notice at a saved stop (one group per agency).
    var stopAlertCount = 0
}

enum HomeRules {
    /// The radius of the "nearby" stops, metres.
    static let nearbyRadius: Double = 500
    /// At most this many nearby stops on Home (the rest are on the nearby board).
    static let nearbyLimit = 3
    /// A usual route's check on Home is repeated when the last one is at least this old (seconds).
    static let usualRouteCheckAge: TimeInterval = 180

    /// The sections that show, in order. "Where to?" is always there: it is how Home starts a trip.
    static func visible(_ input: HomeInput) -> [HomeSection] {
        var sections: [HomeSection] = []
        if input.stopAlertCount > 0 { sections.append(.stopAlerts) }
        if input.hasNextTrip { sections.append(.nextTrip) }
        if input.validTicketCount > 0 { sections.append(.validTickets) }
        if input.savedStopCount > 0 { sections.append(.savedStops) }
        if input.usualRouteCount > 0 { sections.append(.usualRoutes) }
        if input.nearbyCount > 0 { sections.append(.nearby) }
        sections.append(.whereTo)
        if input.savedLineOrConnectionCount > 0 { sections.append(.saved) }
        return sections
    }

    /// Nothing saved, nothing near and no trip: Home says how to get something on it.
    static func isEmpty(_ input: HomeInput) -> Bool {
        !input.hasNextTrip && input.savedStopCount == 0 && input.savedPlaceCount == 0 && input.nearbyCount == 0
            && input.savedLineOrConnectionCount == 0
    }

    /// The trip Home shows: the followed one when it is among the upcoming trips, else the soonest.
    /// `upcoming` is in start order.
    static func nextTrip<T>(_ upcoming: [T], followedId: String?, id: (T) -> String) -> T? {
        if let followedId, let followed = upcoming.first(where: { id($0) == followedId }) { return followed }
        return upcoming.first
    }

    /// The ticket Home offers to show with a trip: only when exactly one is valid for it.
    static func singleTicket<T>(_ tickets: [T]) -> T? {
        tickets.count == 1 ? tickets[0] : nil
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

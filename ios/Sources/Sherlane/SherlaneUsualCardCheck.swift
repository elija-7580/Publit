// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import Observation

/// The usual routes' checks on Home (`SherlaneUsualStatus`), one result per route, shared by every card. A card asks for its
/// route when it appears, and only when it was never checked or its last check is old (`HomeRules.usualRouteNeedsCheck`).
/// A failed check is a failure on the card, never "no changes".
@MainActor
@Observable
final class UsualRouteChecks {
    static let shared = UsualRouteChecks()

    enum Outcome: Equatable, Sendable {
        /// The map answered and nothing on the route changed.
        case clear
        /// The map answered with a change to a line or a station of the route.
        case changed
        /// The map could not be asked; the card says so and offers Try again.
        case failed
        /// The route has a transit leg without an operator, so the map cannot be asked; nothing is said.
        case unavailable
    }

    struct Entry: Equatable, Sendable {
        let checkedAt: Date
        let outcome: Outcome
    }

    private(set) var entries: [Int: Entry] = [:]
    private var running: Set<Int> = []

    func entry(_ routeId: Int) -> Entry? { entries[routeId] }

    func isChecking(_ routeId: Int) -> Bool { running.contains(routeId) }

    /// Checks `route` over the next day. Without `force` it checks only when the route was never checked or the last check is old.
    func check(_ route: SherlaneJourney, force: Bool = false) async {
        guard !running.contains(route.id) else { return }
        guard force || HomeRules.usualRouteNeedsCheck(checkedAt: entries[route.id]?.checkedAt, now: Date()) else { return }
        running.insert(route.id)
        defer { running.remove(route.id) }

        let now = Date()
        let outcome: Outcome
        if let request = SherlaneUsualStatus.request(for: route, from: now, to: now.addingTimeInterval(24 * 60 * 60)) {
            do {
                let reply = try await SherlaneUsualStatus.check(request)
                if SherlaneUsualStatus.changeSignature(reply).isEmpty {
                    outcome = .clear
                } else {
                    outcome = .changed
                    await SherlaneUsualStatus.notifyIfChanged(route: route, reply: reply)
                }
            } catch {
                // A card that left the screen cancels its check; that is not a failure to show.
                if Task.isCancelled { return }
                outcome = .failed
            }
        } else {
            outcome = .unavailable
        }
        entries[route.id] = Entry(checkedAt: Date(), outcome: outcome)
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// When to show the quiet "Support Publit" card in Saved: only after Publit has helped for a while.
/// From the tenth live trip that reached its destination, never during a trip and never as a pop-up;
/// put away, it stays away for half a year. Supporters never see it. Only counters on the device,
/// nothing leaves the phone.
enum SupportNudge {
    static let arrivalsBeforeShowing = 10
    static let daysAfterDismissal = 180
    /// A one-time tip is not an entitlement the store reports later, so the app remembers it itself.
    static let daysAfterSupport = 365

    static let arrivalsKey = "supportNudge.arrivals"
    static let dismissedAtKey = "supportNudge.dismissedAt"
    static let supportedAtKey = "supportNudge.supportedAt"
    private static let lastTripKey = "supportNudge.lastTrip"

    /// Counts a trip that reached its destination, each trip once (the live trip screen reports it again
    /// when it reopens or live times make "arrived" flip).
    static func recordArrival(tripId: String, defaults: UserDefaults = .standard) {
        guard defaults.string(forKey: lastTripKey) != tripId else { return }
        defaults.set(tripId, forKey: lastTripKey)
        defaults.set(defaults.integer(forKey: arrivalsKey) + 1, forKey: arrivalsKey)
    }

    static func dismiss(now: Date = .now, defaults: UserDefaults = .standard) {
        defaults.set(now, forKey: dismissedAtKey)
    }

    /// A purchase went through (monthly or one-time): no card for a year, also after a relaunch.
    static func recordSupport(now: Date = .now, defaults: UserDefaults = .standard) {
        defaults.set(now, forKey: supportedAtKey)
    }

    static func shouldShow(now: Date = .now, supporter: Bool, defaults: UserDefaults = .standard) -> Bool {
        if let supportedAt = defaults.object(forKey: supportedAtKey) as? Date,
           now.timeIntervalSince(supportedAt) < Double(daysAfterSupport) * 86_400 { return false }
        return shouldShow(arrivals: defaults.integer(forKey: arrivalsKey),
                          dismissedAt: defaults.object(forKey: dismissedAtKey) as? Date, supporter: supporter, now: now)
    }

    static func shouldShow(arrivals: Int, dismissedAt: Date?, supporter: Bool, now: Date) -> Bool {
        guard !supporter, arrivals >= arrivalsBeforeShowing else { return false }
        if let dismissedAt, now.timeIntervalSince(dismissedAt) < Double(daysAfterDismissal) * 86_400 { return false }
        return true
    }
}

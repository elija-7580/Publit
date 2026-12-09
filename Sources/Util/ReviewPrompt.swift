// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// When to ask for a rating in the App Store: right after a success, never at the first start and
/// never after something went wrong. A success is a live trip that ended at the destination at most
/// five minutes late. From the third such trip on, at most once every 120 days and once per app
/// version; Apple shows the dialog at most three times a year anyway and may skip it. Only counters
/// on the device, nothing leaves the phone.
enum ReviewPrompt {
    static let arrivalsBeforeAsking = 3
    static let maxDelayMinutes = 5
    static let daysBetweenAsks = 120

    private static let arrivalsKey = "review.goodArrivals"
    private static let askedAtKey = "review.askedAt"
    private static let askedVersionKey = "review.askedVersion"
    private static let lastTripKey = "review.lastTrip"

    /// Late by this many minutes at the destination (negative when early), from the last ride or walk.
    static func arrivalDelay(_ itinerary: Itinerary) -> Int {
        guard let last = itinerary.legs.last else { return 0 }
        return Int((last.endTime.timeIntervalSince(last.scheduledEndTime) / 60).rounded())
    }

    /// Counts a trip that reached its destination (each trip once, also when the screen opens again or
    /// live times make "arrived" flip). True when now is a good moment to ask; the caller asks right away,
    /// while its screen is still there.
    static func recordArrival(_ itinerary: Itinerary, tripId: String, now: Date = .now,
                              version: String = appVersion, defaults: UserDefaults = .standard) -> Bool {
        guard defaults.string(forKey: lastTripKey) != tripId else { return false }
        defaults.set(tripId, forKey: lastTripKey)
        guard arrivalDelay(itinerary) <= maxDelayMinutes else { return false }
        let count = defaults.integer(forKey: arrivalsKey) + 1
        defaults.set(count, forKey: arrivalsKey)
        guard shouldAsk(arrivals: count, lastAsked: defaults.object(forKey: askedAtKey) as? Date,
                        lastVersion: defaults.string(forKey: askedVersionKey), version: version, now: now) else { return false }
        defaults.set(now, forKey: askedAtKey)
        defaults.set(version, forKey: askedVersionKey)
        return true
    }

    static func shouldAsk(arrivals: Int, lastAsked: Date?, lastVersion: String?, version: String, now: Date) -> Bool {
        guard arrivals >= arrivalsBeforeAsking else { return false }
        if lastVersion == version { return false }
        if let lastAsked, now.timeIntervalSince(lastAsked) < Double(daysBetweenAsks) * 86_400 { return false }
        return true
    }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
}

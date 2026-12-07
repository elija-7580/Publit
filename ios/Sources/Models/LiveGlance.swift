// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// What a started trip shows at a glance, for a look in a hurry: the platform that matters now and
/// how fresh the live times are.
enum LiveGlance {
    /// The platform for a stage: where the next ride leaves (walking to it, waiting for it) or where
    /// this ride arrives. `changed` when the live platform is not the planned one.
    static func platform(_ step: GuideStep, in it: Itinerary) -> (text: String, changed: Bool)? {
        guard it.legs.indices.contains(step.legIndex) else { return nil }
        let place: Place
        switch step.kind {
        case .wait:
            place = it.legs[step.legIndex].from
        case .walk:
            guard let next = it.legs[(step.legIndex + 1)...].first(where: \.isTransit) else { return nil }
            place = next.from
        case .ride:
            place = it.legs[step.legIndex].to
        case .arrive:
            return nil
        }
        if let change = place.platformChange { return (change.now, true) }
        return TransitLabels.clean(place.track).map { ($0, false) }
    }

    /// How current the times on the live trip are.
    enum Freshness: Equatable {
        /// Live times, loaded this many minutes ago.
        case live(minutes: Int)
        /// Loaded fine, but the operators publish no live times for this trip: timetable times.
        case timetable
        /// The last load is too long ago; the times are as of then.
        case stale(since: Date)
        /// Loading failed (no connection, server): the times are as of the last good load.
        case offline(since: Date)

        var isProblem: Bool {
            switch self {
            case .stale, .offline: return true
            case .live, .timetable: return false
            }
        }
    }

    /// Older than this the times count as not current. The open live trip loads every 30 s.
    static let staleAfter: TimeInterval = 150

    /// - Parameters:
    ///   - refreshedAt: the last good load; nil when none yet (then `savedAt` counts).
    ///   - failedAt: the last failed load, if it came after the last good one.
    static func freshness(refreshedAt: Date?, savedAt: Date, failedAt: Date?, hasLiveTimes: Bool, now: Date) -> Freshness {
        let since = refreshedAt ?? savedAt
        let age = now.timeIntervalSince(since)
        // One failed load right after a good one says little: a failure counts once the times are a minute old.
        if let failedAt, failedAt > since, age > 60 { return .offline(since: since) }
        if refreshedAt == nil || age > staleAfter { return .stale(since: since) }
        if !hasLiveTimes { return .timetable }
        return .live(minutes: max(0, Int(age / 60)))
    }

    static func hasLiveTimes(_ it: Itinerary) -> Bool { it.transitLegs.contains(where: \.realTime) }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// Ink & Dot 2.0 (experiment, Dec 2026): the colour a step of the live trip gets, decided only by numbers the
/// app already has (`TransferInfo`, `SmartRouting`, the live times of a leg). No new thresholds: tight is
/// `TransferInfo.isTight`, sure is the smart routing's own level.
/// Green means confirmed on time, orange late, tight or at risk, red cancelled or missed (docs/design §10).
enum PhaseTone: Equatable, Sendable {
    /// Nothing to say: ink.
    case neutral
    /// Confirmed by live times.
    case onTime
    /// Late, tight or uncertain.
    case atRisk
    /// Cancelled or missed.
    case broken

    /// A change: cancelled or missed is broken; tight, "should work" or risky is at risk; a safe change whose two
    /// ends are both live is on time; anything else stays neutral.
    static func change(_ info: TransferInfo, chance: SmartRouting.Change.Level?) -> PhaseTone {
        if info.isCancelled || info.isMissed { return .broken }
        if info.isTight || chance == .likely || chance == .risky { return .atRisk }
        if chance == .safe, info.arrivalIsLive, info.departureIsLive { return .onTime }
        return .neutral
    }

    /// A departure: cancelled is broken; a live time later than planned is at risk; a live time as planned is on
    /// time; a timetable time is neutral (it is not confirmed).
    static func departure(_ leg: Leg) -> PhaseTone {
        if leg.cancelled == true || leg.from.cancelled == true { return .broken }
        guard leg.realTime else { return .neutral }
        return leg.delayMinutes > 0 ? .atRisk : .onTime
    }

    /// Worth a warning line with a symbol (never colour alone).
    var warns: Bool { self == .atRisk || self == .broken }
}

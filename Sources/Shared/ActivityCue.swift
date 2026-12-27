// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// What the Live Activity counts down to, picked when it is drawn.
///
/// Without the app running, nothing updates the activity: a countdown to "Leave in" stood at 0:00 until
/// the phone was unlocked, though the trip had long moved on. The activity carries the later times too
/// (the vehicle's departure or arrival, the trip's arrival), and iOS draws it again at its stale date,
/// which is set just after each countdown ends (`LiveTripActivity.staleDate`). So the next one still ahead
/// is shown: "Departs in", then "Arrive in".
enum ActivityCue: Equatable, Sendable {
    case leave, departs, getOff, arrive

    /// What fits even in the minimal island, where there is no headline to explain the time.
    enum Display: Equatable {
        case cancelled, stops(Int), timer(ActivityCue, Date), clock(Date)
    }

    static func display(phase: String, nextEvent: Date, legTime: Date?, boarding: Bool, arrival: Date,
                        stopsLeft: Int?, now: Date) -> Display {
        if phase == "cancelled" { return .cancelled }
        if let target = pick(phase: phase, nextEvent: nextEvent, legTime: legTime, boarding: boarding,
                             arrival: arrival, now: now) {
            if target.cue == .getOff, let stopsLeft { return .stops(stopsLeft) }
            return .timer(target.cue, target.at)
        }
        return .clock(arrival)
    }

    /// The countdown at `now`: the first of the planned event, the vehicle's time and the arrival that is
    /// still ahead. Nil once all are over (the clock time is shown then).
    static func pick(phase: String, nextEvent: Date, legTime: Date?, boarding: Bool, arrival: Date,
                     now: Date) -> (cue: ActivityCue, at: Date)? {
        guard phase != "arrived", phase != "cancelled" else { return nil }
        if nextEvent > now {
            switch phase {
            case "beforeLeaving": return (.leave, nextEvent)
            case "riding": return (.getOff, nextEvent)
            default: return (nextEvent >= arrival ? .arrive : .departs, nextEvent)
            }
        }
        // The planned event is over: the vehicle (its departure while waiting, else its arrival), then the trip's end.
        if let legTime, legTime > now, legTime < arrival { return (boarding ? .departs : .getOff, legTime) }
        if arrival > now { return (.arrive, arrival) }
        return nil
    }

    /// When the activity should be drawn again by itself: just after the countdown on screen ends.
    static func staleDate(nextEvent: Date, legTime: Date?, arrival: Date, now: Date, slack: TimeInterval = 20) -> Date? {
        let ahead = [nextEvent, legTime, arrival].compactMap { $0 }.filter { $0 > now }.min()
        return ahead.map { $0.addingTimeInterval(slack) }
    }
}

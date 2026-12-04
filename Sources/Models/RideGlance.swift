// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The ride at a glance, like the line display above the doors (and the "Fahrtverlauf" of ÖBB Scotty):
/// where you are, the next stops and where you get off, on one line that never needs scrolling.
///
/// Studies of passenger information on board agree on the order: the current or next stop first, then
/// how many stops are left and where to get off, then the change after it. The stops in between are
/// only counted (`gap`), except the next ones, which riders check to see they are on the right train.
enum RideGlance {
    enum Mark: Equatable, Sendable { case past, here, next, ahead, getOff }

    enum Node: Equatable, Sendable {
        /// A stop of the ride (index into `Leg.allStops`).
        case stop(index: Int, mark: Mark)
        /// Stops left out between two shown ones.
        case gap(count: Int)
    }

    /// At most `slots` stops: one behind you (or the boarding stop), the stop you are at or heading to,
    /// the ones after it while room is left, and always the stop to get off at, last.
    static func nodes(count: Int, progress: TripProgress, slots: Int = 5) -> [Node] {
        guard count >= 2 else { return count == 1 ? [.stop(index: 0, mark: .getOff)] : [] }
        let last = count - 1
        let slots = max(slots, 3)
        // The stop that matters now: where you are, or the next one when between stops.
        let (focus, focusMark): (Int, Mark) = {
            switch progress {
            case .notStarted: return (0, .here)
            case .atStop(let i): return (min(i, last), .here)
            case .between(let i, _): return (min(i + 1, last), .next)
            case .finished: return (last, .here)
            }
        }()
        if focus == last { // At or just before the stop to get off: the stop behind you, then that stop.
            var out: [Node] = []
            if focus > 1 { out.append(.gap(count: focus - 1)) }
            out.append(.stop(index: focus - 1, mark: .past))
            out.append(.stop(index: last, mark: focusMark == .next ? .getOff : .here))
            return out
        }
        var out: [Node] = []
        if focus > 0 { out.append(.stop(index: focus - 1, mark: .past)) }
        out.append(.stop(index: focus, mark: focusMark))
        // Room for the stops right after the focus; the stop to get off always takes the last slot.
        let shownStops = out.count
        let room = slots - shownStops - 1
        var i = focus + 1
        while i < last, i - focus <= room { out.append(.stop(index: i, mark: .ahead)); i += 1 }
        if i < last { out.append(.gap(count: last - i)) }
        out.append(.stop(index: last, mark: .getOff))
        return out
    }

    /// "Next: Museumsquartier · 3 stops to Volkstheater" as one sentence for VoiceOver.
    static func spoken(stops: [String], progress: TripProgress) -> String {
        guard let target = stops.last else { return "" }
        let left = TripGuide.stopsLeft(progress, count: stops.count)
        var parts: [String] = []
        switch progress {
        case .atStop(let i) where stops.indices.contains(i): parts.append(L10n.f("Now at %@", stops[i]))
        case .between(let i, _) where stops.indices.contains(i + 1): parts.append(L10n.f("Next: %@", stops[i + 1]))
        case .notStarted: if let first = stops.first { parts.append(L10n.f("Board at %@", first)) }
        default: break
        }
        if left > 0 { parts.append(L10n.f("in %@", Fmt.stops(left)) + " " + L10n.f("Get off at %@", target)) }
        return parts.joined(separator: ". ")
    }
}

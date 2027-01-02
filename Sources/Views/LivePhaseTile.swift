// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Where "See alternatives" searches from: the place and time of the problem, and the words to show above the
/// connections. A nil place is where you are, a nil time now.
struct PhaseAlternatives: Equatable {
    var point: LatLon?
    var time: Date?
    var message: String
}

/// What is wrong on the trip right now, for the tile you are on: red when it no longer works (missed, off the
/// route, cancelled), orange when a change ahead is at risk.
struct PhaseProblem: Equatable {
    var tone: PhaseTone
    var text: String
    var alternatives: PhaseAlternatives
}

/// Ink & Dot 2.0 (experiment, Dec 2026): one tile of the live trip that leads with what matters in its phase.
/// Boarding: line, direction, platform, departure. Riding: where to get off, the minutes left, the stops left.
/// Changing: the platform to go to and the real time to spare. A problem: what is wrong and the next step.
/// Same numbers as the standard tile (`TransferInfo`, `SmartRouting`, the guide's progress); only the order,
/// the size and the colour change. One figure, one action, no yellow dot (the map has it).
struct LivePhaseTile: View {
    let tile: TripTile
    let steps: [GuideStep]
    let itinerary: Itinerary
    let destination: String
    let live: Int
    let now: Date
    /// Where you are on the ride under way.
    let rideProgress: TripProgress?
    /// What went wrong on the trip right now (missed, off the route, cancelled), for the tile you are on.
    let problem: PhaseProblem?
    let selected: Bool
    let height: CGFloat
    let onSelect: () -> Void
    let onAlternatives: (PhaseAlternatives) -> Void

    private struct Fact {
        var text: String
        var tone: PhaseTone = .neutral
        var strong = false
    }

    private struct Figure {
        var value: String
        var unit: String
        var tone: PhaseTone
        var spoken: String
    }

    private struct Warning {
        var tone: PhaseTone
        var text: String
        var alternatives: PhaseAlternatives?
    }

    private struct Shape {
        var badge: Leg?
        var title: String
        var facts: [Fact]
        var figure: Figure?
        var warning: Warning?
    }

    private var isNow: Bool { tile.steps.contains(live) }

    var body: some View {
        let shape = self.shape
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onSelect) {
                main(shape)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressableRow)
            .accessibilityAddTraits(selected ? .isSelected : [])
            if let w = shape.warning {
                PhaseWarning(tone: w.tone, text: w.text,
                             actionTitle: w.alternatives == nil ? nil : L10n.t("See alternatives"),
                             action: action(for: w.alternatives))
            }
        }
        .padding(.horizontal, 16).padding(.vertical, shape.warning == nil ? 12 : 6)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .leading)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .strokeBorder(selected ? Color.ink.opacity(0.35) : Color.primary.opacity(0.06)))
        .animation(.snappy, value: selected)
        .accessibilityElement(children: .contain) // keeps the warning's own identifiers
        .accessibilityIdentifier("livePhaseTile")
    }

    private func main(_ shape: Shape) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    if let badge = shape.badge { LineBadge(badge, compact: true) }
                    Text(verbatim: shape.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Color.ink)
                        // One line, shrinking a little before it cuts: two lines broke "Klinikum Groß-hadern".
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                if !shape.facts.isEmpty {
                    HStack(spacing: 0) {
                        ForEach(Array(shape.facts.enumerated()), id: \.offset) { i, fact in
                            if i > 0 { Text(verbatim: " · ").foregroundStyle(.secondary) }
                            Text(verbatim: fact.text)
                                .fontWeight(fact.strong ? .semibold : .regular)
                                .foregroundStyle(fact.tone == .neutral ? (fact.strong ? Color.ink : Color.secondary) : fact.tone.color)
                        }
                    }
                    .font(.footnote).monospacedDigit().lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if let f = shape.figure {
                PhaseFigure(value: f.value, unit: f.unit, tone: f.tone, spoken: f.spoken)
            }
        }
    }

    // MARK: - What each phase leads with

    private var shape: Shape {
        var s: Shape
        switch tile.kind {
        case .start: s = board
        case .ride: s = ride
        case .change: s = change
        case .arrive: s = arrive
        }
        // A problem right now outranks everything the tile would say: the problem and the way out.
        if isNow, let problem {
            s.warning = Warning(tone: problem.tone, text: problem.text, alternatives: problem.alternatives)
        }
        return s
    }

    /// Board: the line and its direction, the platform, the departure; the minutes until it leaves.
    private var board: Shape {
        let leg = itinerary.legs[tile.legIndex]
        guard leg.isTransit else { return arrive }
        let tone = PhaseTone.departure(leg)
        var facts: [Fact] = []
        if let track = platform(leg) {
            facts.append(Fact(text: PlatformWord.long(track, mode: leg.mode), tone: leg.from.platformChange != nil ? .atRisk : .neutral, strong: true))
        }
        facts.append(Fact(text: Fmt.time(leg.startTime, tz: leg.from.tz), tone: tone == .onTime ? .neutral : tone))
        if leg.realTime, leg.delayMinutes > 0 { facts.append(Fact(text: "+\(leg.delayMinutes) min", tone: .atRisk, strong: true)) }
        let walk = walkSeconds
        if walk >= 60 { facts.append(Fact(text: L10n.f("%@ walk", Fmt.duration(seconds: walk)))) }
        var warning: Warning?
        if tone == .broken {
            let text = L10n.f("%@ is cancelled", leg.lineName)
            warning = Warning(tone: .broken, text: text, alternatives: PhaseAlternatives(point: nil, time: nil, message: text))
        } else if let change = leg.from.platformChange {
            warning = Warning(tone: .atRisk, text: PlatformWord.f("Platform changed (was %@)", change.scheduled, mode: leg.mode))
        }
        return Shape(badge: leg, title: leg.shownDirection ?? leg.to.name, facts: facts,
                     figure: tone == .broken ? nil : minutes(until: leg.startTime, tone: tone == .onTime ? .neutral : tone),
                     warning: warning)
    }

    /// Ride: where to get off, the stops left, the time there; the minutes left.
    private var ride: Shape {
        let leg = itinerary.legs[tile.legIndex]
        let progress: TripProgress = isNow ? (rideProgress ?? .notStarted) : (tile.steps[0] < live ? .finished : .notStarted)
        var facts: [Fact] = []
        if isNow {
            let left = TripGuide.stopsLeft(progress, count: leg.allStops.count)
            facts.append(Fact(text: left <= 1 ? L10n.t("Next stop") : Fmt.stops(left), strong: true))
            facts.append(Fact(text: L10n.f("arrive %@", Fmt.time(leg.endTime, tz: leg.to.tz))))
        } else {
            if let track = platform(leg) { facts.append(Fact(text: PlatformWord.long(track, mode: leg.mode), strong: true)) }
            facts.append(Fact(text: "\(Fmt.time(leg.startTime, tz: leg.from.tz)) – \(Fmt.time(leg.endTime, tz: leg.to.tz))"))
        }
        let cancelled = PhaseTone.departure(leg) == .broken
        let text = L10n.f("%@ is cancelled", leg.lineName)
        return Shape(badge: leg, title: L10n.f("Get off at %@", leg.to.name), facts: facts,
                     figure: isNow && !cancelled ? minutes(until: leg.endTime, tone: .neutral) : nil,
                     warning: cancelled ? Warning(tone: .broken, text: text, alternatives: PhaseAlternatives(point: nil, time: nil, message: text)) : nil)
    }

    /// Change: the platform to go to (or the stop to walk to), when the next one leaves and how far it is;
    /// the minutes to spare after the walk, coloured only when they mean something.
    private var change: Shape {
        let next = itinerary.legs[tile.legIndex]
        guard let info = TransferInfo(before: tile.legIndex, in: itinerary) else { return board }
        let chance = LiveChanges.chance(into: tile.legIndex, in: itinerary)
        let throughRun = chance?.source == .throughRun
        let tone = throughRun ? PhaseTone.neutral : PhaseTone.change(info, chance: chance?.level)
        let title: String = {
            if throughRun { return L10n.t("Stay on board") }
            if info.changesStation { return L10n.f("Walk to %@", info.departureStop.name) }
            if let track = platform(next) { return PlatformWord.f("Go to platform %@", track, mode: next.mode) }
            return L10n.f("Change at %@", info.arrivalStop.name)
        }()
        var facts: [Fact] = []
        let leaves = info.departureTime.timeIntervalSince(now)
        if isNow, leaves > 0, leaves < 2 * 3600 {
            facts.append(Fact(text: L10n.f("Departs in %@", Fmt.duration(seconds: Int(leaves.rounded(.up)))), strong: true))
        } else {
            if !title.contains(info.arrivalStop.name) { facts.append(Fact(text: info.arrivalStop.name, strong: true)) }
            facts.append(Fact(text: Fmt.time(info.departureTime, tz: info.departureStop.tz)))
        }
        if info.walkSeconds >= 60 { facts.append(Fact(text: L10n.f("%@ walk", Fmt.duration(seconds: info.walkSeconds)))) }
        let ask = { (text: String) in PhaseAlternatives(point: info.arrivalStop.coordinate, time: info.arrivalTime, message: text) }
        var warning: Warning?
        switch tone {
        case .broken:
            let text = LiveChanges.spare(info)
            warning = Warning(tone: .broken, text: text, alternatives: ask(text))
        case .atRisk:
            let text = info.isTight ? L10n.t("Tight change") : chance.map(LiveChanges.verdict) ?? L10n.t("Tight change")
            warning = Warning(tone: .atRisk, text: text, alternatives: ask(text))
        case .neutral, .onTime:
            if let moved = next.from.platformChange {
                warning = Warning(tone: .atRisk, text: PlatformWord.f("Platform changed (was %@)", moved.scheduled, mode: next.mode))
            }
        }
        let spare = max(0, info.spareSeconds)
        let figure: Figure? = throughRun || tone == .broken ? nil
            : Figure(value: "\(spare / 60)", unit: L10n.t("to spare"), tone: tone,
                     spoken: L10n.f("%@ to spare", Fmt.duration(seconds: spare)))
        return Shape(badge: throughRun ? nil : next, title: title, facts: facts, figure: figure, warning: warning)
    }

    /// Arrive: where, when; the minutes left on the last walk.
    private var arrive: Shape {
        let last = itinerary.legs[itinerary.legs.count - 1]
        var facts = [Fact(text: L10n.f("arrive %@", Fmt.time(last.endTime, tz: last.to.tz)))]
        let walk = walkSeconds
        if walk >= 60 { facts.append(Fact(text: L10n.f("%@ walk", Fmt.duration(seconds: walk)))) }
        let arrived = steps[tile.step(live: live)].kind == .arrive
        return Shape(badge: nil, title: L10n.f("Arrive at %@", destination), facts: facts,
                     figure: isNow && !arrived ? minutes(until: last.endTime, tone: .neutral) : nil, warning: nil)
    }

    // MARK: - Helpers

    private func action(for request: PhaseAlternatives?) -> (() -> Void)? {
        guard let request else { return nil }
        return { onAlternatives(request) }
    }

    /// The platform as it is now (a change on the day wins), cleaned of feed noise.
    private func platform(_ leg: Leg) -> String? {
        leg.from.platformChange?.now ?? TransitLabels.clean(leg.from.track)
    }

    /// The walks in this tile, in seconds.
    private var walkSeconds: Int {
        tile.steps.reduce(0) { sum, i in
            let step = steps[i]
            return step.kind == .walk ? sum + itinerary.legs[step.legIndex].duration : sum
        }
    }

    /// Minutes until a moment, large; hours from two hours on; nothing a day or more ahead (the time says it).
    private func minutes(until date: Date, tone: PhaseTone) -> Figure? {
        let left = max(0, Int((date.timeIntervalSince(now) / 60).rounded(.up)))
        if left >= 24 * 60 { return nil }
        if left >= 120 {
            return Figure(value: "\(left / 60)", unit: "h", tone: tone, spoken: Fmt.duration(seconds: left * 60))
        }
        return Figure(value: "\(left)", unit: "min", tone: tone, spoken: Fmt.duration(seconds: left * 60))
    }
}

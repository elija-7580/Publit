// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The ride at a glance under the stage card, always in view with the panel down: the line display
/// above the doors as one card. Where you are (yellow dot), the stop behind you, the next ones, the stops
/// left out counted, and the stop to get off at with its time. A tap opens the ride with every stop.
struct RideGlanceCard: View {
    let leg: Leg
    let progress: TripProgress
    var onTap: () -> Void = {}
    /// Inside the ride's own card of the live trip (Dec 2026): no card of its own, no tap.
    var embedded = false
    /// On the ride under way: the minutes to the stop to get off at, next to the stops left.
    var minutesLeft: Int? = nil

    static let height: CGFloat = 92

    var body: some View {
        if embedded {
            content
        } else {
            content
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height, alignment: .leading)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.primary.opacity(0.06)))
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .onTapGesture(perform: onTap)
                .accessibilityAddTraits(.isButton)
        }
    }

    @ViewBuilder
    private var content: some View {
        let stops = leg.allStops
        let nodes = RideGlance.nodes(count: stops.count, progress: progress)
        let left = TripGuide.stopsLeft(progress, count: stops.count)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                LineBadge(leg, compact: true)
                if let direction = leg.shownDirection {
                    Text(verbatim: direction).font(.footnote.weight(.semibold)).lineLimit(1)
                }
                Spacer(minLength: 6)
                Text(verbatim: left == 0 ? L10n.t("Next stop") : Fmt.stops(left))
                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    .contentTransition(.numericText(countsDown: true))
                if let minutesLeft {
                    // The minutes to the stop to get off at, large: the number that matters on board.
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(verbatim: "\(minutesLeft)").font(.title3.weight(.heavy).monospacedDigit())
                            .contentTransition(.numericText(countsDown: true))
                        Text(verbatim: "min").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    }
                    .fixedSize()
                }
            }
            rail(nodes)
                .frame(height: 16)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let focus = focusStop(nodes, stops: stops), focus.index != stops.count - 1 {
                    Text(verbatim: focus.text).font(.footnote.weight(.semibold)).lineLimit(1)
                }
                Spacer(minLength: 6)
                if let last = stops.last {
                    HStack(spacing: 4) {
                        Text(verbatim: last.name).font(.footnote.weight(.bold)).lineLimit(1)
                        Text(verbatim: Fmt.time(leg.endTime, tz: leg.to.tz)).font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .layoutPriority(1)
                }
            }
        }
        .animation(.snappy, value: progress)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: RideGlance.spoken(stops: stops.map(\.name), progress: progress)))
        .accessibilityIdentifier("liveRideGlance")
    }

    /// "Next: Museumsquartier" / "Now: Karlsplatz" / "Board at Karlsplatz" for the stop that matters now.
    private func focusStop(_ nodes: [RideGlance.Node], stops: [Place]) -> (index: Int, text: String)? {
        for node in nodes {
            guard case .stop(let i, let mark) = node, stops.indices.contains(i) else { continue }
            switch (mark, progress) {
            case (.here, .notStarted): return (i, L10n.f("Board at %@", stops[i].name))
            case (.here, _): return (i, L10n.f("Now at %@", stops[i].name))
            case (.next, _): return (i, L10n.f("Next: %@", stops[i].name))
            default: continue
            }
        }
        return nil
    }

    /// The stops as rings on the line's stroke: behind you faded, the rest in the line's colour, the stops left
    /// out as a small count. Evenly spaced: this is a diagram, not a map.
    private func rail(_ nodes: [RideGlance.Node]) -> some View {
        let color = leg.lineStroke
        let faded = color.opacity(0.35)
        return HStack(spacing: 0) {
            ForEach(Array(nodes.enumerated()), id: \.offset) { n, node in
                if n > 0 {
                    // The stretch before this node is travelled once this node is behind you or where you are.
                    Capsule().fill(isTravelled(node) ? faded : color).frame(height: 4)
                }
                switch node {
                case .stop(_, let mark):
                    dot(mark, color: color, faded: faded)
                case .gap(let count):
                    Text(verbatim: "+\(count)")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .frame(height: 16)
                        .background(Color.inkFill, in: Capsule())
                        .fixedSize()
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func isTravelled(_ node: RideGlance.Node) -> Bool {
        switch node {
        case .stop(_, let mark): return mark == .past || (mark == .here && progress != .notStarted)
        case .gap: return false
        }
    }

    @ViewBuilder
    private func dot(_ mark: RideGlance.Mark, color: Color, faded: Color) -> some View {
        switch mark {
        case .here, .next:
            Circle().fill(Color.signature).frame(width: 16, height: 16)
                .overlay(Circle().strokeBorder(Color.surface, lineWidth: 3))
        case .getOff:
            Circle().fill(Color.surface).frame(width: 16, height: 16)
                .overlay(Circle().strokeBorder(Color.ink, lineWidth: 4))
        case .past:
            Circle().fill(Color.surface).frame(width: 10, height: 10)
                .overlay(Circle().strokeBorder(faded, lineWidth: 2.5))
        case .ahead:
            Circle().fill(Color.surface).frame(width: 10, height: 10)
                .overlay(Circle().strokeBorder(color, lineWidth: 2.5))
        }
    }
}

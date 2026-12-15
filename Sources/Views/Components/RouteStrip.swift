// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The rides of a route in the list, readable at a glance: one chip per ride with its full line
/// name, in order, and a thin strip below that shows how the time is split between riding, walking
/// and waiting. Replaces the proportional bar that squeezed names into its blocks ("Flix…", empty
/// slivers for a 2 min bus, minutes under each block; feedback on build 114, Vienna → Bolzano).
struct RouteStrip: View {
    let itinerary: Itinerary
    /// The thin time strip under the chips ("Show connection timelines" in Settings).
    var showsTime = true

    var body: some View {
        // Room between the chips and the strip, and between the pieces of each (feedback on build 116:
        // "good, but a bit looser").
        VStack(alignment: .leading, spacing: 11) {
            RouteLineChips(itinerary: itinerary)
            if showsTime {
                RouteTimeStrip(itinerary: itinerary).frame(height: 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(RouteLineChips.spoken(itinerary))
        .accessibilityIdentifier("routeStrip")
    }
}

/// The rides as chips. When they don't fit on one line, short rides shrink to their mode symbol,
/// then the rest is counted ("+2"), so no name is ever cut in the middle.
struct RouteLineChips: View {
    let itinerary: Itinerary

    /// A ride shorter than this shows only its mode symbol when space runs out.
    static let shortRide = 15 * 60
    /// From this walk on, a walk between rides is shown as a small walker.
    static let walkWorthShowing = 5 * 60

    private enum Piece: Hashable {
        case ride(Int)
        case walk(minutes: Int)
    }

    var body: some View {
        let rides = itinerary.legs.indices.filter { itinerary.legs[$0].isTransit }
        ViewThatFits(in: .horizontal) {
            row(pieces(withWalks: true), shrinkShort: false)
            row(pieces(withWalks: false), shrinkShort: false)
            row(pieces(withWalks: false), shrinkShort: true)
            ForEach(Array(stride(from: rides.count - 1, through: 1, by: -1)), id: \.self) { shown in
                row(Array(rides.prefix(shown)).map(Piece.ride), shrinkShort: true, more: rides.count - shown)
            }
        }
    }

    private func pieces(withWalks: Bool) -> [Piece] {
        itinerary.legs.indices.compactMap { i in
            let leg = itinerary.legs[i]
            if leg.isTransit { return .ride(i) }
            guard withWalks, leg.duration >= Self.walkWorthShowing else { return nil }
            return .walk(minutes: max(1, Int((Double(leg.duration) / 60).rounded())))
        }
    }

    private func row(_ pieces: [Piece], shrinkShort: Bool, more: Int = 0) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { index, piece in
                if index > 0 {
                    Image(systemName: "chevron.compact.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.tertiary)
                }
                switch piece {
                case .ride(let i):
                    let leg = itinerary.legs[i]
                    if shrinkShort && leg.duration < Self.shortRide || leg.lineName.isEmpty {
                        ModeChip(leg: leg)
                    } else {
                        LineBadge(leg, compact: true).fixedSize()
                    }
                case .walk(let minutes):
                    HStack(spacing: 1) {
                        Image(systemName: "figure.walk")
                        Text(verbatim: "\(minutes)")
                    }
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
                }
            }
            if more > 0 {
                Text(verbatim: "+\(more)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .fixedSize()
            }
        }
    }

    /// "Bus 13A, Regional train RJX 19972, Bus FlixBus N874".
    static func spoken(_ it: Itinerary) -> String {
        it.transitLegs.map { "\(ModeStyle.label($0.mode)) \($0.lineName)" }.joined(separator: ", ")
    }
}

/// A ride as its mode symbol in the line's colour, for short rides when names don't fit.
private struct ModeChip: View {
    let leg: Leg

    var body: some View {
        Image(systemName: ModeStyle.symbol(leg.mode))
            .font(.caption.weight(.bold))
            .foregroundStyle(leg.lineTextColor)
            .frame(width: 26, height: 20)
            .background(leg.lineColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.12), lineWidth: 0.5))
    }
}

/// How the route's own time is split: rides in their line colour, walks grey, waiting left open.
/// Each route uses its own start and end, so a long night trip and a short hop both fill the width.
struct RouteTimeStrip: View {
    let itinerary: Itinerary
    /// A ride never gets thinner than this, so a 2 min bus still shows.
    static let minimumRideWidth: CGFloat = 4
    /// Air between two pieces that touch, so each ride reads as its own piece.
    static let gap: CGFloat = 3

    var body: some View {
        GeometryReader { geo in
            let start = itinerary.startTime
            let span = max(itinerary.endTime.timeIntervalSince(start), 60)
            let width = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.12))
                ForEach(Array(itinerary.legs.enumerated()), id: \.offset) { _, leg in
                    let x = max(0, min(width, leg.startTime.timeIntervalSince(start) / span * width))
                    let end = max(x, min(width, leg.endTime.timeIntervalSince(start) / span * width))
                    let w = min(width - x, max(end - x, leg.isTransit ? Self.minimumRideWidth : 1))
                    // Half the gap off each inner end; never below the minimum width of a ride.
                    let lead = x > 0 ? Self.gap / 2 : 0
                    let trail = x + w < width ? Self.gap / 2 : 0
                    let inner = max(leg.isTransit ? Self.minimumRideWidth : 1, w - lead - trail)
                    Capsule()
                        .fill(leg.isTransit ? AnyShapeStyle(leg.lineStroke) : AnyShapeStyle(Color.secondary.opacity(0.45)))
                        .frame(width: max(0, min(inner, width - x - lead)))
                        .offset(x: x + lead)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The one note under a route ("Change at Bolzano may be tight"): a plain line with the colour only
/// in a small round plate behind the symbol, so it reads as advice and leaves the line colours the
/// loudest thing in the row (tester feedback Dec 2026: a filled pink banner per route was too much).
struct RouteNoteLine: View {
    let text: String
    let tint: Color
    var symbol = "exclamationmark.triangle.fill"

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: symbol)
                .font(.caption2.weight(.bold))
                .foregroundStyle(tint)
                .frame(width: 22, height: 22)
                .background(tint.opacity(0.14), in: Circle())
            Text(verbatim: text).foregroundStyle(Color.ink).lineLimit(2)
        }
        .font(.footnote.weight(.medium))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("routeNote")
    }
}

/// "Earlier connections" above the routes and "Later connections" below them: a clear, centred
/// button with the time it continues from, instead of a plain text row.
struct MoreRoutesButton: View {
    enum Direction { case earlier, later }
    let direction: Direction
    let title: String
    /// "Before 7:41 PM" / "After 9:13 AM".
    let detail: String?
    let loading: Bool
    /// Stretched across the list (false: only as wide as its text, e.g. above the list's status).
    var fill = true
    let action: () -> Void

    var body: some View {
        // Not `.disabled` while loading: the capsule keeps its colour and only the spinner says it is busy.
        Button { if !loading { action() } } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(Color.signature).frame(width: 26, height: 26)
                    if loading {
                        ProgressView().controlSize(.mini).tint(.black)
                    } else {
                        Image(systemName: direction == .earlier ? "arrow.up" : "arrow.down")
                            .font(.caption.weight(.bold)).foregroundStyle(.black)
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
                    if let detail {
                        Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.leading, 8).padding(.trailing, 18).padding(.vertical, 7)
            .background(Color.secondary.opacity(0.12), in: Capsule())
            // A thumb-sized target (44 pt, Fitts, docs/design §5) even where the capsule is smaller.
            .frame(minHeight: 44)
            .frame(maxWidth: fill ? .infinity : nil)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        // A light tick when the new routes are in (loading ends), felt where the eye may be elsewhere.
        .sensoryFeedback(.impact(weight: .light), trigger: loading) { was, now in was && !now }
        .accessibilityLabel(detail.map { "\(title), \($0)" } ?? title)
    }
}

extension View {
    /// "Earlier/Later connections" as a row of its own between the cards: no card behind it, no lines.
    func moreRoutesRow() -> some View {
        listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

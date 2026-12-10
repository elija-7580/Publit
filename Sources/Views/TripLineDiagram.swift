// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The whole trip as one line, the way ÖBB Scotty shows a connection: every station where you get on, change
/// or get off with its time and platform on a continuous rail, each ride in its line's colour with its stops
/// folded ("5 stops"), walks as dots, changes with the time to spare. Where you are is the yellow dot: on
/// the station you wait at, on the walk you are on, or on the stop of the ride you are at or heading to (that
/// ride is unfolded). Rows of the `List` in the live trip's panel; a tap shows that stage in detail.
struct TripLineDiagram: View {
    let itinerary: Itinerary
    let steps: [GuideStep]
    let live: Int
    /// The stage shown in detail above (highlighted); nil for the whole trip.
    let shown: Int?
    let destination: String
    /// Where you are on the ride under way.
    let rideProgress: TripProgress?
    let onShow: (Int) -> Void

    /// Rides unfolded by hand (the one under way is unfolded by itself).
    @State private var unfolded: Set<Int> = []
    /// The one under way folded by hand.
    @State private var folded: Set<Int> = []

    var body: some View {
        let legs = itinerary.legs
        let liveStep = steps[safe: live]
        ForEach(legs.indices, id: \.self) { i in
            let leg = legs[i]
            if leg.isTransit {
                transitRows(leg, index: i, liveStep: liveStep)
            } else if i > 0, i < legs.count - 1, legs[i - 1].isTransit,
                      let next = legs[(i + 1)...].firstIndex(where: \.isTransit), TransferInfo(before: next, in: itinerary) != nil {
                // A change on foot: the change row says it (time to spare, platforms), not "Walk to …".
                EmptyView()
            } else {
                walkRow(leg, index: i, liveStep: liveStep)
            }
        }
        arrivalRow
    }

    // MARK: Rides

    @ViewBuilder
    private func transitRows(_ leg: Leg, index i: Int, liveStep: GuideStep?) -> some View {
        let wait = steps.firstIndex { $0.kind == .wait && $0.legIndex == i }
        let ride = steps.firstIndex { $0.kind == .ride && $0.legIndex == i }
        let waitingHere = liveStep?.kind == .wait && liveStep?.legIndex == i
        let ridingThis = liveStep?.kind == .ride && liveStep?.legIndex == i
        let doneBefore = (wait ?? 0) < live && !waitingHere
        let doneAfter = (ride ?? 0) < live
        let stops = leg.allStops
        let open = ridingThis ? !folded.contains(i) : unfolded.contains(i)
        let color = leg.lineStroke
        // A change into this ride: one row before it, with the time to spare and how sure.
        if let info = TransferInfo(before: i, in: itinerary) {
            DiagramRow(time: nil, top: .dots, bottom: .dots, node: .none, color: color, done: doneBefore,
                       action: { if let wait { onShow(wait) } }) {
                LiveChangeRow(info: info, chance: LiveChanges.chance(into: i, in: itinerary),
                              exit: LiveChanges.exit(before: i, in: itinerary), done: false)
            }
            .listRowBackground(rowBackground(wait))
            .accessibilityIdentifier("liveChangeRow")
        }
        // Get on: the station, its time and platform.
        DiagramRow(time: leg.startTime, scheduled: leg.scheduledStartTime, tz: leg.from.tz,
                   top: i == 0 ? .none : .dots, bottom: .line(done: doneAfter || ridingThis),
                   node: waitingHere ? .you : .station, color: color, done: doneBefore,
                   action: { if let wait { onShow(wait) } }) {
            stationText(leg.from.name, platform: leg.from.track, changed: leg.from.platformChange != nil)
        }
        .listRowBackground(rowBackground(wait))
        // The ride: line, direction, stops folded or open.
        DiagramRow(time: nil, top: .line(done: doneAfter || ridingThis), bottom: .line(done: doneAfter), node: .none,
                   color: color, done: doneAfter, action: {
            withAnimation(.snappy(duration: 0.2)) {
                if ridingThis { if folded.contains(i) { folded.remove(i) } else { folded.insert(i) } }
                else if unfolded.contains(i) { unfolded.remove(i) } else { unfolded.insert(i) }
            }
        }) {
            HStack(spacing: 8) {
                LineBadge(leg, compact: true)
                VStack(alignment: .leading, spacing: 2) {
                    if let d = leg.shownDirection { Text(verbatim: d).font(.subheadline.weight(.semibold)).lineLimit(1) }
                    Text(verbatim: [stops.count > 2 ? Fmt.stops(stops.count - 1) : nil,
                                    Fmt.duration(seconds: leg.duration)].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if stops.count > 2 {
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
        }
        .listRowBackground(rowBackground(ride))
        .accessibilityHint(Text(open ? L10n.t("Hide stops") : L10n.t("Show stops")))
        if open, stops.count > 2 {
            ForEach(1..<(stops.count - 1), id: \.self) { s in
                let mark = ridingThis ? LiveTripView.stopState(s, progress: rideProgress ?? .notStarted, count: stops.count)
                    : (doneAfter ? .past : .ahead)
                DiagramRow(time: stops[s].arrival ?? stops[s].departure, tz: stops[s].tz,
                           top: .line(done: mark == .past || mark == .here), bottom: .line(done: mark == .past),
                           node: mark == .here || mark == .next ? .you : .stop, color: color, done: mark == .past, small: true) {
                    Text(verbatim: stops[s].name).font(.footnote.weight(mark == .here || mark == .next ? .bold : .regular))
                        .strikethrough(stops[s].cancelled == true).lineLimit(1)
                }
                .listRowBackground(rowBackground(ride))
            }
        }
        // Get off: the station, its time, platform and which way out.
        DiagramRow(time: leg.endTime, scheduled: leg.scheduledEndTime, tz: leg.to.tz,
                   top: .line(done: doneAfter), bottom: i == itinerary.legs.count - 1 ? .none : .dots,
                   node: .station, color: color, done: doneAfter, action: { if let ride { onShow(ride) } }) {
            VStack(alignment: .leading, spacing: 4) {
                stationText(leg.to.name, platform: leg.to.track, changed: leg.to.platformChange != nil)
                if let advice = ExitAdvice.forRide(i, in: itinerary.legs), advice.short != nil {
                    ExitAdviceLine(advice: advice).font(.footnote)
                }
            }
        }
        .listRowBackground(rowBackground(ride))
    }

    // MARK: Walks and the destination

    private func walkRow(_ leg: Leg, index i: Int, liveStep: GuideStep?) -> some View {
        let step = steps.firstIndex { $0.kind == .walk && $0.legIndex == i }
        let here = liveStep?.kind == .walk && liveStep?.legIndex == i
        let done = step.map { $0 < live } ?? (liveStep.map { $0.legIndex > i } ?? false)
        let target = itinerary.legs[(i + 1)...].first(where: \.isTransit)?.from.name
            ?? (i == itinerary.legs.count - 1 ? destination : ItineraryDetailView.placeName(leg.to))
        let detail = [leg.distance.map { Fmt.distance(meters: $0) }, Fmt.duration(seconds: leg.duration)]
            .compactMap { $0 }.joined(separator: " · ")
        return DiagramRow(time: i == 0 ? leg.startTime : nil, tz: leg.from.tz, top: i == 0 ? .none : .dots, bottom: .dots,
                          node: here ? .you : (i == 0 ? .station : .none), color: .secondary, done: done,
                          action: { if let step { onShow(step) } }) {
            HStack(spacing: 8) {
                Image(systemName: leg.streetSymbol).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: leg.goTo(target)).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
        .listRowBackground(rowBackground(step))
    }

    private var arrivalRow: some View {
        let last = itinerary.legs.last
        let step = steps.indices.last
        let arrived = steps[safe: live]?.kind == .arrive
        return DiagramRow(time: itinerary.endTime, tz: last?.to.tz, top: last?.isTransit == true ? .none : .dots, bottom: .none,
                          node: arrived ? .you : .destination, color: .secondary, done: false,
                          action: { if let step { onShow(step) } }) {
            Text(verbatim: destination).font(.subheadline.weight(.bold)).lineLimit(2)
        }
        .listRowBackground(rowBackground(step))
    }

    private func stationText(_ name: String, platform: String?, changed: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: name).font(.subheadline.weight(.semibold)).lineLimit(2)
            Spacer(minLength: 4)
            if let track = TransitLabels.clean(platform) {
                Text(verbatim: L10n.f("Pl. %@", track))
                    .font(.footnote.weight(changed ? .bold : .regular))
                    .foregroundStyle(changed ? Color.delay : Color.secondary)
                    .fixedSize()
            }
        }
    }

    private func rowBackground(_ step: Int?) -> Color {
        step != nil && step == shown ? Color.inkFill : Color.surface
    }
}

/// One row of the diagram: the time on the left, the rail through the row (no gaps between rows), the node.
/// With `action` the whole row is the button; the list-row settings (insets, no separator) sit on the row
/// itself, so tappable and plain rows share one axis for rail, times and names (feedback on build 156:
/// stations sat further right than the stops between them, with separators and gaps in the line).
struct DiagramRow<Content: View>: View {
    enum Segment: Equatable { case none, dots, line(done: Bool) }
    enum Node { case none, station, stop, you, destination }

    var time: Date? = nil
    var scheduled: Date? = nil
    var tz: String? = nil
    let top: Segment
    let bottom: Segment
    let node: Node
    let color: Color
    let done: Bool
    var small = false
    /// The timetable marks the time as approximate: shown with "~".
    var approximate = false
    /// Tapping the row; nil for a row that only shows.
    var action: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    /// Wide enough for "12:59 PM" on one line, the same column as the route timeline.
    static var timeWidth: CGFloat { TimelineTime.width }
    /// Every row at least a list row's height, so the rail runs through without gaps between rows.
    static var minHeight: CGFloat { 44 }

    var body: some View {
        Group {
            if let action {
                Button(action: action) { row }.buttonStyle(.plain)
            } else {
                row
            }
        }
        .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 16))
        .listRowSeparator(.hidden)
    }

    @ViewBuilder private var row: some View {
        let delay = time.flatMap { t in scheduled.map { Int((t.timeIntervalSince($0) / 60).rounded()) } } ?? 0
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .trailing, spacing: 0) {
                if let time {
                    Text(verbatim: (approximate ? "~" : "") + Fmt.time(time, tz: tz))
                        .font((small ? Font.footnote : .subheadline).monospacedDigit().weight(small ? .regular : .semibold))
                    if delay > 0 {
                        Text(verbatim: "+\(delay)").font(.caption2.weight(.semibold).monospacedDigit()).foregroundStyle(Color.delay)
                    }
                }
            }
            .frame(width: Self.timeWidth, alignment: .trailing)
            .lineLimit(1).minimumScaleFactor(0.7)
            Color.clear.frame(width: 16, height: 1)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, small ? 6 : 10)
        .frame(minHeight: Self.minHeight)
        .background(alignment: .leading) {
            rail.frame(width: 16).padding(.leading, Self.timeWidth + 10).accessibilityHidden(true)
        }
        .opacity(done ? 0.55 : 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var rail: some View {
        ZStack {
            VStack(spacing: 0) {
                segment(top)
                segment(bottom)
            }
            switch node {
            case .none: EmptyView()
            case .station:
                Circle().fill(Color.surface).frame(width: 14, height: 14)
                    .overlay(Circle().strokeBorder(Color.ink, lineWidth: 3))
            case .stop:
                Circle().fill(Color.surface).frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder(color, lineWidth: 2.5))
            case .you:
                Circle().fill(Color.signature).frame(width: 16, height: 16)
                    .overlay(Circle().strokeBorder(Color.surface, lineWidth: 3))
                    .shadow(color: .black.opacity(0.15), radius: 1)
            case .destination:
                Image(systemName: "flag.checkered").font(.caption.weight(.bold))
                    .frame(width: 18, height: 18)
                    .background(Color.surface, in: Circle())
            }
        }
    }

    @ViewBuilder
    private func segment(_ s: Segment) -> some View {
        switch s {
        case .none: Color.clear
        case .dots:
            // A walk: a row of dots, as on the route screen.
            GeometryReader { g in
                VStack(spacing: 4) {
                    ForEach(0..<max(1, Int(g.size.height / 8)), id: \.self) { _ in
                        Circle().fill(Color.secondary.opacity(0.6)).frame(width: 4, height: 4)
                    }
                }
                .frame(width: g.size.width, height: g.size.height, alignment: .top)
                .clipped()
            }
        case .line(let travelled):
            Rectangle().fill(travelled ? color.opacity(0.35) : color).frame(width: 4)
        }
    }
}

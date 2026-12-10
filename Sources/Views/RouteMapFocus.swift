// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI
import MapKit

// Where a route changes, clearly on its map, and one step of it at a time (#221, feedback from
// Reddit: "the map doesn't show the transfer points at all … I would expect click on them to move
// the map to where it is referring to"). The route map, the trip overview and the iPad map share it.

/// The places you get on and off along a route: a ring in the line's colour with the stop's name,
/// and the badge of the line you board there above it. Marks outside the step being shown fade.
struct RouteChangeMarks: MapContent {
    let itinerary: Itinerary
    var focusedLeg: Int? = nil
    /// The stop names (MapKit hides those that collide); off in the small picture at the top.
    var showsNames = true

    /// Faded marks while one step is shown: still there, so you see where the step sits in the route.
    static let fadedOpacity = 0.4

    private func isStrong(_ point: RouteChangePoint) -> Bool {
        focusedLeg.map { RouteChangePoints.touches(point, leg: $0, in: itinerary) } ?? true
    }

    var body: some MapContent {
        let points = RouteChangePoints.of(itinerary)
        ForEach(Array(points.enumerated()), id: \.offset) { _, point in
            Annotation(showsNames ? point.name : "", coordinate: point.coordinate.clCoordinate, anchor: .center) {
                ChangePointMark(role: point.role, color: itinerary.legs[point.legIndex].lineStroke)
                    .opacity(isStrong(point) ? 1 : Self.fadedOpacity)
            }
        }
        // The line you board at each stop, like the chain of lines above the steps.
        ForEach(Array(points.filter { $0.role == .board }.enumerated()), id: \.offset) { _, point in
            Annotation("", coordinate: point.coordinate.clCoordinate, anchor: .bottom) {
                LineBadge(itinerary.legs[point.legIndex], compact: true)
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .padding(.bottom, 11)
                    .opacity(isStrong(point) ? 1 : Self.fadedOpacity)
                    .accessibilityLabel(Text(L10n.f("Board at %@", point.name)))
            }
        }
    }
}

/// A change on the map: bigger than the old 10 pt ring and in the colour of the line you board,
/// so it stands out next to a dotted walk. Where you get off to walk on, a smaller dark ring.
struct ChangePointMark: View {
    let role: RouteChangePoint.Role
    let color: Color

    var body: some View {
        switch role {
        case .board:
            Circle().fill(.white).frame(width: 16, height: 16)
                .overlay(Circle().strokeBorder(color, lineWidth: 4))
                .overlay(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
        case .alight:
            Circle().fill(.white).frame(width: 13, height: 13)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.75), lineWidth: 3))
                .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
        }
    }
}

/// The trip overview on the full screen: the whole route, or the step it was opened from framed
/// with the others faded; the card at the bottom goes through the steps one by one.
struct RouteMapScreen: View {
    let itinerary: Itinerary
    @State var focusedLeg: Int?
    let onDone: () -> Void

    /// Room the step card takes at the bottom, so a framed step is not hidden under it.
    private static let cardRoom: CGFloat = 190

    var body: some View {
        NavigationStack {
            RouteMap(itinerary: itinerary, previewInsets: EdgeInsets(top: 0, leading: 0, bottom: Self.cardRoom, trailing: 0),
                     focusedLeg: focusedLeg)
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .bottom) {
                    RouteStepCard(itinerary: itinerary, focusedLeg: $focusedLeg)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                }
                .navigationTitle(Text("Trip overview"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done", action: onDone) }
                }
        }
    }
}

/// One step of the route under the map, with the steps before and after one tap away.
struct RouteStepCard: View {
    let itinerary: Itinerary
    @Binding var focusedLeg: Int?

    var body: some View {
        HStack(spacing: 8) {
            stepButton(by: -1, symbol: "chevron.left", label: "Previous step")
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    if let focusedLeg {
                        Text(L10n.f("Step %lld of %lld", focusedLeg + 1, itinerary.legs.count))
                            .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Button("Whole route") { move(to: nil) }
                            .font(.footnote.weight(.semibold))
                            .accessibilityIdentifier("routeMapWholeRoute")
                    } else {
                        Text("Whole route").font(.headline)
                        Spacer(minLength: 0)
                    }
                }
                if let focusedLeg, let leg = itinerary.legs[safe: focusedLeg] {
                    summary(leg)
                } else {
                    RouteSummary(itinerary: itinerary, showsTimes: false)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            stepButton(by: 1, symbol: "chevron.right", label: "Next step")
        }
        .padding(12)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 2)
        .accessibilityIdentifier("routeStepCard")
    }

    @ViewBuilder
    private func summary(_ leg: Leg) -> some View {
        if leg.isTransit {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    LineBadge(leg)
                    DirectionLabel(direction: leg.shownDirection, circular: leg.isCircular).lineLimit(1)
                }
                Text(verbatim: "\(Fmt.time(leg.startTime, tz: leg.from.tz))  \(L10n.f("Board at %@", leg.from.name))")
                    .font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(verbatim: "\(Fmt.time(leg.endTime, tz: leg.to.tz))  \(L10n.f("Get off at %@", leg.to.name))")
                    .font(.subheadline).lineLimit(2)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text(verbatim: "\(ModeStyle.label(leg.mode)) · \(Fmt.duration(seconds: leg.duration))")
                } icon: {
                    Image(systemName: leg.rental.map { $0.kind.symbol } ?? ModeStyle.symbol(leg.mode))
                }
                .font(.subheadline.weight(.semibold))
                Text(L10n.f("From %@", leg.from.name == "START" ? L10n.t("Start") : ItineraryDetailView.placeName(leg.from)))
                    .font(.subheadline).lineLimit(2)
                Text(L10n.f(leg.mode == "WALK" ? "Walk to %@" : "to %@", ItineraryDetailView.placeName(leg.to)))
                    .font(.subheadline).lineLimit(2)
            }
        }
    }

    private func stepButton(by delta: Int, symbol: String, label: LocalizedStringKey) -> some View {
        let target = RouteChangePoints.step(from: focusedLeg, by: delta, in: itinerary)
        return Button { move(to: target) } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 36, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .foregroundStyle(target == nil ? Color.secondary.opacity(0.4) : Color.inkAction)
        .disabled(target == nil)
        .accessibilityLabel(Text(label))
    }

    private func move(to index: Int?) {
        withAnimation(.snappy(duration: 0.25)) { focusedLeg = index }
    }
}

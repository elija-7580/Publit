// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI
import MapKit

// Disruptions on a map (see `DisruptionMap`): the building block for route, live trip, trip and
// line maps. Draw it after the route lines, so the red dashes lie on top of the line's colour.

/// A stretch that does not run: red dashes on a white casing. A sign at each stop with an alert.
struct DisruptionMarks: MapContent {
    let disruption: DisruptionMap
    /// Signs only where the map is big enough to read them (not in the small picture at the top).
    var showsSigns = true

    var body: some MapContent {
        ForEach(Array(disruption.closures.enumerated()), id: \.offset) { _, closure in
            MapPolyline(coordinates: closure.path.map(\.clCoordinate))
                .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            MapPolyline(coordinates: closure.path.map(\.clCoordinate))
                .stroke(Color.danger, style: StrokeStyle(lineWidth: 4, lineCap: .butt, lineJoin: .round, dash: [7, 5]))
        }
        if showsSigns {
            ForEach(Array(disruption.warnings.enumerated()), id: \.offset) { _, warning in
                Annotation(warning.kind, coordinate: warning.coordinate.clCoordinate, anchor: .bottom) {
                    DisruptionSign(warning: warning)
                }
            }
        }
    }
}

/// A warning triangle above the stop; tap for the operator's headline.
struct DisruptionSign: View {
    let warning: DisruptionMap.Warning
    @State private var open = false

    var body: some View {
        Button { withAnimation(.snappy(duration: 0.2)) { open.toggle() } } label: {
            VStack(spacing: 4) {
                if open, !warning.title.isEmpty {
                    Text(warning.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: 220, alignment: .leading)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(Color.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                        .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .bottom)))
                }
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .bold))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, DisruptionSign.tint(warning))
                    .padding(5)
                    .background(Circle().fill(Color.surface))
                    .overlay(Circle().strokeBorder(DisruptionSign.tint(warning), lineWidth: 2))
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .padding(.bottom, 8)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(L10n.f("Disruption at %@: %@", warning.stop,
                                        warning.title.isEmpty ? warning.kind : warning.title)))
        .accessibilityAddTraits(.isButton)
    }

    static func tint(_ warning: DisruptionMap.Warning) -> Color { warning.severe ? .danger : .delay }
}

extension GoogleMapContent {
    /// The same marks on a Google map: red closures and a coloured pin per sign.
    mutating func add(_ disruption: DisruptionMap, showsSigns: Bool = true) {
        for closure in disruption.closures {
            lines.append(.init(points: closure.path, color: .danger, width: 4))
        }
        guard showsSigns else { return }
        for w in disruption.warnings {
            pins.append(.init(coordinate: w.coordinate,
                              kind: .marker(title: w.title.isEmpty ? w.kind : "\(w.kind): \(w.title)",
                                            color: DisruptionSign.tint(w))))
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The Plan form's options in one row of three tiles: route options, "Anywhere nearby" (#223) and
/// "Plan in sections" (#144). They used to be three full-width rows with a gap each, which made the
/// form long (feedback on build 116). At accessibility text sizes the tiles would be too narrow, so
/// the three rows come back there.
struct PlanOptionsTiles: View {
    @Bindable var plan: PlanModel
    let openSections: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 8) {
                RouteOptionsButton(compact: true)
                AreaRadiusButton(plan: plan)
                sections(tile: false)
            }
            .buttonStyle(.borderless)
        } else {
            HStack(alignment: .top, spacing: 8) {
                RouteOptionsButton(tile: true)
                AreaRadiusButton(plan: plan, tile: true)
                sections(tile: true)
            }
            // Three keys in one list row: each answers only its own tap.
            .buttonStyle(.borderless)
        }
    }

    private func sections(tile: Bool) -> some View {
        Button(action: openSections) {
            if tile {
                PlanOptionTile(symbol: "point.topleft.down.to.point.bottomright.curvepath", title: L10n.t("Plan in sections"),
                               value: L10n.t("Stop in between"), active: false)
            } else {
                // The same soft capsule row as "Route options" (docs/design: one row type).
                HStack(spacing: 8) {
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.secondary)
                        .accessibilityHidden(true)
                    Text("Plan in sections").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 40)
                .background(Color.inkFill, in: Capsule())
                .contentShape(Capsule())
            }
        }
        .accessibilityIdentifier("planInSections")
    }
}

/// One option tile: its symbol on top, the name, and the current value below. Set options get an
/// ink edge, so a changed filter is seen without reading.
struct PlanOptionTile: View {
    let symbol: String
    let title: String
    let value: String
    let active: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(alignment: .leading, spacing: 3) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(active ? Color.ink : Color.secondary)
                .frame(height: 24, alignment: .leading)
                .padding(.bottom, 4)
                .accessibilityHidden(true)
            Text(verbatim: title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2, reservesSpace: true)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.leading)
            Text(verbatim: value)
                .font(.caption)
                .foregroundStyle(active ? Color.ink : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 11).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color.inkFill, in: shape)
        .overlay { if active { shape.strokeBorder(Color.ink.opacity(0.5), lineWidth: 1.5) } }
        .contentShape(shape)
    }
}

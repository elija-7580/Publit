// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The Plan form's options in one row of chips under the time: "Route options" (its filters when set),
/// "Anywhere nearby" (#223), then the one-tap filters (`PlanQuickFilterChips`: direct, less walking,
/// step-free …). Before Dec 2026 these were three big tiles plus a second row of filters above the
/// routes; one scrolling row keeps all of them one tap away with far less height. A set option is an
/// ink chip, so a changed filter is seen without reading. "Plan in sections" moved into the From/To card.
struct PlanOptionsRow: View {
    @Bindable var plan: PlanModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                RouteOptionsButton(chip: true)
                AreaRadiusButton(plan: plan, chip: true)
                Capsule().fill(Color.inkFill).frame(width: 1.5, height: 20).accessibilityHidden(true)
                PlanQuickFilterChips()
            }
            .padding(.vertical, 2)
            // Several keys in one list row: each answers only its own tap.
            .buttonStyle(.borderless)
        }
        .contentMargins(.horizontal, 0, for: .scrollContent)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.t("Filters"))
    }
}

/// A chip of the Plan form's options row: symbol and title in a fill capsule; set, it turns ink.
struct PlanOptionChip: View {
    let symbol: String
    let title: String
    let active: Bool

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.caption.weight(.semibold)).accessibilityHidden(true)
            Text(verbatim: title).font(.subheadline.weight(.semibold)).lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(minHeight: 36)
        .foregroundStyle(active ? Color.onInk : Color.primary)
        .background(active ? Color.ink : Color.inkFill, in: Capsule())
        .contentShape(Capsule())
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

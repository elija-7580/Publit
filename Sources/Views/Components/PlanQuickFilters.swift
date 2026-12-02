// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The row of one-tap filters above the routes in Plan (`PlanQuickFilter`): fill capsules,
/// a switched-on filter in ink. A tap changes the route options and the routes are searched again.
struct PlanQuickFilters: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let options = app.routeOptions
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(PlanQuickFilter.ordered(for: options)) { f in
                    let on = f.isOn(options)
                    Button {
                        withAnimation(.snappy(duration: 0.2)) { app.setRouteOptions(f.toggled(app.routeOptions)) }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: f.symbol).font(.caption.weight(.semibold)).accessibilityHidden(true)
                            Text(verbatim: f.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .frame(minHeight: 34)
                        .foregroundStyle(on ? Color.onInk : Color.primary)
                        .background(on ? Color.ink : Color.inkFill, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("quickFilter-\(f.rawValue)")
                }
            }
            .padding(.vertical, 5)
        }
        .contentMargins(.horizontal, 0, for: .scrollContent)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.t("Filters"))
    }
}

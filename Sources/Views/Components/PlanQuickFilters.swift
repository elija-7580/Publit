// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The one-tap filters of Plan (`PlanQuickFilter`): fill capsules, a switched-on filter in ink. A tap
/// changes the route options and the routes are searched again. They sit in the form's options row
/// (`PlanOptionsRow`), after "Route options" and "Anywhere nearby".
struct PlanQuickFilterChips: View {
    @Environment(AppState.self) private var app

    // Dec 2026: one "Filters" menu with a tick per filter, and the filters that are on as ink chips with an x.
    // All six as chips either ran off a scrolling row or, wrapped, pushed the routes below the fold.
    var body: some View {
        let options = app.routeOptions
        let on = PlanQuickFilter.allCases.filter { $0.isOn(options) }
        Menu {
            ForEach(PlanQuickFilter.allCases) { f in
                Toggle(isOn: Binding(get: { f.isOn(app.routeOptions) },
                                     set: { _ in withAnimation(.snappy(duration: 0.2)) { app.setRouteOptions(f.toggled(app.routeOptions)) } })) {
                    Label(f.title, systemImage: f.symbol)
                }
            }
        } label: {
            PlanOptionChip(symbol: "line.3.horizontal.decrease",
                           title: on.isEmpty ? L10n.t("Filters") : "\(L10n.t("Filters")) · \(on.count)", active: false)
        }
        .menuActionDismissBehavior(.disabled)
        .accessibilityIdentifier("quickFilterMenu")
        ForEach(on) { f in
            Button {
                withAnimation(.snappy(duration: 0.2)) { app.setRouteOptions(f.toggled(app.routeOptions)) }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: f.symbol).font(.caption.weight(.semibold)).accessibilityHidden(true)
                    Text(verbatim: f.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Image(systemName: "xmark").font(.caption2.weight(.bold)).accessibilityHidden(true)
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .frame(minHeight: 36)
                .foregroundStyle(Color.onInk)
                .background(Color.ink, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isSelected)
            .accessibilityHint(Text("Remove"))
            .accessibilityIdentifier("quickFilter-\(f.rawValue)")
        }
    }
}

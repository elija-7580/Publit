// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The one-tap filters of Plan (`PlanQuickFilter`): fill capsules, a switched-on filter in ink. A tap
/// changes the route options and the routes are searched again. They sit in the form's options row
/// (`PlanOptionsRow`), after "Route options" and "Anywhere nearby".
struct PlanQuickFilterChips: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let options = app.routeOptions
        ForEach(PlanQuickFilter.ordered(for: options)) { f in
            let on = f.isOn(options)
            Button {
                withAnimation(.snappy(duration: 0.2)) { app.setRouteOptions(f.toggled(app.routeOptions)) }
            } label: {
                PlanOptionChip(symbol: f.symbol, title: f.title, active: on)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("quickFilter-\(f.rawValue)")
        }
    }
}

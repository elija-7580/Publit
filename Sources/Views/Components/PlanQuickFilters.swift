// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The one-tap filters of Plan (`PlanQuickFilter`): fill capsules, a switched-on filter in ink. A tap
/// changes the route options and the routes are searched again. They sit in the form's options row
/// (`PlanOptionsRow`), after "Route options" and "Anywhere nearby".
struct PlanQuickFilterChips: View {
    @Environment(AppState.self) private var app
    /// "Only routes with this line" (#323): the line is typed in an alert.
    @State private var askingLine = false
    @State private var lineDraft = ""

    // Dec 2026: one "Filters" menu with a tick per filter, and the filters that are on as ink chips with an x.
    // All six as chips either ran off a scrolling row or, wrapped, pushed the routes below the fold.
    var body: some View {
        let options = app.routeOptions
        let on = PlanQuickFilter.allCases.filter { $0.isOn(options) }
        let line = app.plan.line
        let count = on.count + (line == nil ? 0 : 1)
        Menu {
            ForEach(PlanQuickFilter.allCases) { f in
                Toggle(isOn: Binding(get: { f.isOn(app.routeOptions) },
                                     set: { _ in withAnimation(.snappy(duration: 0.2)) { app.setRouteOptions(f.toggled(app.routeOptions)) } })) {
                    Label(f.title, systemImage: f.symbol)
                }
            }
            Divider()
            // Wish #48: ride the line the rider knows works ("Bus 4"), not what the router prefers.
            Button {
                lineDraft = app.plan.line ?? ""
                askingLine = true
            } label: {
                Label(line.map { L10n.f("Line %@", $0) } ?? L10n.t("Only routes with this line"), systemImage: Self.lineSymbol)
            }
            .accessibilityIdentifier("quickFilterLine")
        } label: {
            PlanOptionChip(symbol: "line.3.horizontal.decrease",
                           title: count == 0 ? L10n.t("Filters") : "\(L10n.t("Filters")) · \(count)", active: false)
        }
        .menuActionDismissBehavior(.disabled)
        .accessibilityIdentifier("quickFilterMenu")
        .alert(L10n.t("Only routes with this line"), isPresented: $askingLine) {
            TextField(L10n.t("Line, e.g. 4 or U3"), text: $lineDraft)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .accessibilityIdentifier("lineFilterField")
            Button(L10n.t("Show routes")) {
                withAnimation(.snappy(duration: 0.2)) { app.plan.line = RouteLineFilter.cleaned(lineDraft) }
            }
            if app.plan.line != nil {
                Button(L10n.t("Show all routes"), role: .destructive) {
                    withAnimation(.snappy(duration: 0.2)) { app.plan.line = nil }
                }
            }
            Button(L10n.t("Cancel"), role: .cancel) {}
        } message: {
            Text(verbatim: L10n.t("Plan lists only routes that ride this line."))
        }
        ForEach(on) { f in
            activeChip(symbol: f.symbol, title: f.title, identifier: "quickFilter-\(f.rawValue)") {
                app.setRouteOptions(f.toggled(app.routeOptions))
            }
        }
        if let line {
            activeChip(symbol: Self.lineSymbol, title: L10n.f("Line %@", line), identifier: "quickFilter-line") {
                app.plan.line = nil
            }
        }
    }

    static let lineSymbol = "point.topleft.down.to.point.bottomright.curvepath"

    /// A filter that is on: an ink chip with an x; a tap switches it off.
    private func activeChip(symbol: String, title: String, identifier: String, remove: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { remove() }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.caption.weight(.semibold)).accessibilityHidden(true)
                Text(verbatim: title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Image(systemName: "xmark").font(.caption2.weight(.bold)).accessibilityHidden(true)
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .frame(minHeight: 36)
            .foregroundStyle(Color.onInk)
            .background(Color.ink, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(.isSelected)
        .accessibilityHint(Text("Remove"))
        .accessibilityIdentifier(identifier)
    }
}

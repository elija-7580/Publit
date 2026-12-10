// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Plan before a search (Dec 2026): Home, Work and own shortcuts, then the saved connections, each one
/// tap from its routes, so the empty planner is a start page instead of a blank form. Recent searches
/// stay in the place search (feedback 2026-11-17).
struct PlanStartSections: View {
    @Environment(AppState.self) private var app
    @Environment(FavoritesStore.self) private var favorites
    /// Home or Work being changed from a long press (wish #53).
    @State private var settingRole: PlaceRole?

    /// Saved connections shown here; the rest are under Saved.
    static let connectionLimit = 4

    var body: some View {
        let roles = PlaceRole.allCases.filter { favorites.place(for: $0) != nil }
        let shortcuts = favorites.shortcuts
        if !roles.isEmpty || !shortcuts.isEmpty {
            Section {
                ForEach(roles, id: \.self) { role in
                    if let p = favorites.place(for: role) {
                        Button { routes(to: p) } label: {
                            PlaceKeyRow(symbol: role.symbol, title: role.title, detail: p.name, routes: true)
                        }
                        .buttonStyle(.pressableRow)
                        // Change the address right here; before, only a swipe under Saved did (wish #53).
                        .contextMenu {
                            Button { settingRole = role } label: { Label("Change", systemImage: "pencil") }
                            Button(role: .destructive) { favorites.clear(role) } label: { Label("Remove", systemImage: "trash") }
                        }
                        .accessibilityIdentifier("planStart-\(role)")
                    }
                }
                ForEach(shortcuts) { p in
                    Button { routes(to: p) } label: {
                        PlaceKeyRow(symbol: p.shownSymbol, title: p.name, detail: p.subtitle, routes: true)
                    }
                    .buttonStyle(.pressableRow)
                }
            } header: {
                Text("Home and Work")
            }
            .inkCard()
            .sheet(item: $settingRole) { role in
                PlaceSearchView(title: "Set \(role.title)", allowCurrentLocation: false) { endpoint in
                    if case .place(let p) = endpoint { favorites.set(p, as: role) }
                }
            }
        }
        let connections = Array(favorites.connections.prefix(Self.connectionLimit))
        if !connections.isEmpty {
            Section {
                ForEach(connections) { c in
                    Button { app.route(c) } label: {
                        PlaceKeyRow(symbol: "arrow.triangle.swap", title: c.from.name, detail: "→ " + c.to.name, routes: true)
                    }
                    .buttonStyle(.pressableRow)
                    .contextMenu {
                        Button { app.route(c.reversed) } label: { Label("Way back", systemImage: "arrow.uturn.backward") }
                    }
                    .accessibilityIdentifier("planStartConnection")
                }
            } header: {
                Text("Connections")
            }
            .inkCard()
        }
    }

    /// Routes from the current start (usually here) to the place, searched at once.
    private func routes(to place: SavedPlace) {
        app.route(to: place, source: .favorite)
        app.plan.searchStarted = true
    }
}

/// Over the routes (Dec 2026, like Citymapper and Google Maps): public transport and each way the whole
/// way (walk, bike, car) with its time, in one row of tiles. Public transport is the list below; a street
/// tile opens that route. Replaces the "Other ways" list under the routes.
struct PlanModeTiles: View {
    let bestTransit: Int?
    let comparisons: [StreetComparison]
    let onOpen: (Itinerary) -> Void

    var body: some View {
        HStack(spacing: 8) {
            tile(symbol: "tram.fill", title: L10n.t("Transit"), time: bestTransit, selected: true, action: nil)
                .accessibilityIdentifier("modeTile-transit")
            ForEach(comparisons) { c in
                tile(symbol: ModeStyle.symbol(c.mode), title: ModeStyle.label(c.mode), time: c.duration, selected: false) {
                    onOpen(c.itinerary)
                }
                .accessibilityIdentifier("compare-\(c.mode)")
            }
        }
        .padding(.vertical, 4)
    }

    private func tile(symbol: String, title: String, time: Int?, selected: Bool, action: (() -> Void)?) -> some View {
        Button { action?() } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.subheadline.weight(.semibold)).accessibilityHidden(true)
                Text(verbatim: time.map { Fmt.duration(seconds: $0) } ?? "–")
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(selected ? Color.onInk : Color.primary)
            .background(selected ? Color.ink : Color.inkFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.pressable)
        .allowsHitTesting(action != nil)
        .accessibilityLabel(Text(verbatim: "\(title), \(time.map { Fmt.duration(seconds: $0) } ?? "")"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The saved bike and scooter docks on Nearby (the MAUI app's dock cards, 10.12.2026): one card each, in the order they were
/// saved. Each card loads on its own: its live count every minute while on screen, its history once (the bars' "now" moves
/// with the clock, not with a new read).
struct SavedDockSections: View {
    @Environment(FavoritesStore.self) private var favorites

    var body: some View {
        ForEach(favorites.docks) { dock in
            SavedDockCard(dock: dock) { favorites.removeDock(dock.key) }
        }
    }
}

/// One saved dock: its live count and when it was confirmed, the usual day by hour in the dock's zone, and one fact line.
/// A dock the map no longer has says so and offers Remove; a failed load says so with Try again.
struct SavedDockCard: View {
    let dock: SavedDock
    let onRemove: () -> Void

    private enum Load: Equatable {
        case loading
        /// The map no longer has the dock (its key is `Gone`, or its history is 404).
        case gone
        case failed(String)
        case loaded(DockLiveWire, DockHistoryWire)
    }

    @State private var load: Load = .loading
    @State private var attempt = 0
    @State private var now = Date()

    var body: some View {
        Section {
            HStack(spacing: 10) {
                Image(systemName: DockCards.isScooter(formFactor) ? "scooter" : "bicycle")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(verbatim: dock.name).font(.headline).lineLimit(1)
                Spacer()
                // The star takes the dock off Nearby, as on the map's card.
                Button(action: onRemove) {
                    Image(systemName: "star.fill").foregroundStyle(Color.ink)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("Remove saved dock"))
            }
            content
        }
        .inkCard()
        .task(id: "\(dock.key)|\(attempt)") { await run() }
    }

    private var formFactor: String? {
        if case .loaded(let live, _) = load { return live.formFactor ?? dock.formFactor }
        return dock.formFactor
    }

    @ViewBuilder
    private var content: some View {
        switch load {
        case .loading:
            LogoLoader(size: 32).frame(maxWidth: .infinity)
        case .gone:
            EmptyState(title: L10n.t("This dock is no longer on the map."), systemImage: "mappin.slash") {
                Button("Remove", action: onRemove).buttonStyle(.soft)
            }
        case .failed(let message):
            EmptyState(title: L10n.t("Couldn't load this dock."), systemImage: "exclamationmark.triangle",
                       message: message == L10n.t("Couldn't load this dock.") ? nil : message) {
                Button("Try again") { attempt += 1 }.buttonStyle(.soft)
            }
        case .loaded(let live, let history):
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: DockCards.liveLine(live, savedFormFactor: dock.formFactor)).font(.title3.weight(.bold))
                    if let updated = DockCards.updatedLine(live) {
                        Text(verbatim: updated).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if let bars = DockCards.bars(history, capacity: live.capacity, now: now) {
                    let title = DockCards.barsTitle(bars, history)
                    Text(verbatim: title).font(.footnote).foregroundStyle(.secondary)
                    HourBars(fractions: bars.fractions, nowHour: bars.nowHour,
                             description: title + ". " + L10n.t("Now") + ": \(bars.nowHour)h")
                    if let fact = DockCards.fact(history) {
                        Text(verbatim: fact).font(.subheadline)
                    }
                } else if let note = DockCards.note(history, capacity: live.capacity, now: now) {
                    Text(verbatim: note).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
        }
    }

    /// Loads the card, then its live count again every minute while it is on screen. The history is read once per run.
    private func run() async {
        load = .loading
        var history: DockHistoryWire?
        while !Task.isCancelled {
            now = Date()
            do {
                let answers = try await TransitousClient.shared.dockLive(keys: [dock.key])
                guard let live = DockCards.live(answers, for: dock.key), !DockCards.isGone(live), let id = live.id else {
                    load = .gone
                    return
                }
                if history == nil {
                    guard let read = try await TransitousClient.shared.dockHistory(id: id) else {
                        load = .gone
                        return
                    }
                    history = read
                }
                if let history { load = .loaded(live, history) }
            } catch is CancellationError {
                return
            } catch {
                // Said on the card with Try again; the earlier count is not kept in its place.
                HangLog.shared.error("saved dock", error)
                load = .failed((error as? APIError)?.message ?? L10n.t("Couldn't load this dock."))
                return
            }
            try? await Task.sleep(for: .seconds(60))
        }
    }
}

/// The star on the station map's dock sheet (10.12.2026): saves the dock on this phone for its card on Nearby, or takes it off.
/// The map's box list does not carry the dock's durable key, so it is looked up when saving; a failed lookup saves nothing and
/// says so.
struct DockStarButton: View {
    let station: RentalsResponse.Station
    @Environment(FavoritesStore.self) private var favorites
    @State private var busy = false
    @State private var failed = false
    @State private var full = false

    private var saved: SavedDock? { DockKeys.saved(favorites.docks, stationId: station.id, at: station.coordinate) }

    var body: some View {
        Button {
            if let saved { favorites.removeDock(saved.key); return }
            // Owner, 2026-12-10: at most 10 saved stops, docks included; the 11th says so and is not added.
            if favorites.savedStopsFull { full = true; return }
            Task { await save() }
        } label: {
            Image(systemName: saved != nil ? "star.fill" : "star")
        }
        .disabled(busy)
        .accessibilityLabel(Text(verbatim: L10n.t(saved != nil ? "Remove saved dock" : "Save dock")))
        .alert(L10n.t("Couldn't save this dock. Try again."), isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
        .savedStopLimitAlert(isPresented: $full)
    }

    private func save() async {
        busy = true
        defer { busy = false }
        do {
            guard let key = try await TransitousClient.shared.dockKey(stationId: station.id, name: station.name, at: station.coordinate) else {
                failed = true
                return
            }
            if !favorites.containsDock(key) {
                // A stop saved elsewhere while the key was looked up can fill the last place: said, not dropped.
                full = !favorites.toggle(SavedDock(key: key, name: station.name, lat: station.lat, lon: station.lon,
                                                   formFactor: station.formFactors?.first))
            }
        } catch {
            HangLog.shared.error("save dock", error)
            failed = true
        }
    }
}

extension View {
    /// The one "limit reached" alert of every star that saves a stop or a bike or scooter dock (owner, 2026-12-10, as on
    /// Android): at most `FavoritesStore.savedStopLimit` together; the 11th is refused, never replacing one.
    func savedStopLimitAlert(isPresented: Binding<Bool>) -> some View {
        alert(L10n.f("You can save up to %lld stops. Remove one first.", FavoritesStore.savedStopLimit), isPresented: isPresented) {
            Button("OK", role: .cancel) {}
        }
    }
}

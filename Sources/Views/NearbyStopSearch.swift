// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Departures of any stop, searched right on Nearby (wish #52, #337): a field in the board, the hits
/// right under it, a tap opens that stop's departures. With location off it is the way to a board at all,
/// so it sits under "Location is off"; with location on it closes the board ("another stop").
/// A place that is not a stop opens the departures of the stop closest to it.
struct NearbyStopSearch: View {
    /// Lines around you (from the Nearby board): a typed line name lists them first (#428).
    var lines: [LineRef] = []
    var onOpenLine: ((LineRef) -> Void)? = nil
    let onOpen: (StopTarget) -> Void
    @Environment(LocationManager.self) private var location
    @Environment(FavoritesStore.self) private var favorites
    @State private var query = ""
    @State private var search = PlaceSearchModel()
    /// The hit being turned into a stop (a suggestion is looked up, a place needs its nearest stop).
    @State private var opening: String?
    @State private var note: String?
    @FocusState private var focused: Bool

    private var hits: [PlaceHit] { StopSearchHits.shown(search.hits) }
    private var typed: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        Section {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(onOpenLine == nil ? "Search stop or place" : "Search stop, place or line", text: $query)
                    .focused($focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit { if let first = hits.first { open(first) } }
                    .accessibilityIdentifier("nearbyStopSearch")
                if typed {
                    Button {
                        query = ""
                        note = nil
                        search.clear()
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text("Remove"))
                }
            }
            .padding(.leading, 12)
            .frame(minHeight: 44)
            .background(Color.inkFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .listRowSeparator(.hidden)
            let lineHits = typed && onOpenLine != nil ? LineCatalog.byName(query, in: lines) : []
            // #428: a line near you by its name, with its route and stops on the map (the line page).
            ForEach(lineHits) { line in
                Button { onOpenLine?(line) } label: {
                    LineRefRow(line: line, subtitle: L10n.f("At %@", line.stopName))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressableRow)
                .accessibilityIdentifier("nearbyLineHit")
            }
            if typed {
                if let message = search.errorMessage {
                    Text(verbatim: message).font(.footnote).foregroundStyle(.secondary)
                } else if hits.isEmpty && lineHits.isEmpty && !search.isSearching && search.searched == PlaceSearchModel.key(query, .all) {
                    Text("No matches.").font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(hits) { hit in
                    PlaceHitRow(hit: hit, resolving: opening ?? search.resolving) { save in
                        if save { saveHit(hit) } else { open(hit) }
                    }
                }
            }
            if let note {
                Text(verbatim: note).font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("nearbyStopSearchNote")
            }
        } header: {
            Text("Departures at a stop")
        }
        .inkCard()
        .task(id: query) {
            let saved = PlaceRole.allCases.compactMap { favorites.place(for: $0)?.coordinate } + favorites.places.map(\.coordinate)
            await search.search(query, scope: .all, near: SearchBias.anchor(location: location.coordinate, saved: saved))
        }
    }

    private func saveHit(_ hit: PlaceHit) {
        guard let m = hit.match else { return }
        favorites.toggle(SavedPlace(match: m))
    }

    /// A stop opens as it is; a place opens the stop closest to it; a suggestion is looked up first.
    private func open(_ hit: PlaceHit) {
        guard opening == nil else { return }
        opening = hit.id
        note = nil
        Task {
            defer { opening = nil }
            let match: GeocodeMatch?
            switch hit {
            case .match(let m): match = m
            case .suggestion(let s): match = await search.resolve(s)
            }
            guard let m = match else { return }
            if m.isStop {
                finish(StopTarget(id: m.id, name: m.name, coordinate: LatLon(lat: m.lat, lon: m.lon), exact: false))
                return
            }
            let here = LatLon(lat: m.lat, lon: m.lon)
            if let stop = try? await NearbyStops.load(at: here, radius: StopSearchHits.placeRadius, limit: 1).first {
                finish(StopTarget(id: stop.stopId, name: stop.name, coordinate: stop.coordinate, exact: false))
            } else {
                note = L10n.f("No station found near “%@”.", m.name)
                if let note { AccessibilityNotification.Announcement(note).post() }
            }
        }
    }

    private func finish(_ target: StopTarget) {
        focused = false
        onOpen(target)
    }
}

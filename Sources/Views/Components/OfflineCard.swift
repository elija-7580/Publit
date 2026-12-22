// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// On Plan, before a search: the timetable of the country you are in, one tap from being on the phone. A card like
/// `PublitNoticeCard` (symbol plate, title, text, close key). Closed once, it does not come back for that country.
struct OfflineCardSection: View {
    let showAll: () -> Void
    @State private var store = OfflineAreaStore.shared
    @Environment(LocationManager.self) private var location
    @AppStorage("offlineCardClosed") private var closed = ""
    /// The country whose download was started here: the card stays to show how it goes and that it is done.
    @State private var started: OfflineSuggestion?

    private var suggestion: OfflineSuggestion? {
        if let started { return started }
        // The first fix comes within seconds; the phone's region may be another country than the one you are in.
        guard location.hasFix || location.isDenied || location.status == .notDetermined else { return nil }
        return OfflineSuggestion.pick(at: location.firstCoordinate, region: Locale.current.region?.identifier,
                                      installed: Set(store.installed.map(\.id)), closed: Set(closed.split(separator: ",").map(String.init)))
    }

    var body: some View {
        if let suggestion {
            OfflineCard(suggestion: suggestion, store: store,
                        download: { started = suggestion; Task { await store.download(suggested: suggestion.id) } },
                        showAll: showAll,
                        dismiss: {
                            started = nil
                            closed = (closed.split(separator: ",").map(String.init) + [suggestion.id]).joined(separator: ",")
                        })
                .coverageRow()
        }
    }
}

struct OfflineCard: View {
    let suggestion: OfflineSuggestion
    let store: OfflineAreaStore
    let download: () -> Void
    let showAll: () -> Void
    let dismiss: () -> Void

    private var installed: OfflineArea? { store.installed.first { $0.id == suggestion.id } }

    var body: some View {
        let name = suggestion.title()
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: installed == nil ? "arrow.down.circle" : "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.ink)
                    .frame(width: 34, height: 34)
                    .background(Color.inkFill, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Plan routes without a network")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
                    Text(verbatim: installed == nil
                         ? L10n.f("Download %@ once (%@). Routes, departures and stop search then work there offline.", name, size)
                         : L10n.f("%@ is downloaded. Publit now plans routes there without a network, too.", name))
                        .font(.footnote).foregroundStyle(.secondary)
                    if let message = store.failures[suggestion.id] {
                        Text(verbatim: message).font(.footnote).foregroundStyle(Color.danger)
                    }
                }
                .accessibilityElement(children: .combine)
                // Room for the close key in the corner.
                Spacer(minLength: 28)
            }
            HStack(spacing: 8) {
                if let share = store.progress[suggestion.id] {
                    ProgressView(value: share).tint(Color.ink).accessibilityLabel(Text(verbatim: name))
                } else {
                    if installed == nil {
                        Button("Download", action: download).buttonStyle(.ink).fixedSize()
                            .accessibilityIdentifier("offlineCardDownload")
                    }
                    // Not a link: in a list row a link would take the whole card.
                    Button("All countries", action: showAll).buttonStyle(.soft).fixedSize()
                        .accessibilityIdentifier("offlineCardAll")
                }
            }
            .padding(.leading, 46)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(alignment: .topTrailing) {
            CloseKey(label: L10n.t("Dismiss"), look: .bare, action: dismiss)
                .padding(8)
                .accessibilityIdentifier("offlineCardDismiss")
        }
        .accessibilityIdentifier("offlineCard")
    }

    private var size: String { ByteCountFormatter.string(fromByteCount: Int64(suggestion.bytes), countStyle: .file) }
}

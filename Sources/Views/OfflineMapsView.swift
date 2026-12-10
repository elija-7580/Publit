// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Settings → Data → Offline maps: the countries of the map's catalogue with their size and build date; per country
/// Download, Update (when the catalogue's is newer) and Delete; the progress of a download with Cancel; the space used. On
/// iPhone a country brings its timetable (the maps are Apple's, `MapPacks.downloadsMap`). A catalogue that cannot be loaded
/// is said, with Try again; the timetables on the phone stay listed.
struct OfflineMapsView: View {
    @State private var store = OfflineMapStore.shared
    @State private var catalogue: [MapPackEntry]?
    @State private var loadError: String?
    @State private var attempt = 0
    @State private var deleting: InstalledPack?

    var body: some View {
        List {
            Section {
                Text(L10n.f("Space used: %@", OfflinePackText.size(store.spaceUsed())))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("offlineMapsSpace")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Offline maps are used only when your phone has no connection. They show the map and the timetable, never live times.")
                    Text("On iPhone, an offline map brings the country's timetable; the map itself needs a connection.")
                }
            }
            if let loadError {
                Section {
                    EmptyState(title: L10n.t("Couldn't load the offline maps"), systemImage: "exclamationmark.triangle", message: loadError) {
                        Button("Try again") { attempt += 1 }.buttonStyle(.soft)
                    }
                    .accessibilityIdentifier("offlineMapsError")
                }
            } else if catalogue == nil {
                Section { LogoLoader() }
            } else if catalogue?.isEmpty == true, store.installed.isEmpty {
                Section {
                    EmptyState(title: L10n.t("No offline maps yet"), systemImage: "map", message: L10n.t("Offline maps are not available yet."))
                }
            }
            Section {
                ForEach(rows, id: \.id) { row in
                    OfflinePackRow(entry: row.entry, installed: store.installed.first { $0.id == row.id },
                                   download: store.downloads[row.id], store: store) { deleting = $0 }
                }
            }
        }
        .readableWidth()
        .inkList()
        .navigationTitle("Offline maps")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: attempt) { await load() }
        .confirmationDialog(deleting.map { L10n.f("Delete the offline map of %@?", $0.displayName) } ?? "",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let pack = deleting { store.delete(pack.id) }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        }
    }

    /// Every country of the catalogue, and every pack on the phone the catalogue no longer lists (it can still go).
    private var rows: [(id: String, entry: MapPackEntry?)] {
        let listed = (catalogue ?? []).map { (id: $0.id, entry: Optional($0)) }
        let extra = store.installed.filter { pack in !(catalogue ?? []).contains { $0.id == pack.id } }.map { (id: $0.id, entry: MapPackEntry?.none) }
        return listed + extra
    }

    private func load() async {
        loadError = nil
        do {
            let data = try await TransitGraphClient.shared.getData("map/packs")
            catalogue = try MapPacks.parseCatalogue(data)
        } catch is CancellationError {
        } catch {
            loadError = ApiMessages.textOr(for: error, screenGeneric: L10n.t("The list of offline maps could not be loaded."))
        }
    }
}

/// One country: its sizes and build date, and Download, Update, Delete or the progress of its download.
struct OfflinePackRow: View {
    let entry: MapPackEntry?
    let installed: InstalledPack?
    let download: PackDownloadState?
    let store: OfflineMapStore
    let onDelete: (InstalledPack) -> Void

    var body: some View {
        let status = MapPacks.status(entry, installed: installed)
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: name).font(.subheadline.weight(.semibold))
            if let bytes = (entry?.scheduleDownloadable == true ? entry?.scheduleSizeBytes : nil) ?? installed?.scheduleSizeBytes {
                Text(L10n.f("Timetable %@", OfflinePackText.size(bytes))).font(.footnote).foregroundStyle(.secondary)
            }
            if let built = entry?.scheduleBuilt ?? installed?.scheduleBuilt {
                Text(L10n.f("Built %@", OfflinePackText.date(built))).font(.footnote).foregroundStyle(.secondary)
            }
            if let download, download.running, let id = entry?.id ?? installed?.id {
                DownloadProgress(done: download.done, total: download.total) { store.cancel(id) }
            } else {
                if let error = download?.error {
                    Text(verbatim: error).font(.footnote).foregroundStyle(Color.danger)
                }
                HStack(spacing: 12) {
                    switch status {
                    case .available:
                        Button("Download") { if let entry { store.download(entry) } }.buttonStyle(.soft)
                    case .updateAvailable:
                        Button("Update") { if let entry { store.download(entry) } }.buttonStyle(.ink)
                    case .installed:
                        Label("Downloaded", systemImage: "checkmark.circle.fill").font(.footnote.weight(.semibold)).foregroundStyle(Color.live)
                    case .notAvailable:
                        Text("Not available yet").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let installed {
                        Button("Delete", role: .destructive) { onDelete(installed) }.buttonStyle(.borderless)
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private var name: String {
        if let n = entry?.displayName, !n.isEmpty { return n }
        return installed?.displayName ?? entry?.id ?? ""
    }
}

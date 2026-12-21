// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Settings → Data → Offline timetables: download a country, and routes, departures and stops work there without
/// a network (docs/offline-timetables.md).
struct OfflineTimetablesView: View {
    @State private var store = OfflineAreaStore.shared
    @Environment(LocationManager.self) private var location

    var body: some View {
        List {
            if !store.installed.isEmpty {
                Section {
                    ForEach(store.installed) { area in
                        OfflineAreaRow(area: area, store: store, isInstalled: true)
                            .swipeActions { deleteButton(area) }
                            .contextMenu { deleteButton(area) }
                    }
                } header: {
                    Text("Downloaded")
                } footer: {
                    Text("There are new timetables every week. Publit updates downloaded countries by itself on Wi-Fi.")
                }
            }
            Section {
                let more = store.available(near: location.coordinate)
                if more.isEmpty, store.areas.isEmpty {
                    if store.isLoadingList {
                        LogoLoader()
                    } else if let message = store.failures[""] {
                        EmptyState(title: message, systemImage: "wifi.slash") {
                            Button("Try again") { Task { await store.loadList() } }.buttonStyle(.soft)
                        }
                    }
                }
                ForEach(more) { OfflineAreaRow(area: $0, store: store, isInstalled: false) }
            } header: {
                Text("Countries")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Download a country and Publit plans routes there without a network, with departures and stop search. These are timetable times, without delays and disruptions.")
                    Text("The files come from GitHub, which sees the download but not your searches: those stay on your device.")
                }
            }
        }
        .readableWidth()
        .inkList()
        .navigationTitle("Offline timetables")
        .navigationBarTitleDisplayMode(.inline)
        .screenTrail("Offline timetables")
        .task { await store.loadList() }
    }

    private func deleteButton(_ area: OfflineArea) -> some View {
        Button(role: .destructive) { store.remove(area) } label: { Label("Delete", systemImage: "trash") }
    }
}

/// One country: size, how long it is valid, what is missing, and one key for what can be done with it.
private struct OfflineAreaRow: View {
    let area: OfflineArea
    let store: OfflineAreaStore
    let isInstalled: Bool

    private var newer: OfflineArea? { isInstalled ? store.update(for: area) : nil }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: area.name()).font(.body.weight(.semibold))
                Text(verbatim: detail).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                if isInstalled, area.hasExpired() {
                    Text("This timetable has run out.").font(.footnote.weight(.semibold)).foregroundStyle(Color.danger)
                }
                if area.info.partial == true {
                    Text("Some operators are missing: their timetables may not be passed on.").font(.footnote).foregroundStyle(.secondary)
                }
                if isInstalled {
                    Text(L10n.f("Timetable data: %@", area.info.sources.joined(separator: "; ")))
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(6)
                }
                if let share = store.progress[area.id] {
                    ProgressView(value: share).accessibilityLabel(Text(verbatim: area.name()))
                }
                if let message = store.failures[area.id] {
                    Text(verbatim: message).font(.footnote).foregroundStyle(Color.danger)
                }
            }
            Spacer(minLength: 0)
            action
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("offlineArea-\(area.id)")
    }

    private var detail: String {
        let size = ByteCountFormatter.string(fromByteCount: Int64(isInstalled ? area.unpacked : area.bytes), countStyle: .file)
        guard isInstalled, let until = area.lastDay else { return size }
        return [L10n.f("Valid until %@", until), size].joined(separator: " · ")
    }

    @ViewBuilder
    private var action: some View {
        if store.isLoading(area) {
            CloseKey(label: L10n.t("Cancel")) { store.cancel(area) }
        } else if isInstalled {
            if let newer {
                Button("Update") { store.download(newer) }.buttonStyle(.soft)
            }
        } else {
            Button("Download") { store.download(area) }.buttonStyle(.soft)
                .accessibilityIdentifier("offlineDownload-\(area.id)")
        }
    }
}

private extension OfflineArea {
    /// "21 Mar 2027", the last day anything runs.
    var lastDay: String? { lastDate?.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: TimeZone(identifier: info.timezone) ?? .current)) }

    private var lastDate: Date? {
        let p = info.validUntil.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: info.timezone) ?? .current
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 23, minute: 59))
    }

    func hasExpired(now: Date = Date()) -> Bool { lastDate.map { $0 < now } ?? false }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// A board read from a downloaded offline timetable: "Offline timetable from <date>, no live data." with Try again, which asks
/// the map again. Its times are timetable times, never live. The build day is an event time, shown in the viewer's zone.
struct OfflinePackNote: View {
    let source: OfflinePackSource
    let retry: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Label {
                Text(L10n.f("Offline timetable from %@, no live data.", source.built.map(OfflinePackText.date) ?? source.packName))
            } icon: {
                Image(systemName: "wifi.slash")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Button("Try again", action: retry)
                .font(.footnote.weight(.semibold))
                .buttonStyle(.borderless)
        }
        .accessibilityIdentifier("offlinePackNote")
    }
}

/// A download under way: a bar, "12 MB of 80 MB" and Cancel.
struct DownloadProgress: View {
    let done: Int64
    let total: Int64
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if total > 0 {
                ProgressView(value: Double(min(done, total)), total: Double(total)).tint(Color.ink)
            } else {
                ProgressView().progressViewStyle(.linear).tint(Color.ink)
            }
            HStack {
                Text(total > 0 ? L10n.f("%@ of %@", OfflinePackText.size(done), OfflinePackText.size(total)) : OfflinePackText.size(done))
                    .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button("Cancel", action: cancel).font(.footnote).buttonStyle(.borderless)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("downloadProgress")
    }
}

extension StopTime {
    /// A row read from a downloaded offline timetable (`OfflineTimetable`): no trip or line page, the map is out of reach.
    var isOfflineTimetable: Bool { tripId.hasPrefix("offline:") }
}

/// Texts of the offline packs shared by their screens.
enum OfflinePackText {
    /// A pack's build day: an event time, in the viewer's zone.
    static func date(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }

    static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}

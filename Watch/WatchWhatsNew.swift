// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// "What's new" on the watch (#139): after an update a row at the end of the first screen opens a
/// short list (symbol, title, one sentence) from the same `ReleaseNotes.json` as the iPhone, without
/// the iPhone's demos. Opening it marks the build as seen; a fresh install shows nothing.
enum WatchWhatsNew {
    static let seenKey = "watchWhatsNewBuild"

    /// The items to show now, or none when the build was seen (or this is the first start).
    static func pending(defaults: UserDefaults = .standard, current: Int = Int(AppInfo.build) ?? 0) -> [WhatsNewItem] {
        guard defaults.object(forKey: seenKey) != nil else {
            defaults.set(current, forKey: seenKey)
            return []
        }
        return WhatsNew.items(seen: defaults.integer(forKey: seenKey), current: current)
    }

    static func markSeen(defaults: UserDefaults = .standard, current: Int = Int(AppInfo.build) ?? 0) {
        defaults.set(current, forKey: seenKey)
    }
}

struct WatchWhatsNewRow: View {
    @State private var items: [WhatsNewItem] = []

    var body: some View {
        Group {
            if !items.isEmpty {
                NavigationLink {
                    WatchWhatsNewList(items: items)
                        .onAppear { WatchWhatsNew.markSeen() }
                } label: {
                    Label("What's new in Publit", systemImage: "sparkles")
                }
            }
        }
        .onAppear { if items.isEmpty { items = WatchWhatsNew.pending() } }
    }
}

struct WatchWhatsNewList: View {
    let items: [WhatsNewItem]

    var body: some View {
        List(items, id: \.self) { item in
            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text(verbatim: item.title).font(.headline)
                } icon: {
                    Image(systemName: item.symbol).foregroundStyle(Color.appAccent)
                }
                Text(verbatim: item.text).font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
        }
        .navigationTitle("What's new in Publit")
    }
}

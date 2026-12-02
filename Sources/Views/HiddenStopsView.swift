// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Settings → Stations → "Hidden stops" (#287): the stops taken off the Nearby board, each with
/// "Show again". Also opens from the note under the board.
struct HiddenStopsView: View {
    @AppStorage(HiddenStops.defaultsKey) private var hiddenData = Data()
    @Environment(\.dismiss) private var dismiss
    /// Opened from Nearby as a sheet: gets a "Done" key.
    var inSheet = false

    private var stops: [HiddenStop] { HiddenStops.decode(hiddenData) }

    var body: some View {
        List {
            if stops.isEmpty {
                ContentUnavailableView {
                    Label("No hidden stops", systemImage: "eye.slash")
                } description: {
                    Text("To hide a stop, touch and hold it in Nearby and choose “Hide this stop”.")
                }
                .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(stops) { stop in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: stop.name)
                                if !stop.directions.isEmpty {
                                    // A street stop: where it goes tells it from the one across the road.
                                    Text(verbatim: "→ " + stop.directions.joined(separator: ", "))
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 8)
                            Button("Show again") { show(stop) }
                                .buttonStyle(.borderless)
                                .accessibilityIdentifier("hiddenStopShow")
                        }
                    }
                } footer: {
                    Text("Hidden stops are left out of Nearby. Search, the map and routes still use them. The list stays on this device.")
                }
            }
        }
        .navigationTitle("Hidden stops")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if inSheet {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func show(_ stop: HiddenStop) {
        withAnimation { hiddenData = HiddenStops.encode(HiddenStops.removing(stop, from: stops)) }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// On the live trip: "On an earlier U1" after the trip followed the run you caught (`RunSwitchWatch`),
/// with the new times, "Undo" (back to the planned run) and "OK".
struct RunSwitchRow: View {
    let tripId: String
    let info: RunSwitchWatch.Switched
    @Environment(TripStore.self) private var trips
    @State private var undoing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.title)
                        .font(.headline)
                        .foregroundStyle(Color.ink)
                    Text(info.message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: info.kind == .earlier ? "hare.fill" : "clock.arrow.circlepath")
                    .foregroundStyle(Color.live)
            }
            HStack(spacing: 10) {
                Button {
                    undoing = true
                    Task {
                        await RunSwitchWatch.shared.undo(tripId, trips: trips)
                        undoing = false
                    }
                } label: {
                    Label("Back to the planned connection", systemImage: "arrow.uturn.backward")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(undoing)
                .accessibilityIdentifier("runSwitchUndo")
                Button("OK") { RunSwitchWatch.shared.dismiss(tripId) }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("runSwitchOK")
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("runSwitchNotice")
    }
}

import SwiftUI

/// Shown while a screen displays saved data, or times worked out from a downloaded timetable, because there is no connection.
struct OfflineNote: View {
    @State private var connectivity = Connectivity.shared

    var body: some View {
        if let area = connectivity.offlineArea {
            note(Text("Offline. Times from the downloaded timetable (\(area.name())), without delays."))
        } else if let from = connectivity.offlineDataFrom {
            note(Text("Offline. Showing data from \(Fmt.time(from))."))
        }
    }

    private func note(_ text: Text) -> some View {
        Label { text } icon: { Image(systemName: "wifi.slash") }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("offlineNote")
    }
}

/// Under a search that failed without a network: where to get the timetable for the next time.
struct OfflineTimetablesHint: View {
    var body: some View {
        NavigationLink { OfflineTimetablesView() } label: {
            Label("Download timetables for offline use", systemImage: "arrow.down.circle")
        }
        .accessibilityIdentifier("offlineTimetablesHint")
    }
}

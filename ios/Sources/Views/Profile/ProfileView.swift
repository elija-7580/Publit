import SwiftUI

/// The Profile tab: the account (sign in and out, delete), the usual routes, feedback, and Publit's settings
/// (general, travel, map, stations, tickets, notifications, data, diagnostics and about).
struct ProfileView: View {
    @State private var showingSettings = false
    @State private var showingFeedback = false

    var body: some View {
        List {
            Section {
                AccountSettingsRow()
                NavigationLink { SherlaneUsualRoutesView() } label: {
                    Label(L10n.t("Usual routes"), systemImage: "repeat")
                }
                .accessibilityIdentifier("profileUsualRoutes")
            } header: {
                Text("Account")
            }
            Section {
                Button { showingFeedback = true } label: {
                    Label(L10n.t("Send feedback"), systemImage: "bubble.left")
                }
                .accessibilityIdentifier("profileFeedback")
                Button { showingSettings = true } label: {
                    Label(L10n.t("Settings"), systemImage: "gearshape")
                }
                .accessibilityIdentifier("profileSettings")
                NavigationLink { AboutPublitView() } label: {
                    Label(L10n.t("About and data sources"), systemImage: "info.circle")
                }
                .accessibilityIdentifier("profileAbout")
            }
        }
        .readableWidth()
        .inkList()
        .navigationTitle("Profile")
        .screenTrail("Profile")
        .sheet(isPresented: $showingSettings) { SettingsView() }
        .sheet(isPresented: $showingFeedback) {
            NavigationStack { SherlaneFeedbackSheet(stationName: nil) }
        }
    }
}

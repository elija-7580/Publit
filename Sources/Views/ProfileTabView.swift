// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The Profile tab's root (owner, 2026-12-10). Everything works with or without an account, as the old MAUI app's guest
/// mode did: signed out this is a guest profile (what is saved on this iPhone, offline maps, Report a problem, About) with
/// one clear "Sign in or create an account" entry that says the account is optional. Signed in it adds the account side:
/// wallet and payments, sync status, personal information, sign-out and deletion. Settings stays the gear in the corner;
/// usual routes are managed there too (Settings → Usual routes).
struct ProfileTabView: View {
    @ObservedObject private var auth = SherlaneAuth.shared
    @Environment(FavoritesStore.self) private var favorites
    @Environment(TripStore.self) private var trips
    @Environment(PassStore.self) private var passes
    @State private var offlineMaps = OfflineMapStore.shared
    @State private var sync = SherlaneSync.shared
    @State private var signingOut = false
    @State private var showReport = false

    var body: some View {
        List {
            if auth.isSignedIn { accountHeader } else { signInEntry }
            onThisPhone
            if auth.isSignedIn { accountSections }
            helpSections
            if auth.isSignedIn { signOutSections }
        }
        .readableWidth()
        .inkList()
        .navigationTitle(L10n.t("Profile"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showReport) { ProblemReportView(issueURL: issueURL) }
        .task(id: auth.isSignedIn) {
            if auth.isSignedIn { try? await auth.refreshProfile() }
        }
        .withSettingsButton()
    }

    // MARK: Signed out

    private var signInEntry: some View {
        Section {
            NavigationLink { SherlaneAccountView() } label: {
                HStack(spacing: 12) {
                    Image(systemName: "person.crop.circle")
                        .font(.title2).foregroundStyle(Color.ink).frame(width: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sign in or create an account").foregroundStyle(Color.ink)
                        Text("Optional. Everything here works without an account.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityIdentifier("profileSignIn")
        } footer: {
            Text("An account adds a wallet and keeps your saved trips, stops, usual routes and tickets on every phone you sign in on.")
        }
        .inkCard()
    }

    // MARK: On this iPhone (guest and signed in)

    private var onThisPhone: some View {
        Section {
            LabeledContent(L10n.t("Saved stops"), value: "\(favorites.stops.count)")
            LabeledContent(L10n.t("Saved trips"), value: "\(trips.trips.count)")
            LabeledContent(L10n.t("Tickets"), value: "\(passes.passes.count)")
            NavigationLink { OfflineMapsView() } label: {
                LabeledContent(L10n.t("Offline maps"), value: "\(offlineMaps.installed.count)")
            }
            .accessibilityIdentifier("profileOfflineMaps")
        } header: {
            Text("On this iPhone")
        } footer: {
            Text("Saved on this iPhone only, unless you sign in.")
        }
        .inkCard()
    }

    // MARK: Signed in

    private var accountHeader: some View {
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: SherlaneAccountScreen.displayName(auth)).font(.headline).foregroundStyle(Color.ink)
                if let email = auth.email, !email.isEmpty, email != SherlaneAccountScreen.displayName(auth) {
                    Text(verbatim: email).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
        .inkCard()
    }

    @ViewBuilder
    private var accountSections: some View {
        Section {
            SherlaneSyncStatusRow(sync: sync)
        } header: {
            Text("Synced with your account")
        } footer: {
            Text("Saved trips, favourite stops, usual routes and tickets stay on this iPhone and are copied to your account. Signed out, they stay here.")
        }
        .inkCard()

        Section {
            NavigationLink { SherlaneWalletScreen() } label: {
                Label(L10n.t("Wallet"), systemImage: "wallet.pass")
            }
            .accessibilityIdentifier("profileWallet")
            NavigationLink { SherlanePersonalInfoView() } label: {
                Label("Personal information", systemImage: "person")
            }
            .accessibilityIdentifier("accountPersonalInfo")
        } header: {
            Text("Account")
        }
        .inkCard()
    }

    @ViewBuilder
    private var signOutSections: some View {
        Section {
            Button(role: .destructive) {
                signingOut = true
                Task {
                    await auth.logout()
                    signingOut = false
                }
            } label: {
                Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
            }
            .disabled(signingOut)
            .accessibilityIdentifier("accountSignOut")
            NavigationLink { SherlaneDeleteAccountView() } label: {
                Label("Delete account", systemImage: "trash").foregroundStyle(Color.danger)
            }
            .accessibilityIdentifier("accountDelete")
        }
        .inkCard()
    }

    // MARK: Report a problem and About (guest and signed in)

    @ViewBuilder
    private var helpSections: some View {
        Section {
            Button { showReport = true } label: {
                Label("Report a problem", systemImage: "exclamationmark.bubble")
            }
            .accessibilityIdentifier("profileReport")
        }
        .inkCard()
        Section {
            Link("Source code and feedback", destination: AppInfo.repositoryURL)
            Link("Privacy policy", destination: AppInfo.privacyURL)
            LabeledContent("Version", value: "\(AppInfo.version) (\(AppInfo.build))")
        } header: {
            Text("About")
        }
        .inkCard()
    }

    /// A new GitHub issue with the version and device filled in, for the other way in the report form.
    private var issueURL: URL {
        let body = """
        **What happened?**


        **What did you expect?**


        ---
        Publit \(AppInfo.version) (\(AppInfo.build)) · \(HangLog.device) · iOS \(UIDevice.current.systemVersion)
        """
        var c = URLComponents(url: AppInfo.repositoryURL.appendingPathComponent("issues/new"), resolvingAgainstBaseURL: false)
        c?.queryItems = [URLQueryItem(name: "body", value: body)]
        return c?.url ?? AppInfo.repositoryURL
    }
}

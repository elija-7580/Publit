// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

// MARK: - The row at the top of Settings

/// First row in Settings (owner, 2026-12-09): the Sherlane account. Signed out it opens the sign-in screen and says the
/// account is optional; signed in it shows the name or address and opens the account screen.
struct SherlaneAccountSettingsRow: View {
    @ObservedObject private var auth = SherlaneAuth.shared

    var body: some View {
        NavigationLink {
            if auth.isSignedIn { SherlaneAccountScreen() } else { SherlaneAccountView() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: auth.isSignedIn ? "person.crop.circle.fill" : "person.crop.circle")
                    .font(.title2)
                    .foregroundStyle(Color.ink)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: auth.isSignedIn ? SherlaneAccountScreen.displayName(auth) : L10n.t("Sherlane account"))
                        .foregroundStyle(Color.ink)
                    Text(auth.isSignedIn ? L10n.t("Signed in · trips, stops and tickets synced")
                                         : L10n.t("Sign in or create an account (optional)"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityIdentifier("settingsSherlaneAccount")
    }
}

// MARK: - The signed-in account

/// The signed-in Sherlane account: who it is, what syncs, the personal information, the sign-in methods, the password,
/// sign-out and deletion. Signing out keeps everything on this iPhone; only the link to the account goes.
struct SherlaneAccountScreen: View {
    @ObservedObject private var auth = SherlaneAuth.shared
    @Environment(\.dismiss) private var dismiss
    @State private var sync = SherlaneSync.shared
    @State private var signingOut = false

    static func displayName(_ auth: SherlaneAuth) -> String {
        let full = auth.profile?.fullName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return full.isEmpty ? (auth.email ?? L10n.t("Sherlane account")) : full
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: Self.displayName(auth)).font(.headline).foregroundStyle(Color.ink)
                    if let email = auth.email, !email.isEmpty, email != Self.displayName(auth) {
                        Text(verbatim: email).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            .inkCard()

            Section {
                SherlaneSyncStatusRow(sync: sync)
            } header: {
                Text("Synced with your account")
            } footer: {
                Text("Saved trips, favourite stops, usual routes and tickets stay on this iPhone and are copied to your account. Signed out, they stay here.")
            }
            .inkCard()

            SherlaneAiReadingSection()

            Section {
                NavigationLink { SherlanePersonalInfoView() } label: {
                    Label("Personal information", systemImage: "person")
                }
                .accessibilityIdentifier("accountPersonalInfo")
                NavigationLink { SherlaneSignInMethodsView() } label: {
                    LabeledContent {
                        Text(verbatim: linkedMethods).foregroundStyle(.secondary)
                    } label: {
                        Label("Google and Apple sign-in", systemImage: "key")
                    }
                }
                .accessibilityIdentifier("accountSignInMethods")
                if let profile = auth.profile {
                    NavigationLink { SherlaneChangePasswordView() } label: {
                        Label(profile.hasPassword ? L10n.t("Change password") : L10n.t("Set password"), systemImage: "lock")
                    }
                    .accessibilityIdentifier("accountPassword")
                }
            } header: {
                Text("Account")
            }
            .inkCard()

            Section {
                Button(role: .destructive) {
                    signingOut = true
                    Task {
                        await auth.logout()
                        signingOut = false
                        dismiss()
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
        .readableWidth()
        .inkList()
        .navigationTitle(L10n.t("Sherlane account"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: auth.isSignedIn) {
            if auth.isSignedIn { try? await auth.refreshProfile() } else { dismiss() }
        }
    }

    /// The sign-in methods linked to the account, by name ("Google, Apple"); empty when none is.
    private var linkedMethods: String {
        var names: [String] = []
        if auth.profile?.hasGoogle == true { names.append("Google") }
        if auth.profile?.hasApple == true { names.append("Apple") }
        return names.joined(separator: ", ")
    }
}

/// "Synced 14:02", "Syncing…" or what failed, with "Sync now". A failed sync says so and keeps everything on the iPhone.
struct SherlaneSyncStatusRow: View {
    let sync: SherlaneSync

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                if sync.isRunning {
                    Text("Syncing…").foregroundStyle(Color.ink)
                } else if let failure = sync.failure {
                    Text("Couldn't sync just now").foregroundStyle(Color.ink)
                    Text(verbatim: failure).font(.footnote).foregroundStyle(.secondary)
                } else if let at = sync.lastSynced {
                    Text(L10n.f("Synced %@", Fmt.time(at, tz: nil))).foregroundStyle(Color.ink)
                } else {
                    Text("Not synced yet").foregroundStyle(Color.ink)
                }
            }
            Spacer(minLength: 0)
            if sync.isRunning {
                ProgressView()
            } else {
                Button(sync.failure != nil ? L10n.t("Try again") : L10n.t("Sync now")) {
                    Task { await sync.run() }
                }
                .buttonStyle(.soft)
                .accessibilityIdentifier("accountSyncNow")
            }
        }
    }
}

// MARK: - Personal information

/// The full name and the email address (`GET profile`, saved with `PUT profile`).
struct SherlanePersonalInfoView: View {
    @ObservedObject private var auth = SherlaneAuth.shared
    @State private var fullName = ""
    @State private var email = ""
    @State private var saving = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                TextField("Full name", text: $fullName)
                    .textContentType(.name)
                TextField("Email", text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .inkCard()
            if let message {
                Section { Text(verbatim: message).foregroundStyle(Color.danger) }.inkCard()
            }
            Section {
                Button { save() } label: { Text("Save") }
                    .disabled(saving || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .inkCard()
        }
        .inkList()
        .disabled(saving)
        .navigationTitle("Personal information")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { fillFromProfile() }
        .task {
            do {
                try await auth.refreshProfile()
                fillFromProfile()
            } catch {
                if !ApiMessages.isCancellation(error) { message = ApiMessages.text(for: error) }
            }
        }
    }

    private func fillFromProfile() {
        fullName = auth.profile?.fullName ?? ""
        email = auth.profile?.email ?? auth.email ?? ""
    }

    private func save() {
        let name = fullName
        let address = email
        saving = true
        message = nil
        Task {
            do {
                try await auth.updateProfile(fullName: name, email: address)
                fillFromProfile()
            } catch {
                message = ApiMessages.text(for: error)
            }
            saving = false
        }
    }
}

// MARK: - Sign-in methods

/// The sign-in methods linked to the account, as the server reports them (`hasGoogle`, `hasApple`). Publit has no control to
/// link or unlink one yet, so this page only shows what is linked.
struct SherlaneSignInMethodsView: View {
    @ObservedObject private var auth = SherlaneAuth.shared

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Text(verbatim: status(auth.profile?.hasGoogle)).foregroundStyle(.secondary)
                } label: {
                    Text(verbatim: "Google")
                }
                LabeledContent {
                    Text(verbatim: status(auth.profile?.hasApple)).foregroundStyle(.secondary)
                } label: {
                    Text(verbatim: "Apple")
                }
            }
            .inkCard()
        }
        .inkList()
        .navigationTitle("Google and Apple sign-in")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func status(_ linked: Bool?) -> String {
        linked == true ? L10n.t("Linked") : L10n.t("Not linked")
    }
}

// MARK: - Password

/// Change password. An account with no password yet (it signed in with Google or Apple) sets one instead.
struct SherlaneChangePasswordView: View {
    @ObservedObject private var auth = SherlaneAuth.shared
    @Environment(\.dismiss) private var dismiss
    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var busy = false
    @State private var message: String?

    /// Unknown counts as having one, as the account screen always did.
    private var hasPassword: Bool { auth.profile?.hasPassword != false }

    var body: some View {
        Form {
            Section {
                if hasPassword {
                    SecureField("Current password", text: $currentPassword)
                        .textContentType(.password)
                }
                SecureField("New password", text: $newPassword)
                    .textContentType(.newPassword)
                Button { submit() } label: {
                    Text(hasPassword ? L10n.t("Change password") : L10n.t("Set password"))
                }
                .disabled(busy || (hasPassword && currentPassword.isEmpty) || !SherlaneRegisterRules.meetsPasswordRule(newPassword))
            } footer: {
                Text("At least 12 characters, with a capital letter, a digit and a symbol.")
            }
            .inkCard()
            if let message {
                Section { Text(verbatim: message).foregroundStyle(Color.danger) }.inkCard()
            }
        }
        .inkList()
        .disabled(busy)
        .navigationTitle(hasPassword ? L10n.t("Change password") : L10n.t("Set password"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func submit() {
        let current = currentPassword
        let secret = newPassword
        let changing = hasPassword
        busy = true
        message = nil
        Task {
            do {
                if changing {
                    try await auth.changePassword(current: current, new: secret)
                } else {
                    try await auth.setPassword(new: secret)
                    try? await auth.refreshProfile()
                }
                currentPassword = ""
                newPassword = ""
                dismiss()
            } catch {
                message = ApiMessages.text(for: error)
            }
            busy = false
        }
    }
}

// MARK: - Delete account

/// Delete account. A password account confirms with its password; an account with no password confirms with a fresh
/// Sign in with Apple, or with a fresh Google sign-in when Google is its only way in. The delete asks once more before it
/// goes. What is on this iPhone (saved trips, stops, usual routes) stays.
struct SherlaneDeleteAccountView: View {
    @ObservedObject private var auth = SherlaneAuth.shared
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirming = false
    @State private var busy = false
    @State private var message: String?

    /// Unknown counts as having one, as the account screen always did.
    private var hasPassword: Bool { auth.profile?.hasPassword != false }
    /// An account without a password that has Google and not Apple confirms with Google.
    private var confirmsWithGoogle: Bool { !hasPassword && auth.profile?.hasGoogle == true && auth.profile?.hasApple != true }

    var body: some View {
        Form {
            Section {
                if hasPassword {
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                }
                Button(role: .destructive) { confirming = true } label: { Text("Delete account") }
                    .disabled(busy || (hasPassword && password.isEmpty))
            } footer: {
                Text("Deleting the account removes it and what it holds on Sherlane. Confirm with your password, or, when the account has no password, by signing in again with Apple or Google. What is saved on this iPhone stays.")
            }
            .inkCard()
            if let message {
                Section { Text(verbatim: message).foregroundStyle(Color.danger) }.inkCard()
            }
        }
        .inkList()
        .disabled(busy)
        .navigationTitle("Delete account")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete the account and what it holds? This cannot be undone.",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button("Delete account", role: .destructive) { delete() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func delete() {
        let secret = password
        let withPassword = hasPassword
        let withGoogle = confirmsWithGoogle
        busy = true
        message = nil
        Task {
            do {
                if withPassword {
                    try await auth.deleteAccount(password: secret)
                } else if withGoogle {
                    let idToken = try await GoogleSignInFlow.shared.signIn()
                    try await auth.deleteAccount(password: nil, googleIdToken: idToken)
                } else {
                    let credential = try await AppleSignInFlow.shared.signIn()
                    try await auth.deleteAccount(password: nil, appleIdToken: credential.identityToken,
                                                 appleRawNonce: credential.rawNonce)
                }
                password = ""
                dismiss()
            } catch AppleSignInFlow.Failure.cancelled {
                // The rider closed the Apple sheet: nothing to report.
            } catch GoogleSignInFlow.Failure.cancelled {
                // The rider closed Google's sheet: nothing to report.
            } catch {
                message = ApiMessages.text(for: error)
            }
            busy = false
        }
    }
}

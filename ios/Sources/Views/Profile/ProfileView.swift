// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI
import UIKit

/// The Profile tab as one list (design, Dec 2026): the header card, the account (signed in), the settings and the support
/// rows, and at the end, signed in, Sign out and Delete account. No title on the screen; the bar is hidden.
struct ProfileView: View {
    @ObservedObject private var auth = SherlaneAuth.shared
    @Environment(\.openURL) private var openURL
    @Environment(\.requestReview) private var requestReview
    @AppStorage(AppearanceChoice.defaultsKey) private var appearance = AppearanceChoice.system.rawValue
    @State private var showingFeedback = false
    @State private var showingStory = false
    @State private var signingOut = false

    var body: some View {
        List {
            Section {
                header
            }
            if auth.isSignedIn {
                accountSection
            }
            settingsSection
            supportSection
            if auth.isSignedIn {
                signOutSection
            }
        }
        .readableWidth()
        .inkList()
        .toolbar(.hidden, for: .navigationBar)
        .navigationTitle("Profile")
        .screenTrail("Profile")
        .task(id: auth.isSignedIn) {
            if auth.isSignedIn { try? await auth.refreshProfile() }
        }
        .sheet(isPresented: $showingFeedback) {
            NavigationStack { SherlaneFeedbackSheet(stationName: nil) }
        }
        .sheet(isPresented: $showingStory) {
            NavigationStack {
                WhatsNewNote(items: WhatsNewNote.latest) { showingStory = false }
            }
            .presentationDetents([.medium, .large])
        }
    }

    // MARK: Header

    @ViewBuilder
    private var header: some View {
        if auth.isSignedIn {
            HStack(spacing: 14) {
                avatar(avatarLetter)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: displayName)
                        .font(.headline)
                        .foregroundStyle(Color.ink)
                    if let email = auth.email, !email.isEmpty {
                        Text(verbatim: email)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .inkCard()
        } else {
            NavigationLink {
                SherlaneAccountView()
            } label: {
                HStack(spacing: 14) {
                    avatar(nil)
                    Text("Sign in")
                        .font(.headline)
                        .foregroundStyle(Color.ink)
                }
            }
            .inkCard()
            .accessibilityIdentifier("profileSignIn")
        }
    }

    private func avatar(_ letter: String?) -> some View {
        ZStack {
            Circle().fill(Color.inkFill)
            if let letter {
                Text(verbatim: letter)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Color.ink)
            } else {
                Image(systemName: "person.crop.circle")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 52, height: 52)
        .accessibilityHidden(true)
    }

    /// The full name when the account has one, else the email.
    private var displayName: String {
        let full = auth.profile?.fullName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return full.isEmpty ? (auth.email ?? "") : full
    }

    private var avatarLetter: String {
        displayName.first.map { String($0).uppercased() } ?? "?"
    }

    // MARK: Account (signed in)

    private var accountSection: some View {
        Section {
            NavigationLink {
                PersonalInfoView()
            } label: {
                Label("Personal information", systemImage: "person")
            }
            .inkCard()
            .accessibilityIdentifier("profilePersonalInfo")

            NavigationLink {
                SignInMethodsView()
            } label: {
                LabeledContent {
                    Text(verbatim: linkedMethods)
                        .foregroundStyle(.secondary)
                } label: {
                    Label("Google and Apple sign-in", systemImage: "key")
                }
            }
            .inkCard()
            .accessibilityIdentifier("profileSignInMethods")

            if let profile = auth.profile {
                NavigationLink {
                    ChangePasswordView()
                } label: {
                    Label(profile.hasPassword ? L10n.t("Change password") : L10n.t("Set password"), systemImage: "lock")
                }
                .inkCard()
                .accessibilityIdentifier("profilePassword")
            }

            NavigationLink {
                SavedTravellersView()
            } label: {
                Label("Saved travellers", systemImage: "person.2")
            }
            .inkCard()
            .accessibilityIdentifier("profileTravellers")
        } header: {
            Text("Account")
        }
    }

    /// The sign-in methods linked to the account, by name ("Google, Apple"); empty when none is.
    private var linkedMethods: String {
        var names: [String] = []
        if auth.profile?.hasGoogle == true { names.append("Google") }
        if auth.profile?.hasApple == true { names.append("Apple") }
        return names.joined(separator: ", ")
    }

    // MARK: Settings

    private var settingsSection: some View {
        Section {
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            } label: {
                LabeledContent {
                    Text(verbatim: currentLanguage)
                        .foregroundStyle(.secondary)
                } label: {
                    Label("Language", systemImage: "globe")
                }
            }
            .inkCard()
            .accessibilityIdentifier("profileLanguage")

            Picker(selection: $appearance) {
                ForEach(AppearanceChoice.allCases) { choice in
                    Text(verbatim: choice.title).tag(choice.rawValue)
                }
            } label: {
                Label("Appearance", systemImage: "circle.lefthalf.filled")
            }
            .pickerStyle(.menu)
            .inkCard()
            .accessibilityIdentifier("profileAppearance")

            NavigationLink {
                SettingsView(category: .travel)
            } label: {
                Label("Travel settings", systemImage: SettingsCategory.travel.symbol)
            }
            .inkCard()
            .accessibilityIdentifier("profile-travel")

            NavigationLink {
                SettingsView(category: .notifications)
            } label: {
                Label("Notifications", systemImage: SettingsCategory.notifications.symbol)
            }
            .inkCard()
            .accessibilityIdentifier("profile-notifications")

            ForEach([SettingsCategory.map, .stations, .tickets, .data, .diagnostics].filter(\.isShown)) { category in
                NavigationLink {
                    SettingsView(category: category)
                } label: {
                    Label { Text(verbatim: category.title) } icon: { Image(systemName: category.symbol) }
                }
                .inkCard()
                .accessibilityIdentifier("profile-\(category.rawValue)")
            }

            if auth.isSignedIn {
                TicketReadingConsentRow()
                    .inkCard()
            }
        } header: {
            Text("Settings")
        }
    }

    /// The language Publit runs in now, in its own name. The language is set on iOS's page for Publit.
    private var currentLanguage: String {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        return Locale(identifier: code).localizedString(forIdentifier: code) ?? code
    }

    // MARK: Support and more

    private var supportSection: some View {
        Section {
            Button {
                showingFeedback = true
            } label: {
                Label("Send feedback", systemImage: "bubble.left")
            }
            .inkCard()
            .accessibilityIdentifier("profileFeedback")

            Button {
                requestReview()
            } label: {
                Label("Rate Publit", systemImage: "star")
            }
            .inkCard()
            .accessibilityIdentifier("profileRate")

            NavigationLink {
                AboutPublitView()
            } label: {
                Label("About and data sources", systemImage: "info.circle")
            }
            .inkCard()
            .accessibilityIdentifier("profileAbout")

            Button {
                openURL(AppInfo.privacyURL)
            } label: {
                Label("Privacy policy", systemImage: "hand.raised")
            }
            .inkCard()
            .accessibilityIdentifier("profilePrivacy")

            Button {
                openURL(AppInfo.termsURL)
            } label: {
                Label("Terms of use", systemImage: "doc.text")
            }
            .inkCard()
            .accessibilityIdentifier("profileTerms")

            if !WhatsNewNote.latest.isEmpty {
                Button {
                    showingStory = true
                } label: {
                    Label("What's new in Publit", systemImage: "sparkles")
                }
                .inkCard()
                .accessibilityIdentifier("profileWhatsNew")
            }

            Button {
                TourGuide.shared.start()
            } label: {
                Label("Take the tour", systemImage: "hand.tap")
            }
            .inkCard()
            .accessibilityIdentifier("profileTour")
        } header: {
            Text("Support and more")
        }
    }

    // MARK: Sign out and delete (signed in)

    private var signOutSection: some View {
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
            .inkCard()
            .accessibilityIdentifier("profileSignOut")

            NavigationLink {
                DeleteAccountView()
            } label: {
                Label("Delete account", systemImage: "trash")
                    .foregroundStyle(Color.danger)
            }
            .inkCard()
            .accessibilityIdentifier("profileDeleteAccount")
        }
    }
}

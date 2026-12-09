// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Delete account. A password account confirms with its password; an account with no password confirms with a fresh
/// Sign in with Apple, or with a fresh Google sign-in when Google is its only way in. The delete asks once more before it goes.
struct DeleteAccountView: View {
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
                        .inkCard()
                }
                Button(role: .destructive) {
                    confirming = true
                } label: {
                    Text("Delete account")
                }
                .disabled(busy || (hasPassword && password.isEmpty))
                .inkCard()
            } footer: {
                Text("Deleting the account removes it and what it holds on Sherlane. Confirm with your password, or, when the account has no password, by signing in again with Apple or Google.")
            }
            if let message {
                Section {
                    Text(verbatim: message)
                        .foregroundStyle(.red)
                        .inkCard()
                }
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
                message = AccountMessage.text(for: error)
            }
            busy = false
        }
    }
}

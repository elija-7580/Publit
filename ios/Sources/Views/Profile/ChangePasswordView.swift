// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Change password. An account with no password yet (it signed in with Google or Apple) sets one instead.
struct ChangePasswordView: View {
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
                        .inkCard()
                }
                SecureField("New password", text: $newPassword)
                    .textContentType(.newPassword)
                    .inkCard()
                Button {
                    submit()
                } label: {
                    Text(hasPassword ? L10n.t("Change password") : L10n.t("Set password"))
                }
                .disabled(busy || (hasPassword && currentPassword.isEmpty) || newPassword.count < 12)
                .inkCard()
            } footer: {
                Text("At least 12 characters.")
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
                message = AccountMessage.text(for: error)
            }
            busy = false
        }
    }
}

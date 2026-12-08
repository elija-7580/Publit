// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The sign-in methods linked to the account, as the server reports them (`hasGoogle`, `hasApple`). Publit has no control to
/// link or unlink one yet, so this page only shows what is linked.
struct SignInMethodsView: View {
    @ObservedObject private var auth = SherlaneAuth.shared

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Text(verbatim: status(auth.profile?.hasGoogle))
                        .foregroundStyle(.secondary)
                } label: {
                    Text(verbatim: "Google")
                }
                .inkCard()
                LabeledContent {
                    Text(verbatim: status(auth.profile?.hasApple))
                        .foregroundStyle(.secondary)
                } label: {
                    Text(verbatim: "Apple")
                }
                .inkCard()
            }
        }
        .inkList()
        .navigationTitle("Google and Apple sign-in")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func status(_ linked: Bool?) -> String {
        linked == true ? L10n.t("Linked") : L10n.t("Not linked")
    }
}

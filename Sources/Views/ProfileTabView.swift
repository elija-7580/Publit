// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The Profile tab's root: the Sherlane account screen when signed in, the sign-in screen otherwise (the account is
/// optional, the app works the same without it). The gear for Settings stays in the top corner.
struct ProfileTabView: View {
    @ObservedObject private var auth = SherlaneAuth.shared

    var body: some View {
        Group {
            if auth.isSignedIn { SherlaneAccountScreen() } else { SherlaneAccountView() }
        }
        .withSettingsButton()
    }
}

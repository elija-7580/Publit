// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// "Let AI read my tickets" in Settings: shown when signed in and the server says the reading is open to the account
/// (`importedtickets/ai-reading`, `available`). The switch shows the server's answer; a failed write puts it back and says why.
struct TicketReadingConsentRow: View {
    @ObservedObject private var auth = SherlaneAuth.shared
    @State private var available = false
    @State private var allowed = false
    @State private var message: String?

    var body: some View {
        Group {
            if auth.isSignedIn && available {
                Toggle(isOn: Binding(get: { allowed }, set: { change(to: $0) })) {
                    Label("Let AI read my tickets", systemImage: "sparkles")
                }
                .accessibilityIdentifier("profileAIReading")
                if let message {
                    Text(verbatim: message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
        .task(id: auth.isSignedIn) { await load() }
    }

    private func load() async {
        guard auth.isSignedIn else {
            available = false
            return
        }
        guard let consent = try? await SherlaneImport.consent() else {
            available = false
            return
        }
        available = consent.available
        allowed = consent.allowed ?? false
    }

    private func change(to on: Bool) {
        let previous = allowed
        allowed = on
        message = nil
        Task {
            do {
                try await SherlaneImport.setConsent(on)
            } catch {
                allowed = previous
                message = AccountMessage.text(for: error)
            }
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Personal information: the full name and the email address (`GET profile`, saved with `PUT profile`). A saved change
/// refreshes the header of the Profile tab.
struct PersonalInfoView: View {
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
                    .inkCard()
                TextField("Email", text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .inkCard()
            }
            if let message {
                Section {
                    Text(verbatim: message)
                        .foregroundStyle(.red)
                        .inkCard()
                }
            }
            Section {
                Button {
                    save()
                } label: {
                    Text("Save")
                }
                .disabled(saving || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .inkCard()
            }
        }
        .inkList()
        .disabled(saving)
        .navigationTitle("Personal information")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { fillFromProfile() }
        .task {
            do {
                try await auth.refreshProfile()
            } catch {
                message = AccountMessage.text(for: error)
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
                try await SherlaneProfile.update(fullName: name, email: address)
                try await auth.refreshProfile()
                fillFromProfile()
            } catch {
                message = AccountMessage.text(for: error)
            }
            saving = false
        }
    }
}

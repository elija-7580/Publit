// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Create a Sherlane account (owner, 2026-12-09): its own screen, pushed from "Create account" on the sign-in screen. The
/// fields are checked before anything is sent (`SherlaneRegisterRules`); the server's answer is shown as on sign-in. Once
/// the account is made it says "Account created / You can now log in." and goes back to the sign-in screen, as the MAUI app did.
struct SherlaneRegisterView: View {
    @ObservedObject private var auth = SherlaneAuth.shared
    @State private var firstName = ""
    @State private var lastName = ""
    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var busy = false
    @State private var message: String?
    @State private var created = false
    @Environment(\.dismiss) private var dismiss

    private var passwordsDiffer: Bool {
        !confirmPassword.isEmpty && password != confirmPassword
    }

    var body: some View {
        Form {
            Section {
                TextField(L10n.t("First name"), text: $firstName)
                    .textContentType(.givenName)
                TextField(L10n.t("Last name"), text: $lastName)
                    .textContentType(.familyName)
                TextField(L10n.t("Email"), text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Section {
                SecureField(L10n.t("Password"), text: $password)
                    .textContentType(.newPassword)
                // Sherlane's rule (its Identity options), ticked as it is met, as in the MAUI app.
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("Your password needs:"))
                    ForEach(SherlaneRegisterRules.checklist(password), id: \.rule) { item in
                        Label(L10n.t(item.rule), systemImage: item.met ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(item.met ? .green : .secondary)
                    }
                }
                .font(.footnote)
                SecureField(L10n.t("Confirm password"), text: $confirmPassword)
                    .textContentType(.newPassword)
                if passwordsDiffer {
                    Text(L10n.t("The passwords do not match."))
                        .font(.footnote).foregroundStyle(.red)
                }
            }
            Section {
                Button(L10n.t("Create account")) { submit() }
                    .disabled(SherlaneRegisterRules.anyEmpty(firstName, lastName, email, password, confirmPassword))
            }
            if let message {
                Section { Text(message).foregroundStyle(.red) }
            }
        }
        .navigationTitle(L10n.t("Create account"))
        .disabled(busy)
        .alert(L10n.t("Account created"), isPresented: $created) {
            Button(L10n.t("Continue")) { dismiss() }
        } message: {
            Text(L10n.t("You can now log in."))
        }
    }

    private func submit() {
        if let problem = SherlaneRegisterRules.problem(firstName: firstName, lastName: lastName, email: email,
                                                       password: password, confirmPassword: confirmPassword) {
            message = problem.text
            return
        }
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = password
        let name = SherlaneRegisterRules.fullName(firstName: firstName, lastName: lastName)
        busy = true
        message = nil
        Task {
            do {
                try await auth.register(email: address, password: secret, fullName: name)
                created = true
            } catch {
                message = AccountMessage.text(for: error)
            }
            busy = false
        }
    }
}

/// The checks the register screen makes before it sends anything. Sherlane's password rule is ASP.NET Identity's: at least
/// 12 characters, an ASCII capital letter, an ASCII digit and a character that is not an ASCII letter or digit.
enum SherlaneRegisterRules {
    enum Problem: Equatable {
        case missingField
        case invalidEmail
        case weakPassword
        case passwordsDiffer

        var text: String {
            switch self {
            case .missingField: return L10n.t("Fill in every field.")
            case .invalidEmail: return L10n.t("Enter a valid email address.")
            case .weakPassword: return L10n.t("At least 12 characters, with a capital letter, a digit and a symbol.")
            case .passwordsDiffer: return L10n.t("The passwords do not match.")
            }
        }
    }

    /// Each part of the rule and whether the password meets it, in the MAUI app's order.
    static func checklist(_ p: String) -> [(rule: String, met: Bool)] {
        let v = p.unicodeScalars.map(\.value)
        return [
            ("at least 12 characters", p.count >= 12),
            ("a number", v.contains { (48...57).contains($0) }),
            ("a capital letter", v.contains { (65...90).contains($0) }),
            ("a symbol", v.contains { !((65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0)) }),
        ]
    }

    static func anyEmpty(_ fields: String...) -> Bool {
        fields.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// The first thing wrong, in the order of the form, or nil when the form may be sent.
    static func problem(firstName: String, lastName: String, email: String, password: String, confirmPassword: String) -> Problem? {
        if anyEmpty(firstName, lastName, email, password, confirmPassword) { return .missingField }
        if !looksLikeEmail(email) { return .invalidEmail }
        if !meetsPasswordRule(password) { return .weakPassword }
        if password != confirmPassword { return .passwordsDiffer }
        return nil
    }

    /// "First Last", trimmed.
    static func fullName(firstName: String, lastName: String) -> String {
        [firstName, lastName]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// One "@", something before it, and a domain with a dot that neither starts nor ends it; no spaces. The server decides
    /// the rest.
    static func looksLikeEmail(_ raw: String) -> Bool {
        let address = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.contains(where: { $0.isWhitespace }) else { return false }
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty else { return false }
        let domain = parts[1]
        guard domain.contains("."), !domain.hasPrefix("."), !domain.hasSuffix("."), !domain.contains("..") else { return false }
        return true
    }

    static func meetsPasswordRule(_ password: String) -> Bool {
        guard password.count >= 12 else { return false }
        let values = password.unicodeScalars.map(\.value)
        let upper = values.contains { (65...90).contains($0) }      // A–Z
        let lower: (UInt32) -> Bool = { (97...122).contains($0) }   // a–z
        let digit: (UInt32) -> Bool = { (48...57).contains($0) }    // 0–9
        let hasDigit = values.contains(where: digit)
        let hasSymbol = values.contains { !((65...90).contains($0) || lower($0) || digit($0)) }
        return upper && hasDigit && hasSymbol
    }
}

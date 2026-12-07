// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import AuthenticationServices
import CryptoKit
import SwiftUI
import UIKit

// MARK: - Entry in Settings

/// The row in Settings that opens the Sherlane account.
struct AccountSettingsRow: View {
    @ObservedObject private var auth = SherlaneAuth.shared

    var body: some View {
        NavigationLink {
            SherlaneAccountView()
        } label: {
            Label(auth.isSignedIn ? (auth.email ?? L10n.t("Account")) : L10n.t("Sign in to Sherlane"),
                  systemImage: "person.crop.circle")
        }
    }
}

// MARK: - The account screen

/// Sign-in and register (email and password, Sign in with Apple), and, once signed in, the email, the password, sign-out
/// and account deletion. Google is a stub until the app decides on Google's SDK (see `googleButton`).
struct SherlaneAccountView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case signIn, register
        var id: String { rawValue }
    }

    @ObservedObject private var auth = SherlaneAuth.shared
    @State private var shopShown = false
    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var fullName = ""
    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var deletePassword = ""
    @State private var confirmDelete = false
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        Form {
            if auth.isSignedIn {
                signedInSections
            } else {
                signedOutSections
            }
            if let message {
                Section { Text(message).foregroundStyle(.red) }
            }
        }
        .navigationTitle(L10n.t("Sherlane account"))
        .disabled(busy)
        .task { if auth.isSignedIn { await loadProfile() } }
        .confirmationDialog(L10n.t("Delete the account and what it holds? This cannot be undone."),
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(L10n.t("Delete account"), role: .destructive) { deleteAccount() }
            Button(L10n.t("Cancel"), role: .cancel) {}
        }
    }

    // MARK: Signed out

    @ViewBuilder
    private var signedOutSections: some View {
        Section {
            Picker("", selection: $mode) {
                Text(L10n.t("Sign in")).tag(Mode.signIn)
                Text(L10n.t("Create account")).tag(Mode.register)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        Section {
            TextField(L10n.t("Email"), text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if mode == .register {
                TextField(L10n.t("Name"), text: $fullName)
                    .textContentType(.name)
            }
            SecureField(L10n.t("Password"), text: $password)
                .textContentType(mode == .register ? .newPassword : .password)
            Button(mode == .register ? L10n.t("Create account") : L10n.t("Sign in")) {
                let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
                let secret = password
                let name = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
                let registering = mode == .register
                run {
                    if registering {
                        try await auth.register(email: address, password: secret, fullName: name)
                    } else {
                        try await auth.login(email: address, password: secret)
                    }
                }
            }
            .disabled(email.isEmpty || password.isEmpty || (mode == .register && fullName.isEmpty))
        }
        Section {
            AppleSignInButton { signInWithApple() }
                .frame(height: 44)
                .listRowInsets(EdgeInsets())
            googleButton
        } footer: {
            Text(L10n.t("Your tickets and saved places stay with your account on every phone you sign in on."))
        }
    }

    /// Google sign-in is not built yet. The app needs a decision on Google's SDK first; when it lands, this button calls
    /// `SherlaneAuth.signInWithGoogle(idToken:)` with the ID token the SDK returns.
    // TODO: Google sign-in (SDK decision pending). Calls auth.signInWithGoogle(idToken:) once there is a token.
    private var googleButton: some View {
        Button(L10n.t("Continue with Google")) {}
            .disabled(true)
    }

    // MARK: Signed in

    @ViewBuilder
    private var signedInSections: some View {
        Section {
            NavigationLink {
                SherlaneUsualRoutesView()
            } label: {
                Text(L10n.t("Usual routes"))
            }
            NavigationLink {
                SherlaneImportView()
            } label: {
                Text(L10n.t("Import a ticket"))
            }
            // The Shop only while the server's switch is on (`shop/status`); any failure hides it.
            if shopShown {
                NavigationLink {
                    SherlaneShopView()
                } label: {
                    Text(L10n.t("Shop"))
                }
            }
        }
        .task { shopShown = await SherlaneShop.isShown() }
        Section {
            LabeledContent(L10n.t("Email"), value: auth.email ?? "")
        }
        Section {
            if auth.profile?.hasPassword == false {
                SecureField(L10n.t("New password"), text: $newPassword)
                    .textContentType(.newPassword)
                Button(L10n.t("Set password")) {
                    let secret = newPassword
                    run {
                        try await auth.setPassword(new: secret)
                        await loadProfileQuietly()
                        newPassword = ""
                    }
                }
                .disabled(newPassword.count < 12)
            } else {
                SecureField(L10n.t("Current password"), text: $currentPassword)
                    .textContentType(.password)
                SecureField(L10n.t("New password"), text: $newPassword)
                    .textContentType(.newPassword)
                Button(L10n.t("Change password")) {
                    let current = currentPassword
                    let secret = newPassword
                    run {
                        try await auth.changePassword(current: current, new: secret)
                        currentPassword = ""
                        newPassword = ""
                    }
                }
                .disabled(currentPassword.isEmpty || newPassword.count < 12)
            }
        } header: {
            Text(L10n.t("Password"))
        } footer: {
            Text(L10n.t("At least 12 characters."))
        }
        Section {
            Button(L10n.t("Sign out"), role: .destructive) {
                busy = true
                Task {
                    await auth.logout()
                    busy = false
                }
            }
        }
        Section {
            if auth.profile?.hasPassword != false {
                SecureField(L10n.t("Password"), text: $deletePassword)
                    .textContentType(.password)
            }
            Button(L10n.t("Delete account"), role: .destructive) {
                confirmDelete = true
            }
            .disabled(auth.profile?.hasPassword != false && deletePassword.isEmpty)
        } header: {
            Text(L10n.t("Delete account"))
        } footer: {
            Text(L10n.t("Deleting the account removes it and what it holds on Sherlane. Confirm with your password, or with Sign in with Apple when the account has no password."))
        }
    }

    // MARK: Actions

    private func run(_ work: @escaping () async throws -> Void) {
        busy = true
        message = nil
        Task {
            do {
                try await work()
            } catch AppleSignInFlow.Failure.cancelled {
                // The rider closed the Apple sheet: nothing to report.
            } catch {
                message = AccountMessage.text(for: error)
            }
            busy = false
        }
    }

    private func loadProfile() async {
        do {
            try await auth.refreshProfile()
        } catch {
            message = AccountMessage.text(for: error)
        }
    }

    private func loadProfileQuietly() async {
        try? await auth.refreshProfile()
    }

    private func signInWithApple() {
        run {
            let credential = try await AppleSignInFlow.shared.signIn()
            try await auth.signInWithApple(identityToken: credential.identityToken,
                                           authorizationCode: credential.authorizationCode,
                                           rawNonce: credential.rawNonce,
                                           fullName: credential.fullName)
        }
    }

    private func deleteAccount() {
        let hasPassword = auth.profile?.hasPassword != false
        let secret = deletePassword
        run {
            if hasPassword {
                try await auth.deleteAccount(password: secret)
            } else {
                let credential = try await AppleSignInFlow.shared.signIn()
                try await auth.deleteAccount(password: nil, appleIdToken: credential.identityToken, appleRawNonce: credential.rawNonce)
            }
            deletePassword = ""
        }
    }
}

/// What to say when a call fails. Known codes get a sentence; anything else shows the server's title.
enum AccountMessage {
    static func text(for error: Error) -> String {
        guard let problem = error as? ApiProblem else { return L10n.t("Something went wrong. Please try again.") }
        switch problem.code {
        case ApiProblem.networkCode: return L10n.t("Could not reach the server.")
        case "ACCOUNT_EXISTS_USE_OTHER_SIGNIN": return L10n.t("An account with this address already exists. Sign in another way.")
        case "APPLE_EMAIL_UNVERIFIED", "GOOGLE_EMAIL_UNVERIFIED": return L10n.t("That address is not verified with the sign-in provider.")
        default: return problem.title ?? L10n.t("Something went wrong. Please try again.")
        }
    }
}

// MARK: - Sign in with Apple

/// One Sign in with Apple at a time. The request carries the SHA-256 of a random raw nonce; the raw nonce goes to the server,
/// which checks the pair against the Apple token.
@MainActor
final class AppleSignInFlow: NSObject, @preconcurrency ASAuthorizationControllerDelegate, @preconcurrency ASAuthorizationControllerPresentationContextProviding {
    static let shared = AppleSignInFlow()

    struct Credential {
        let identityToken: String
        let authorizationCode: String
        let rawNonce: String
        let fullName: PersonNameComponents?
    }

    enum Failure: Error {
        case cancelled
        case incomplete
    }

    private var rawNonce: String?
    private var controller: ASAuthorizationController?
    private var continuation: CheckedContinuation<Credential, Error>?

    func signIn() async throws -> Credential {
        let raw = UUID().uuidString.replacingOccurrences(of: "-", with: "")
            + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()

        let authorization = ASAuthorizationController(authorizationRequests: [request])
        authorization.delegate = self
        authorization.presentationContextProvider = self
        rawNonce = raw
        controller = authorization

        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            authorization.performRequests()
        }
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let apple = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = apple.identityToken, let identityToken = String(data: tokenData, encoding: .utf8),
              let codeData = apple.authorizationCode, let code = String(data: codeData, encoding: .utf8),
              let raw = rawNonce else {
            finish(.failure(Failure.incomplete))
            return
        }
        finish(.success(Credential(identityToken: identityToken, authorizationCode: code, rawNonce: raw, fullName: apple.fullName)))
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        if let apple = error as? ASAuthorizationError, apple.code == .canceled {
            finish(.failure(Failure.cancelled))
        } else {
            finish(.failure(error))
        }
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }

    private func finish(_ result: Result<Credential, Error>) {
        let waiting = continuation
        continuation = nil
        rawNonce = nil
        controller = nil
        switch result {
        case .success(let credential): waiting?.resume(returning: credential)
        case .failure(let error): waiting?.resume(throwing: error)
        }
    }
}

/// Apple's own button (`ASAuthorizationAppleIDButton`), with the tap handed to `action`.
struct AppleSignInButton: UIViewRepresentable {
    let action: () -> Void

    func makeUIView(context: Context) -> ASAuthorizationAppleIDButton {
        let button = ASAuthorizationAppleIDButton(type: .signIn, style: .black)
        button.addTarget(context.coordinator, action: #selector(Coordinator.tapped), for: .touchUpInside)
        return button
    }

    func updateUIView(_ uiView: ASAuthorizationAppleIDButton, context: Context) {
        context.coordinator.action = action
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }

    final class Coordinator: NSObject {
        var action: () -> Void

        init(action: @escaping () -> Void) {
            self.action = action
        }

        @objc func tapped() {
            action()
        }
    }
}

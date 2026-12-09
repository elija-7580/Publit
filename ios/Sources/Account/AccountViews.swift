// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import AuthenticationServices
import CryptoKit
import SwiftUI
import UIKit

// MARK: - The sign-in screen

/// Sign-in (email and password, Sign in with Apple, Continue with Google), reached from the Profile tab's "Sign in". "Create
/// account" pushes its own screen (`SherlaneRegisterView`). Once the rider is signed in the screen closes itself (and the
/// register screen above it); the account's own rows (personal information, password, travellers, sign-out and deletion)
/// are on the Profile tab.
struct SherlaneAccountView: View {
    @ObservedObject private var auth = SherlaneAuth.shared
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        Form {
            signedOutSections
            if let message {
                Section { Text(message).foregroundStyle(.red) }
            }
        }
        .navigationTitle(L10n.t("Sherlane account"))
        .disabled(busy)
        .onChange(of: auth.isSignedIn) { _, signedIn in
            if signedIn { dismiss() }
        }
    }

    // MARK: Signed out

    @ViewBuilder
    private var signedOutSections: some View {
        Section {
            TextField(L10n.t("Email"), text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField(L10n.t("Password"), text: $password)
                .textContentType(.password)
            Button(L10n.t("Sign in")) {
                let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
                let secret = password
                run { try await auth.login(email: address, password: secret) }
            }
            .disabled(email.isEmpty || password.isEmpty)
        }
        Section {
            NavigationLink {
                SherlaneRegisterView()
            } label: {
                Text(L10n.t("Create account"))
            }
            .accessibilityIdentifier("accountCreate")
        }
        Section {
            AppleSignInButton { signInWithApple() }
                .frame(height: 44)
                .listRowInsets(EdgeInsets())
            Button { signInWithGoogle() } label: {
                Label(L10n.t("Continue with Google"), systemImage: "globe")
            }
            .accessibilityIdentifier("accountGoogle")
        } footer: {
            Text(L10n.t("Your tickets and saved places stay with your account on every phone you sign in on."))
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
            } catch GoogleSignInFlow.Failure.cancelled {
                // The rider closed Google's sheet or declined there: nothing to report.
            } catch {
                message = AccountMessage.text(for: error)
            }
            busy = false
        }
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

    /// Google's own page in the system sign-in sheet (`GoogleSignInFlow`), then the ID token goes to Sherlane. A build
    /// without a client id says so on the tap instead of showing a dead button.
    private func signInWithGoogle() {
        run {
            let idToken = try await GoogleSignInFlow.shared.signIn()
            try await auth.signInWithGoogle(idToken: idToken)
        }
    }
}

/// What to say when a call fails. Known codes get a sentence; anything else shows the server's title.
enum AccountMessage {
    static func text(for error: Error) -> String {
        if let google = error as? GoogleSignInFlow.Failure {
            switch google {
            case .notConfigured: return L10n.t("Google sign-in is not set up yet.")
            case .tokenExchange: return L10n.t("Could not reach Google. Please try again.")
            case .cancelled, .unexpectedAnswer: return L10n.t("Google sign-in did not finish. Please try again.")
            }
        }
        guard let problem = error as? ApiProblem else { return L10n.t("Something went wrong. Please try again.") }
        switch problem.code {
        case ApiProblem.networkCode: return L10n.t("Could not reach the server.")
        case "ACCOUNT_EXISTS_USE_OTHER_SIGNIN": return L10n.t("An account with this address already exists. Sign in another way.")
        case "APPLE_EMAIL_UNVERIFIED", "GOOGLE_EMAIL_UNVERIFIED": return L10n.t("That address is not verified with the sign-in provider.")
        case "APPLE_SIGNIN_NOT_CONFIGURED": return L10n.t("Apple sign-in is not set up yet.")
        case "GOOGLE_SIGNIN_NOT_CONFIGURED": return L10n.t("Google sign-in is not set up yet.")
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

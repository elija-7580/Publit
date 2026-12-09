// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import AuthenticationServices
import CryptoKit
import Foundation
import UIKit

/// Sign in with Google without Google's SDK (owner, 2026-12-09): the OAuth 2.0 authorization-code flow with PKCE in the
/// system's web sign-in sheet (`ASWebAuthenticationSession`), then the code is exchanged at Google's token endpoint for an
/// ID token, which the caller hands to SherlaneAPI (`auth/external/google`). The app talks to Google
/// (accounts.google.com, oauth2.googleapis.com) only here, only when the rider taps the button.
///
/// The iOS OAuth client id comes from Info.plist (`GoogleIOSClientID`, build setting `GOOGLE_IOS_CLIENT_ID`). Its redirect
/// URI is the reversed client id (`com.googleusercontent.apps.<part>:/oauth2redirect`); `ASWebAuthenticationSession`
/// catches that callback itself, so the scheme needs no entry in `CFBundleURLTypes`. An iOS client has no secret.
@MainActor
final class GoogleSignInFlow: NSObject, @preconcurrency ASWebAuthenticationPresentationContextProviding {
    static let shared = GoogleSignInFlow()

    enum Failure: Error {
        /// No client id in this build.
        case notConfigured
        /// The rider closed the sheet or declined on Google's page.
        case cancelled
        /// The answer did not carry our state, a code, or an ID token with our nonce.
        case unexpectedAnswer
        /// Google's token endpoint refused the code or answered without an ID token.
        case tokenExchange
        /// Google's token endpoint could not be reached.
        case unreachable
    }

    private static let clientSuffix = ".apps.googleusercontent.com"
    private static let authorizeURL = "https://accounts.google.com/o/oauth2/v2/auth"
    private static let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!

    private var session: ASWebAuthenticationSession?

    /// The iOS client id, or nil when the build has none (an unset build setting leaves the key empty).
    static var clientID: String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "GoogleIOSClientID") as? String else { return nil }
        let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard id.hasSuffix(clientSuffix), id.count > clientSuffix.count, !id.contains("$(") else { return nil }
        return id
    }

    /// `com.googleusercontent.apps.<part>` for the client id `<part>.apps.googleusercontent.com`.
    static func redirectScheme(for clientID: String) -> String {
        "com.googleusercontent.apps." + String(clientID.dropLast(clientSuffix.count))
    }

    /// Runs the whole flow and returns Google's ID token.
    func signIn() async throws -> String {
        guard let clientID = Self.clientID else { throw Failure.notConfigured }
        let scheme = Self.redirectScheme(for: clientID)
        let redirectURI = scheme + ":/oauth2redirect"
        let verifier = Self.randomURLSafe(byteCount: 32)
        let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = Self.randomURLSafe(byteCount: 16)
        let nonce = Self.randomURLSafe(byteCount: 16)

        guard var components = URLComponents(string: Self.authorizeURL) else { throw Failure.unexpectedAnswer }
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "openid email profile"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "nonce", value: nonce),
        ]
        guard let url = components.url else { throw Failure.unexpectedAnswer }

        let callback = try await present(url: url, scheme: scheme)
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == state else { throw Failure.unexpectedAnswer }
        if value("error") == "access_denied" { throw Failure.cancelled }
        guard let code = value("code"), !code.isEmpty else { throw Failure.unexpectedAnswer }

        let idToken = try await exchange(code: code, verifier: verifier, clientID: clientID, redirectURI: redirectURI)
        guard Self.claim("nonce", in: idToken) == nonce else { throw Failure.unexpectedAnswer }
        return idToken
    }

    // MARK: Steps

    private func present(url: URL, scheme: String) async throws -> URL {
        defer { session = nil }
        return try await withCheckedThrowingContinuation { continuation in
            let web = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { callback, error in
                if let callback {
                    continuation.resume(returning: callback)
                } else if let web = error as? ASWebAuthenticationSessionError, web.code == .canceledLogin {
                    continuation.resume(throwing: Failure.cancelled)
                } else {
                    // The sheet's own error text is never shown: it reads as "Couldn't sign in with Google".
                    continuation.resume(throwing: Failure.unexpectedAnswer)
                }
            }
            web.presentationContextProvider = self
            // Nothing of the browser's Google sign-in is kept or shared with Safari.
            web.prefersEphemeralWebBrowserSession = true
            session = web
            if !web.start() {
                continuation.resume(throwing: Failure.unexpectedAnswer)
            }
        }
    }

    private func exchange(code: String, verifier: String, clientID: String, redirectURI: String) async throws -> String {
        var request = URLRequest(url: Self.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.formBody([
            ("client_id", clientID),
            ("code", code),
            ("code_verifier", verifier),
            ("grant_type", "authorization_code"),
            ("redirect_uri", redirectURI),
        ])
        struct TokenAnswer: Decodable { let id_token: String? }
        let urlSession = URLSession(configuration: .ephemeral)
        defer { urlSession.finishTasksAndInvalidate() }
        let result: (Data, URLResponse)
        do {
            result = try await urlSession.data(for: request)
        } catch {
            throw Failure.unreachable
        }
        let (data, response) = result
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let answer = try? JSONDecoder().decode(TokenAnswer.self, from: data),
              let idToken = answer.id_token, !idToken.isEmpty else {
            throw Failure.tokenExchange
        }
        return idToken
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }

    // MARK: Helpers

    private static func randomURLSafe(byteCount: Int) -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<byteCount).map { _ in UInt8.random(in: 0...255, using: &generator) }
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func formBody(_ fields: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let pairs = fields.map { name, value in
            "\(name)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
        }
        return Data(pairs.joined(separator: "&").utf8)
    }

    /// A string claim of a JWT's payload, read without checking the signature (SherlaneAPI checks the token).
    private static func claim(_ name: String, in jwt: String) -> String? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while payload.count % 4 != 0 { payload += "=" }
        guard let data = Data(base64Encoded: payload),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object[name] as? String
    }
}

/// How `ApiMessages` reads Google's sheet, with the MAUI app's sentences: a closed sheet shows nothing, no connection is
/// `GOOGLE_UNREACHABLE` ("Can't reach the server…"), and anything else (no client id in the build included) is
/// "Couldn't sign in with Google. Please try again."
extension GoogleSignInFlow.Failure: ApiCodedError {
    var apiCode: String? {
        switch self {
        case .cancelled: return nil
        case .notConfigured: return "GOOGLE_SIGNIN_NOT_CONFIGURED"
        case .unreachable: return "GOOGLE_UNREACHABLE"
        case .unexpectedAnswer, .tokenExchange: return "GOOGLE_TOKEN_INVALID"
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// An error whose text is the app's own sentence, already in the rider's language: a screen shows it as it is.
protocol UserFacingError: Error {
    var userMessage: String { get }
}

/// An error that stands for a server code (the Google or Apple sign-in sheet, for example): `ApiMessages` reads it as that
/// code. `apiCode` is nil for the rider's own cancellation, which shows nothing.
protocol ApiCodedError: Error {
    var apiCode: String? { get }
}

/// The one place a failed call becomes text on screen, as the MAUI app's `ApiMessageMapper` did (owner, 2026-12-09).
///
/// - A known code becomes its sentence.
/// - Any other code shows the server's own human text (the ProblemDetails `title`), but only when it reads like a sentence:
///   text shaped like a code (`^[A-Z][A-Z0-9_]*$`) is never printed, and the generic sentence is shown instead.
/// - `INTERNAL_ERROR` is always the generic sentence: its trace id belongs in a report, never on the screen.
/// - No connection, a timeout or any other transport failure is `NETWORK_UNREACHABLE`'s sentence.
/// - A system error's own description, a raw code, a `detail` and a trace id are never shown.
///
/// Cancellations (`CancellationError`, a cancelled request, a closed Google or Apple sheet) show nothing: callers skip them,
/// and `message(for:)` answers nil for them.
enum ApiMessages {
    /// The generic sentence, for anything without a sentence of its own.
    static let genericKey = "Something went wrong. Please try again."
    /// The code a transport failure reads as.
    static let networkCode = "NETWORK_UNREACHABLE"

    /// Each code's English sentence, which is its key in `Localizable.xcstrings`. The same table as the MAUI app's.
    static let sentenceKeys: [String: String] = [
        "EMAIL_ALREADY_IN_USE": "Email already in use",
        "INVALID_CREDENTIALS": "Invalid credentials.",
        "INVALID_REFRESH_TOKEN": "Invalid refresh token.",
        "REFRESH_TOKEN_EXPIRED": "Refresh token is invalid or expired.",
        "USER_NOT_AUTHENTICATED": "User not authenticated.",
        "STOP_TIME_ZONE_UNKNOWN": "We can't show times for this stop: its local time zone isn't known yet.",
        "NETWORK_UNREACHABLE": "Can't reach the server. Check your connection and try again.",
        "SERVER_UNAVAILABLE": "The service is temporarily unavailable. Please try again shortly.",
        "INSUFFICIENT_BALANCE": "You don't have enough balance for this purchase.",
        "DUPLICATE_PURCHASE": "You have already bought this ticket.",
        "PURCHASE_FAILED": "Purchase failed. Please try again.",
        "WALLET_NOT_FOUND": "Wallet not found.",
        "USER_NOT_FOUND": "We couldn't find that account.",
        "OPERATOR_NOT_FOUND": "That operator is no longer available.",
        "INVALID_NAME": "Please enter a valid name.",
        "NOT_FOUND": "We couldn't find what you were looking for.",
        "VALIDATION_FAILED": "Some of the details you entered aren't valid.",
        "UPSTREAM_UNAVAILABLE": "A service we depend on isn't responding. Please try again shortly.",
        "FORBIDDEN": "You don't have permission to do that.",
        "CONFLICT": "That's already been done.",
        "RATE_LIMITED": "Too many attempts. Please wait a moment and try again.",
        "TIMEOUT": "That took too long. Please try again.",
        "USUAL_ROUTE_LIMIT": "You can keep up to 10 usual routes",
        "USUAL_SCHEDULE_INVALID": "That schedule isn't valid. Check the days, the time and the warning.",
        "USUAL_ROUTE_HAS_TICKETS": "A usual route can't hold tickets.",
        "USUAL_ROUTE_NEEDS_TRANSIT_LEG": "A usual route needs at least one transit leg.",
        "ROUTE_LEG_STATION_ID_TOO_LONG": "A stop's id is too long to save this route.",
        "APP_SESSION_REQUIRED": "Couldn't verify this app with Google Play. Check your connection and try again.",
        "APP_ATTESTATION_FAILED": "Couldn't verify this app with Google Play. Check your connection and try again.",
        "APP_ATTESTATION_UNAVAILABLE": "Couldn't verify this app with Google Play. Check your connection and try again.",
        "TICKET_READING_WAITING": "That ticket is still being read. Try again in a moment.",
        "TICKET_READING_NOT_FAILED": "This ticket is already being read again, or its reading is done.",
        "TICKET_READING_UNAVAILABLE": "AI reading isn't available right now. Fill in the ticket yourself, or try again later.",
        "ACCOUNT_EXISTS_USE_PASSWORD": "This email already has a Sherlane account. Sign in with your password, then link Google in Profile.",
        "GOOGLE_UNREACHABLE": "Can't reach the server. Check your connection and try again.",
        "GOOGLE_TOKEN_INVALID": "Couldn't sign in with Google. Please try again.",
        "GOOGLE_SIGNIN_NOT_CONFIGURED": "Couldn't sign in with Google. Please try again.",
        "GOOGLE_EMAIL_UNVERIFIED": "Your Google email address is not verified, so it can't be used to sign in.",
        "GOOGLE_ALREADY_LINKED": "A Google account is already linked, or this Google account belongs to another Sherlane account.",
        "LAST_SIGN_IN_METHOD": "Set a password before unlinking Google, so you can still sign in.",
        "NO_PASSWORD_SET": "This account has no password yet. Set one instead.",
        "PASSWORD_ALREADY_SET": "This account already has a password. Use Change password instead.",
        "ACCOUNT_EXISTS_USE_OTHER_SIGNIN": "This email already has a Sherlane account. Sign in the way you used before, then link Apple in Profile.",
        "APPLE_UNREACHABLE": "Can't reach the server. Check your connection and try again.",
        "APPLE_TOKEN_INVALID": "Couldn't sign in with Apple. Please try again.",
        "APPLE_TOKEN_REQUEST_FAILED": "Couldn't sign in with Apple. Please try again.",
        "APPLE_SIGNIN_NOT_CONFIGURED": "Couldn't sign in with Apple. Please try again.",
        "APPLE_EMAIL_UNVERIFIED": "Your Apple email address is not verified, so it can't be used to sign in.",
        "APPLE_ALREADY_LINKED": "An Apple account is already linked, or this Apple account belongs to another Sherlane account.",
        "APPLE_NOT_LINKED": "No Apple account is linked to this account.",
        "DELETE_ACCOUNT_PASSWORD_REQUIRED": "Enter your password to delete the account.",
        "DELETE_ACCOUNT_PASSWORD_INVALID": "That password is not right. Nothing was deleted.",
        "DELETE_ACCOUNT_GOOGLE_REQUIRED": "Confirm with Google to delete this account.",
        "DELETE_ACCOUNT_GOOGLE_INVALID": "Google could not confirm that this is your account. Choose the Google account you use with Sherlane and try again.",
        "DELETE_ACCOUNT_APPLE_REQUIRED": "Confirm with Apple to delete this account.",
        "DELETE_ACCOUNT_APPLE_INVALID": "Apple could not confirm that this is your account. Sign in with the Apple ID you use with Sherlane and try again.",
    ]

    /// Codes whose server text is never shown, whatever it says: the generic sentence stands for them.
    private static let genericOnlyCodes: Set<String> = ["INTERNAL_ERROR"]

    /// Anything that is all capitals, digits and underscores, starting with a capital. Server codes look like this, and
    /// nothing written for a person does.
    static func isCodeShaped(_ text: String) -> Bool {
        let capitals: ClosedRange<Unicode.Scalar> = "A"..."Z"
        let digits: ClosedRange<Unicode.Scalar> = "0"..."9"
        let underscore: Unicode.Scalar = "_"
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.unicodeScalars.first, capitals.contains(first) else { return false }
        return trimmed.unicodeScalars.allSatisfy { capitals.contains($0) || digits.contains($0) || $0 == underscore }
    }

    /// The sentence for a code, or nil when the code has none.
    static func sentence(for code: String?) -> String? {
        guard let code, let key = sentenceKeys[code] else { return nil }
        return L10n.t(key)
    }

    /// The text for a failed call: the code's sentence; else the server's human text (`fallback`, the ProblemDetails title)
    /// when it is not shaped like a code; else the generic sentence.
    static func text(code: String?, fallback: String?) -> String {
        if let sentence = sentence(for: code) { return sentence }
        if let code, genericOnlyCodes.contains(code) { return L10n.t(genericKey) }
        if let fallback {
            let trimmed = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !isCodeShaped(trimmed) { return trimmed }
        }
        return L10n.t(genericKey)
    }

    /// The text for a failed call on a screen with its own wording: the code's sentence when the code is known, otherwise
    /// `screenGeneric` (already in the rider's language). The server's text is never shown here.
    static func textOr(code: String?, screenGeneric: String) -> String {
        sentence(for: code) ?? screenGeneric
    }

    /// The text for any error a call threw.
    static func text(for error: Error) -> String {
        if let problem = error as? ApiProblem { return text(code: problem.code, fallback: problem.title) }
        if let coded = error as? ApiCodedError { return text(code: coded.apiCode, fallback: nil) }
        if let own = error as? UserFacingError { return own.userMessage }
        if isTransportFailure(error) { return text(code: networkCode, fallback: nil) }
        return L10n.t(genericKey)
    }

    /// `text(for:)`, or nil for a cancellation (which shows nothing).
    static func message(for error: Error) -> String? {
        isCancellation(error) ? nil : text(for: error)
    }

    /// `textOr(code:screenGeneric:)` for any error a call threw.
    static func textOr(for error: Error, screenGeneric: String) -> String {
        textOr(code: code(of: error), screenGeneric: screenGeneric)
    }

    /// The code an error stands for: the server's, the sign-in sheet's, or `NETWORK_UNREACHABLE` for a transport failure.
    static func code(of error: Error) -> String? {
        if let problem = error as? ApiProblem { return problem.code }
        if let coded = error as? ApiCodedError { return coded.apiCode }
        if let mapped = error as? APIError { return mapped.code }
        if isTransportFailure(error) { return networkCode }
        return nil
    }

    /// The rider's own cancellation, or a superseded request: nothing to show.
    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let url = error as? URLError, url.code == .cancelled { return true }
        if let coded = error as? ApiCodedError, coded.apiCode == nil { return true }
        return false
    }

    /// No answer came: no connection, a timeout, DNS or TLS. A cancelled request is not one.
    static func isTransportFailure(_ error: Error) -> Bool {
        if let url = error as? URLError { return url.code != .cancelled }
        return false
    }
}

/// The map's messages (`TransitGraphMapping.error(for:)`) are already the app's sentences.
extension APIError: UserFacingError {
    var userMessage: String { message }
}

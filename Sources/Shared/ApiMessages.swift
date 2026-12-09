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

/// The one place a failed call becomes text on screen, as the MAUI app's `ApiMessageMapper` did (owner, 2026-12-09).
///
/// - A known code becomes its sentence.
/// - Any other code shows the server's own human text (the ProblemDetails `title`), but only when it reads like a sentence:
///   text shaped like a code (`^[A-Z][A-Z0-9_]*$`) is never printed, and the generic sentence is shown instead.
/// - `INTERNAL_ERROR` is always the generic sentence: its trace id belongs in a report, never on the screen.
/// - No connection, a timeout or any other transport failure is `NETWORK_UNREACHABLE`'s sentence.
/// - A system error's own description, a raw code, a `detail` and a trace id are never shown.
///
/// Cancellations (`CancellationError`, a cancelled request) show nothing: callers skip them, and `message(for:)` answers
/// nil for them.
enum ApiMessages {
    /// The generic sentence, for anything without a sentence of its own.
    static let genericKey = "Something went wrong. Please try again."
    /// The code a transport failure reads as.
    static let networkCode = "NETWORK_UNREACHABLE"

    /// Each code's English sentence, which is its key in `Localizable.xcstrings`. Only the map's codes: this app talks to
    /// the map server alone (the same table as the Android app's `ApiMessages`).
    static let sentenceKeys: [String: String] = [
        "STOP_TIME_ZONE_UNKNOWN": "We can't show times for this stop: its local time zone isn't known yet.",
        "NETWORK_UNREACHABLE": "Can't reach the server. Check your connection and try again.",
        "SERVER_UNAVAILABLE": "The service is temporarily unavailable. Please try again shortly.",
        "OPERATOR_NOT_FOUND": "That operator is no longer available.",
        "NOT_FOUND": "We couldn't find what you were looking for.",
        "VALIDATION_FAILED": "Some of the details you entered aren't valid.",
        "UPSTREAM_UNAVAILABLE": "A service we depend on isn't responding. Please try again shortly.",
        "FORBIDDEN": "You don't have permission to do that.",
        "RATE_LIMITED": "Too many attempts. Please wait a moment and try again.",
        "TIMEOUT": "That took too long. Please try again.",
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

    /// The code an error stands for: the server's, or `NETWORK_UNREACHABLE` for a transport failure.
    static func code(of error: Error) -> String? {
        if let problem = error as? ApiProblem { return problem.code }
        if let mapped = error as? APIError { return mapped.code }
        if isTransportFailure(error) { return networkCode }
        return nil
    }

    /// The rider's own cancellation, or a superseded request: nothing to show.
    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let url = error as? URLError, url.code == .cancelled { return true }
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

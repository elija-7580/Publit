// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The body of SherlaneAPI's anonymous `POST feedback` (Ballast.Feedback's `FeedbackRequest`, camelCase JSON). The request
/// also knows `email`, `stationId` and `stationName`; Publit never sends them: no address and no identifier leave the
/// iPhone (no-tracking rule). A nil field is left out of the JSON.
struct FeedbackBody: Encodable, Equatable {
    let message: String
    var subject: String? = nil
    var category: String? = nil
    let appVersion: String?
    let platform: String?
}

/// Feedback and crash reports to Publit's own server (SherlaneAPI `POST feedback`, 204). Staff read category `Crash` on the
/// Crashes page and everything else on the Feedback page. Sent without the account's token, even when signed in.
enum Feedback {
    /// The server's caps (Ballast.Feedback `FeedbackLimits`): a longer value is refused.
    static let messageMax = 4000
    static let subjectMax = 200
    private static let appVersionMax = 64

    static let crashCategory = "Crash"
    static let problemCategory = "Problem"
    static let platform = "iOS"

    /// "1.3 (156)": version and build.
    static func appVersion(version: String, build: String) -> String {
        clip("\(version) (\(build))", appVersionMax)
    }

    /// This build's `appVersion`.
    static var currentAppVersion: String { appVersion(version: AppInfo.version, build: AppInfo.build) }

    /// "Report a problem": the rider's own words, trimmed and cut to the server's cap; nil while blank (Send stays off).
    static func problem(_ text: String, appVersion: String) -> FeedbackBody? {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return nil }
        return FeedbackBody(message: clip(words, messageMax), category: problemCategory, appVersion: appVersion, platform: platform)
    }

    /// A saved crash report as it is sent: its sendable part only (never the steps kept for diagnostics).
    static func crash(_ savedReport: String, appVersion: String) -> FeedbackBody {
        let text = CrashReportText.forSending(savedReport)
        return FeedbackBody(message: text, subject: CrashReportText.subject(text), category: crashCategory,
                            appVersion: appVersion, platform: platform)
    }

    /// Sends one message. Throws `ApiProblem` for a refusal or when no answer came: never "sent" then.
    static func send(_ body: FeedbackBody, client: SherlaneClient = .shared) async throws {
        try await client.postVoid("feedback", body: body, authorized: false)
    }

    /// `text` cut to at most `max` UTF-16 units (the server counts .NET characters), never inside a character.
    static func clip(_ text: String, _ max: Int) -> String {
        guard text.utf16.count > max else { return text }
        var out = ""
        var used = 0
        for ch in text {
            let n = String(ch).utf16.count
            if used + n > max { break }
            out.append(ch)
            used += n
        }
        return out
    }
}

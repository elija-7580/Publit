// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// Cleans a crash report before it is shown or sent (`PendingCrashReportSheet`). Addresses of web pages, email
/// addresses, coordinates, file paths and identifiers are replaced; the exception and the stack frames stay readable.
enum CrashReportText {
    static let maxLength = 4000

    /// Applied in this order: a web address is cut to its host before any path rule can see it.
    private static let rules: [(pattern: String, replacement: String)] = [
        (##"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"##, "[email]"),
        (##"https?://([^/\s?#"]+)[^\s"]*"##, "$1"),
        (##"(?<![\d.])-?\d{1,3}\.\d{4,}(?:\s*,\s*|\s+)-?\d{1,3}\.\d{4,}(?!\d)"##, "[coordinates]"),
        (##"/(?:var|private|Users)/[^\s"'()<>\[\]]*"##, "[path]"),
        (##"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"##, "[id]"),
        (##"\b[0-9a-fA-F]{32,}\b"##, "[id]"),
    ]

    /// The report as it may be shown and sent: cleaned, trimmed and at most `maxLength` characters.
    static func clean(_ text: String) -> String {
        var out = text
        for rule in rules {
            out = out.replacingOccurrences(of: rule.pattern, with: rule.replacement, options: .regularExpression)
        }
        return String(out.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxLength))
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import Observation

/// Whether crash reports may go to Publit's server. Nothing is sent before the rider chose `.send`.
enum CrashChoice: String {
    case unasked = ""
    case send
    case dontSend

    static let defaultsKey = "crashReports"

    static func from(_ stored: String?) -> CrashChoice {
        guard let stored, !stored.isEmpty, let choice = CrashChoice(rawValue: stored) else { return .unasked }
        return choice
    }
}

/// What the app does with the reports waiting on the iPhone.
enum CrashLaunchAction: Equatable { case nothing, ask, send, delete }

/// The rules of the choice, pure so they are pinned by tests.
enum CrashReportPolicy {
    /// Ask once while nobody chose, send when allowed, delete when not; nothing without waiting reports.
    static func onLaunch(_ choice: CrashChoice, pending: Int) -> CrashLaunchAction {
        guard pending > 0 else { return .nothing }
        switch choice {
        case .unasked: return .ask
        case .send: return .send
        case .dontSend: return .delete
        }
    }

    /// After "Send" / "Don't send" in the question, or the switch in Settings.
    static func afterChoice(_ choice: CrashChoice) -> CrashLaunchAction {
        switch choice {
        case .send: return .send
        case .dontSend: return .delete
        case .unasked: return .nothing
        }
    }

    /// Sends each report once, oldest first, and deletes it once the server took it. The first failure stops the round:
    /// that report and the rest stay for the next launch. Returns how many were sent.
    static func sendEach<R>(_ reports: [R], send: (R) async -> Bool, delete: (R) -> Void) async -> Int {
        var sent = 0
        for report in reports {
            guard await send(report) else { break }
            delete(report)
            sent += 1
        }
        return sent
    }
}

/// The text of a crash report: what went wrong (iOS's crash diagnostic and the crashed thread's stack), the app's version
/// and build, the system's version and the device model, and nothing else. No install id, account, email, place or
/// address: an exception's reason is the one place such data could slip in, so `scrub` runs over every free text. The
/// steps before a crash stay in the diagnostics (`HangLog`); text below `stepsMarker` is never sent.
enum CrashReportText {
    static let stepsMarker = "--- Last steps (stay on this iPhone) ---"

    private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        // The patterns are fixed, so a failure here is a programming error the tests catch.
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static let uri = regex(#"\b[a-zA-Z][a-zA-Z0-9+.\-]{0,31}://[^\s"'<>)\]}]+"#)
    private static let email = regex(#"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#)
    private static let coordinatePair = regex(#"-?\d{1,3}\.\d{2,}\s*[,;]\s*-?\d{1,3}\.\d{2,}"#)
    private static let position = regex(#"\b(lat|lon|lng|latitude|longitude)\s*[=:]\s*-?[\d.,]+"#, .caseInsensitive)
    private static let longDecimal = regex(#"-?\d{1,3}\.\d{4,}"#)
    private static let uuid = regex(#"\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\b"#)
    private static let ipv4 = regex(#"\b\d{1,3}(?:\.\d{1,3}){3}\b"#)

    /// Each match of `re` replaced by `make(groups)`; `groups[0]` is the whole match.
    private static func replace(_ re: NSRegularExpression, in text: String, _ make: ([String]) -> String) -> String {
        let ns = text as NSString
        var out = ""
        var last = 0
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let groups = (0..<m.numberOfRanges).map { i -> String in
                let r = m.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
            out += make(groups)
            last = m.range.location + m.range.length
        }
        out += ns.substring(from: last)
        return out
    }

    /// Takes out what must not leave the iPhone: a web address keeps only its host; coordinates, positions, long numbers,
    /// ids, IP and email addresses become markers.
    static func scrub(_ text: String) -> String {
        var t = replace(uri, in: text) { g in
            let raw = g[0]
            let lower = raw.lowercased()
            if lower.hasPrefix("http://") || lower.hasPrefix("https://"),
               let url = URL(string: raw), let host = url.host, !host.isEmpty {
                return (url.scheme ?? "https") + "://" + host + "/…"
            }
            return "[uri]"
        }
        t = replace(email, in: t) { _ in "[email]" }
        t = replace(coordinatePair, in: t) { _ in "[coords]" }
        t = replace(position, in: t) { g in "\(g[1])=[position]" }
        t = replace(longDecimal, in: t) { _ in "[number]" }
        t = replace(uuid, in: t) { _ in "[id]" }
        t = replace(ipv4, in: t) { _ in "[ip]" }
        return t
    }

    /// The sendable report: one line of versions and device, what iOS recorded and the stack, scrubbed, at most
    /// `Feedback.messageMax`.
    static func compose(appVersion: String, os: String, device: String, what: String, stack: String) -> String {
        // Scrub at most four times what is kept.
        let body = scrub(String((what + "\n\n" + stack).prefix(Feedback.messageMax * 4)))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Feedback.clip("Publit \(appVersion) · \(os) · \(device)\n\n" + body, Feedback.messageMax)
    }

    /// What is sent of a saved file: everything above `stepsMarker`, cut to the server's cap.
    static func forSending(_ saved: String) -> String {
        let head = saved.components(separatedBy: stepsMarker).first ?? saved
        return Feedback.clip(head.trimmingCharacters(in: .whitespacesAndNewlines), Feedback.messageMax)
    }

    /// The subject staff see in the list: the first line after the header (what iOS recorded), else "Crash".
    static func subject(_ report: String) -> String {
        let lines = report.components(separatedBy: "\n")
        let start = lines.firstIndex { $0.trimmingCharacters(in: .whitespaces).isEmpty }.map { $0 + 1 } ?? 1
        let first = lines.dropFirst(start).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }?
            .trimmingCharacters(in: .whitespaces)
        return Feedback.clip(first.flatMap { $0.isEmpty ? nil : $0 } ?? "Crash", Feedback.subjectMax)
    }
}

/// The crash reports waiting on the iPhone, one file each, at most `cap` (the oldest go first). The folder is in
/// Application Support and kept out of backups.
struct CrashReportStore {
    static let cap = 5
    let directory: URL
    var cap = CrashReportStore.cap

    static var standard: CrashReportStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return CrashReportStore(directory: base.appendingPathComponent("crash-reports", isDirectory: true))
    }

    @discardableResult
    func save(_ text: String, at now: Date = Date()) throws -> URL {
        let fm = FileManager.default
        if !fm.fileExists(atPath: directory.path) {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            var dir = directory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? dir.setResourceValues(values)
        }
        var stamp = Int64((now.timeIntervalSince1970 * 1000).rounded())
        var file = directory.appendingPathComponent(name(stamp))
        while fm.fileExists(atPath: file.path) {
            stamp += 1
            file = directory.appendingPathComponent(name(stamp))
        }
        try Data(text.utf8).write(to: file, options: .atomic)
        for old in all().dropLast(cap) { try? fm.removeItem(at: old) }
        return file
    }

    /// Oldest first (the names sort by time).
    func all() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.lastPathComponent.hasPrefix("crash-") && $0.pathExtension == "txt" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    var count: Int { all().count }

    func read(_ file: URL) -> String? {
        (try? Data(contentsOf: file)).flatMap { String(data: $0, encoding: .utf8) }
    }

    func delete(_ file: URL) { try? FileManager.default.removeItem(at: file) }

    func deleteAll() { for f in all() { delete(f) } }

    private func name(_ stamp: Int64) -> String {
        "crash-" + String(repeating: "0", count: max(0, 15 - String(stamp).count)) + String(stamp) + ".txt"
    }
}

/// Crash reports between the iPhone and Publit's server: MetricKit's crash diagnostics (`CrashReports`) are saved here;
/// the rider is asked once (`crashReportPrompt`), and the choice can be changed in Settings → Diagnostics.
@MainActor
@Observable
final class CrashReportOutbox {
    static let shared = CrashReportOutbox()

    private let store: CrashReportStore
    private let defaults: UserDefaults
    /// Reports waiting to be sent.
    private(set) var pending = 0
    /// The question "Send crash report?" is up.
    var asking = false
    private(set) var choice: CrashChoice
    private var sending = false

    init(store: CrashReportStore = .standard, defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        choice = CrashChoice.from(defaults.string(forKey: CrashChoice.defaultsKey))
        pending = store.count
    }

    /// At launch and after each new report: ask, send or delete, as the policy says.
    func reconcile() {
        pending = store.count
        apply(CrashReportPolicy.onLaunch(choice, pending: pending))
    }

    /// New reports from MetricKit.
    func add(_ reports: [String]) {
        guard !reports.isEmpty else { return }
        for text in reports {
            do { try store.save(text) } catch { HangLog.shared.note("crash report not saved: \(type(of: error))") }
        }
        reconcile()
    }

    /// "Send" / "Don't send", or the switch in Settings.
    func choose(_ newChoice: CrashChoice) {
        choice = newChoice
        defaults.set(newChoice.rawValue, forKey: CrashChoice.defaultsKey)
        asking = false
        apply(CrashReportPolicy.afterChoice(newChoice))
    }

    private func apply(_ action: CrashLaunchAction) {
        switch action {
        case .ask: asking = true
        case .send: sendPending()
        case .delete:
            store.deleteAll()
            pending = 0
        case .nothing: break
        }
    }

    private func sendPending() {
        guard !sending else { return }
        sending = true
        let store = self.store
        Task { @MainActor in
            defer {
                sending = false
                pending = store.count
            }
            let appVersion = Feedback.currentAppVersion
            _ = await CrashReportPolicy.sendEach(store.all(), send: { file in
                guard let text = store.read(file), !text.isEmpty else { return true }
                do {
                    try await Feedback.send(Feedback.crash(text, appVersion: appVersion))
                    return true
                } catch {
                    // Kept for the next launch; the failure is noted, never shown as sent.
                    HangLog.shared.note("crash report not sent: \(ApiMessages.code(of: error) ?? "error")")
                    return false
                }
            }, delete: { store.delete($0) })
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import SwiftUI

/// The newest crash report that iOS recorded (`CrashReports`) and the rider has not answered yet. Kept on the device
/// only: nothing is sent until the rider taps Send. A newer crash replaces it.
enum PendingCrashReport {
    static let key = "publit.pendingCrashReport.v1"

    static var hasReport: Bool { load() != nil }

    static func save(_ text: String, defaults: UserDefaults = .standard) {
        guard !text.isEmpty else { return }
        defaults.set(text, forKey: key)
    }

    static func load(defaults: UserDefaults = .standard) -> String? {
        defaults.string(forKey: key)
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}

/// Asks the rider to send the pending crash report. The report is shown cleaned (`CrashReportText.clean`) so the
/// rider can read it first. Send deletes it after success; Don't send deletes it; closing the sheet keeps it.
struct PendingCrashReportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var report = ""
    @State private var status: String?
    @State private var sending = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(L10n.t("Send a crash report so we can fix it? You can read it first."))
                        .foregroundStyle(.secondary)
                    Text(report)
                        .font(.system(.footnote, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let status {
                        Text(status).foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .navigationTitle(L10n.t("Publit closed unexpectedly"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("Don't send")) {
                        PendingCrashReport.clear()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("Send")) { Task { await send() } }
                        .disabled(sending || report.isEmpty)
                }
            }
            .onAppear {
                report = PendingCrashReport.load().map(CrashReportText.clean) ?? ""
            }
        }
    }

    private func send() async {
        sending = true
        defer { sending = false }
        do {
            try await SherlaneFeedback.sendCrash(text: report)
            PendingCrashReport.clear()
            dismiss()
        } catch {
            status = ApiMessages.textOr(for: error, screenGeneric: L10n.t("Couldn't send the report. We'll ask again next time."))
        }
    }
}

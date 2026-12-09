// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// A feedback draft opened from the map's report handoff: the station is named in the subject.
struct SherlaneReportDraft: Identifiable, Equatable {
    let id = UUID()
    let stationName: String?
}

/// Feedback about a station, sent to SherlaneAPI (`feedback`, anonymous). The station is prefilled; the rider writes the message.
struct SherlaneFeedbackSheet: View {
    let stationName: String?

    @Environment(\.dismiss) private var dismiss
    @State private var message = ""
    @State private var status: String?
    @State private var sending = false

    private var trimmed: String {
        message.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Form {
            Section {
                if let stationName {
                    LabeledContent(L10n.t("Station"), value: stationName)
                }
                TextField(L10n.t("What is wrong?"), text: $message, axis: .vertical)
                    .lineLimit(3...8)
            }
            Section {
                Button(L10n.t("Send")) { Task { await send() } }
                    .disabled(trimmed.isEmpty || sending)
                if let status {
                    Text(status).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(L10n.t("Feedback"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.t("Cancel")) { dismiss() }
            }
        }
    }

    private func send() async {
        sending = true
        defer { sending = false }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        do {
            try await SherlaneFeedback.send(SherlaneFeedbackRequest(
                message: trimmed,
                subject: SherlaneFeedback.stationSubject(name: stationName),
                email: nil,
                category: "station",
                appVersion: version,
                platform: "ios"))
            status = L10n.t("Thank you. Your feedback was sent.")
            message = ""
        } catch {
            status = ApiMessages.textOr(for: error, screenGeneric: L10n.t("Couldn't send your feedback. Try again."))
        }
    }
}

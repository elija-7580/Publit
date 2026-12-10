// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The one question after a crash: "Send crash report?" with Send / Don't send, remembered (Settings → Diagnostics →
/// "Send crash reports" changes it later). Shown only while reports wait and nobody chose (`CrashReportOutbox`), and only
/// once the update check at launch is settled (`AppUpdateCheck`): the update prompt goes first, never both at once.
struct CrashReportPrompt: ViewModifier {
    @State private var outbox = CrashReportOutbox.shared
    @State private var updates = AppUpdateCheck.shared

    func body(content: Content) -> some View {
        content.alert(L10n.t("Send crash report?"), isPresented: Binding(get: { outbox.asking && updates.settled },
                                                                        set: { outbox.asking = $0 })) {
            Button(L10n.t("Send")) { outbox.choose(.send) }
            Button(L10n.t("Don't send"), role: .cancel) { outbox.choose(.dontSend) }
        } message: {
            Text(L10n.t("Publit closed unexpectedly. The report says what went wrong, with the app and system version and the device model. No account, email or location."))
        }
    }
}

extension View {
    func crashReportPrompt() -> some View { modifier(CrashReportPrompt()) }
}

/// "Report a problem" (Settings): the rider writes, Publit sends it to its own server (`POST feedback`, category
/// `Problem`) with the app's version and platform. No email field and nothing that identifies the rider. A sent message
/// says so; a failure stays visible with "Try again" and keeps the text. GitHub stays as the other way.
struct ProblemReportView: View {
    let issueURL: URL
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var state: SendState = .editing

    enum SendState: Equatable { case editing, sending, sent, failed(String) }

    private var request: FeedbackBody? { Feedback.problem(text, appVersion: Feedback.currentAppVersion) }
    private var isSending: Bool { state == .sending }

    var body: some View {
        NavigationStack {
            Group {
                if state == .sent {
                    ScrollView {
                        EmptyState(title: L10n.t("Message sent"), systemImage: "checkmark.circle",
                                   message: L10n.t("Thank you. We read every message.")) {
                            Button(L10n.t("Done")) { dismiss() }.buttonStyle(.ink)
                        }
                    }
                } else {
                    form
                }
            }
            .navigationTitle(L10n.t("Report a problem"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if state != .sent {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.t("Cancel")) { dismiss() }.disabled(isSending)
                    }
                }
            }
        }
        .interactiveDismissDisabled(isSending)
    }

    private var form: some View {
        Form {
            Section {
                ZStack(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(L10n.t("What went wrong?"))
                            .foregroundStyle(.tertiary)
                            .padding(.top, 8).padding(.leading, 5)
                            .accessibilityHidden(true)
                    }
                    TextEditor(text: $text)
                        .frame(minHeight: 160)
                        .disabled(isSending)
                        .accessibilityLabel(L10n.t("What went wrong?"))
                        .accessibilityIdentifier("problemReportText")
                        .onChange(of: text) { _, new in
                            if new.utf16.count > Feedback.messageMax { text = Feedback.clip(new, Feedback.messageMax) }
                        }
                }
            } footer: {
                Text(L10n.t("Tell us what went wrong. Publit adds its version; no email or account is sent."))
            }
            if case .failed(let message) = state {
                Section { Notice(level: .critical, title: message) }
            }
            Section {
                Button(action: send) {
                    if isSending {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if case .failed = state {
                        Text(L10n.t("Try again")).frame(maxWidth: .infinity)
                    } else {
                        Text(L10n.t("Send")).frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.ink)
                .disabled(request == nil || isSending)
                .accessibilityIdentifier("problemReportSend")
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Section {
                Link(L10n.t("On GitHub (account needed)"), destination: issueURL)
            }
        }
    }

    private func send() {
        guard let body = request, !isSending else { return }
        state = .sending
        Task { @MainActor in
            do {
                try await Feedback.send(body)
                state = .sent
            } catch {
                if ApiMessages.isCancellation(error) { state = .editing; return }
                state = .failed(ApiMessages.textOr(for: error, screenGeneric: L10n.t("Your message wasn't sent. Please try again.")))
            }
        }
    }
}

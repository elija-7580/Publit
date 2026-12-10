// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The rider's answer to the AI reading of tickets on the Sherlane account (`importedtickets/ai-reading`), shared by the
/// account screen and the ticket screens. Asked only while signed in.
@MainActor @Observable
final class SherlaneTicketReadingConsent {
    static let shared = SherlaneTicketReadingConsent()

    /// Nil until asked.
    private(set) var state: SherlaneTicketAiReading?
    private(set) var failed = false

    /// The AI may read this rider's tickets now: the account offers it and the rider switched it on.
    var isOn: Bool { state?.available == true && state?.allowed == true }

    func refresh() async {
        guard SherlaneAuth.shared.isSignedIn else { state = nil; return }
        do {
            state = try await SherlaneTicketService.aiReading()
            failed = false
        } catch {
            if !ApiMessages.isCancellation(error) { failed = true }
        }
    }

    func set(_ allowed: Bool) async throws {
        try await SherlaneTicketService.setAiReading(allowed)
        state = SherlaneTicketAiReading(available: state?.available ?? true, allowed: allowed)
    }

    func signedOut() { state = nil }
}

/// The switch on the account screen: the AI reading of tickets, off unless the rider turns it on.
struct SherlaneAiReadingSection: View {
    @State private var consent = SherlaneTicketReadingConsent.shared
    @State private var saving = false
    @State private var message: String?

    var body: some View {
        Section {
            if let state = consent.state, state.available {
                Toggle(isOn: Binding(get: { state.allowed == true }, set: { on in
                    saving = true
                    Task {
                        do { try await consent.set(on); message = nil } catch { message = ApiMessages.text(for: error) }
                        saving = false
                    }
                })) {
                    Label("Read tickets with AI", systemImage: "sparkles")
                }
                .disabled(saving)
                .accessibilityIdentifier("accountTicketAiReading")
            } else if consent.state != nil {
                Text("Reading tickets with AI is not offered right now.").foregroundStyle(.secondary)
            } else if consent.failed {
                Text("Couldn't load this setting just now.").foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
            if let message { Text(verbatim: message).font(.footnote).foregroundStyle(Color.danger) }
        } header: {
            Text("Tickets")
        } footer: {
            Text("Publit reads your tickets on this iPhone. With this on, you can also ask your Sherlane account to read a ticket that is on your account; the file is then read by an AI service. Off, no ticket is read by AI.")
        }
        .inkCard()
        .task { await consent.refresh() }
    }
}

/// On a ticket's page while signed in: whether the ticket is on the account, its AI reading (only when the rider switched
/// it on), and reading pasted text with the account (only for a ticket on the account).
struct PassAccountSection: View {
    let pass: TicketPass
    @Environment(PassStore.self) private var store
    @ObservedObject private var auth = SherlaneAuth.shared
    @State private var sync = SherlaneSync.shared
    @State private var consent = SherlaneTicketReadingConsent.shared
    @State private var reading: SherlaneTicketReadingState?
    @State private var working = false
    @State private var message: String?
    @State private var checking: TicketPass?
    @State private var pasting = false

    var body: some View {
        if auth.isSignedIn {
            VStack(alignment: .leading, spacing: 10) {
                Label(onAccount ? L10n.t("On your Sherlane account") : L10n.t("Not on your account yet"),
                      systemImage: onAccount ? "checkmark.icloud" : "icloud.and.arrow.up")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.ink)
                if pass.readingKey != nil {
                    readingRow
                } else if canAskReading {
                    Button {
                        Task { await askReading() }
                    } label: {
                        Label(L10n.t("Read this ticket with AI"), systemImage: "sparkles").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.soft)
                    .disabled(working)
                    .accessibilityIdentifier("passAiReading")
                    Text("The file goes to your Sherlane account and is read by an AI service. You check what it read before it is saved.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if onAccount {
                    Button { pasting = true } label: {
                        Label(L10n.t("Read pasted text with your account"), systemImage: "text.viewfinder").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.soft)
                    .accessibilityIdentifier("passExtractText")
                }
                if let message { Text(verbatim: message).font(.footnote).foregroundStyle(Color.danger) }
            }
            .task { await consent.refresh() }
            .task(id: pass.readingKey) { await watchReading() }
            .sheet(item: $checking) { draft in
                NavigationStack { PassEditorView(mode: .edit(draft)) }
            }
            .sheet(isPresented: $pasting) {
                PassPasteTextView(pass: pass) { draft in
                    // After this sheet has gone: one sheet at a time.
                    Task {
                        try? await Task.sleep(for: .milliseconds(500))
                        checking = draft
                    }
                }
            }
        }
    }

    private var onAccount: Bool { sync.isOnAccount(pass.id) }

    /// Only for a ticket with a file that is not on the account yet, while the rider has the AI reading on.
    private var canAskReading: Bool {
        consent.isOn && !onAccount && (pass.document != nil || pass.originalFile != nil)
    }

    @ViewBuilder
    private var readingRow: some View {
        switch reading?.state {
        case "Ready":
            Button {
                Task { await openReading() }
            } label: {
                Label(L10n.t("Check what the AI read"), systemImage: "checkmark.circle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.ink)
            .disabled(working)
            .accessibilityIdentifier("passCheckReading")
            Button(L10n.t("Keep it as it is")) { store.forgetReading(pass.id) }.buttonStyle(.soft)
        case "Failed":
            Text("The AI could not read this ticket.").font(.subheadline).foregroundStyle(Color.ink)
            HStack {
                Button(L10n.t("Read again")) { Task { await readAgain() } }.buttonStyle(.soft).disabled(working)
                Button(L10n.t("Keep it as it is")) { store.forgetReading(pass.id) }.buttonStyle(.soft)
            }
        default:
            if pass.readingChecked == true {
                Text("Checked. It goes to your account with the next sync.").font(.footnote).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("The AI is reading this ticket…").font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button(L10n.t("Stop waiting")) { store.forgetReading(pass.id) }.buttonStyle(.soft)
                }
            }
        }
    }

    private func askReading() async {
        guard let file = store.accountFile(pass) else {
            message = L10n.t("This ticket's file is too large for your account.")
            return
        }
        working = true
        defer { working = false }
        do {
            let upload = try await SherlaneTicketService.upload(file.data, fileName: file.name, mimeType: file.mime, asyncReading: true)
            var changed = store.pass(pass.id) ?? pass
            changed.readingKey = upload.blobKey
            changed.readingChecked = nil
            store.update(changed)
            message = upload.isWaiting ? nil : L10n.t("The AI does not read this file. It stays as Publit read it.")
            if !upload.isWaiting { store.forgetReading(pass.id) }
        } catch {
            message = ApiMessages.text(for: error)
        }
    }

    /// Asks the account about the reading every few seconds while this page is open. A reading the account no longer
    /// lists is over: the ticket syncs as it is.
    private func watchReading() async {
        guard let key = pass.readingKey, pass.readingChecked != true else { reading = nil; return }
        while !Task.isCancelled {
            do {
                let all = try await SherlaneTicketService.readings()
                guard let match = all.first(where: { $0.blobKey == key }) else {
                    store.forgetReading(pass.id)
                    return
                }
                reading = match
                if match.state != "Waiting" { return }
            } catch {
                if ApiMessages.isCancellation(error) { return }
            }
            try? await Task.sleep(for: .seconds(5))
        }
    }

    private func openReading() async {
        guard let key = pass.readingKey else { return }
        working = true
        defer { working = false }
        do {
            let upload = try await SherlaneTicketService.reading(blobKey: key)
            var draft = upload.extraction.map { SherlaneTicketMapping.apply($0, to: pass) } ?? pass
            draft.readingChecked = true
            checking = draft
        } catch let problem as ApiProblem where problem.status == 404 {
            store.forgetReading(pass.id)
        } catch {
            message = ApiMessages.text(for: error)
        }
    }

    private func readAgain() async {
        guard let key = pass.readingKey else { return }
        working = true
        defer { working = false }
        do {
            try await SherlaneTicketService.readAgain(blobKey: key)
            reading = SherlaneTicketReadingState(blobKey: key, state: "Waiting")
            await watchReading()
        } catch {
            message = ApiMessages.text(for: error)
        }
    }
}

/// Paste a ticket's text (an SMS or a confirmation) and let the account read it (`importedtickets/extract-text`); only
/// for a ticket on the account. What it read is shown on the edit screen to check before saving.
struct PassPasteTextView: View {
    let pass: TicketPass
    let done: (TicketPass) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var working = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L10n.t("Ticket text"), text: $text, axis: .vertical).lineLimit(6...14)
                } footer: {
                    Text("Your Sherlane account reads the text. Nothing is saved until you check it, and the changes stay on this iPhone.")
                }
                if let message { Section { Text(verbatim: message).foregroundStyle(Color.danger) } }
            }
            .inkList()
            .navigationTitle(L10n.t("Read pasted text"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("Read")) { Task { await read() } }
                        .disabled(working || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func read() async {
        working = true
        defer { working = false }
        do {
            let extraction = try await SherlaneTicketService.extractText(String(text.prefix(20_000)))
            dismiss()
            done(SherlaneTicketMapping.apply(extraction, to: pass))
        } catch {
            message = ApiMessages.text(for: error)
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The AI reading notices above the wallet, for a signed-in rider: a reading that is ready to check opens its form; a
/// failed one offers Read again and Dismiss. It loads when it appears and whenever `refreshID` changes (pull to refresh).
/// A failed list shows no card and keeps no earlier list.
struct TicketReadingCards: View {
    /// Changing this value reloads the readings (the wallet bumps it on pull to refresh).
    var refreshID: Int = 0
    @State private var cards: [TicketReadingCard] = []
    @State private var openedReading: OpenedReading?
    @State private var readingAgain: String?
    @State private var readAgainFailed = false

    /// The reading whose form is open, identifiable for the sheet.
    private struct OpenedReading: Identifiable {
        let id: String
    }

    var body: some View {
        Group {
            ForEach(cards, id: \.key) { card in
                switch card {
                case .ready(let blobKey):
                    readyCard(blobKey)
                case .failed(let blobKey, let failure):
                    failedCard(blobKey, failure: failure)
                }
            }
        }
        .task(id: refreshID) { await reload() }
        .sheet(item: $openedReading, onDismiss: { Task { await reload() } }) { reading in
            NavigationStack {
                SherlaneImportView(readyBlobKey: reading.id)
            }
        }
    }

    private func readyCard(_ blobKey: String) -> some View {
        Button {
            TicketReadings.markOpened(blobKey)
            openedReading = OpenedReading(id: blobKey)
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Your ticket is ready to check")
                        .font(.body.weight(.semibold))
                    Text("Read by AI, check it before you travel")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("readingReady")
    }

    private func failedCard(_ blobKey: String, failure: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("We couldn't read your ticket")
                .font(.body.weight(.semibold))
            if let failure, !failure.isEmpty {
                Text(verbatim: failure)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if readAgainFailed {
                Text("Couldn't start the reading again.")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            HStack(spacing: 10) {
                Button(L10n.t("Read again")) { Task { await readAgain(blobKey) } }
                    .buttonStyle(.soft)
                    .disabled(readingAgain == blobKey)
                    .accessibilityIdentifier("readingAgain")
                Button(L10n.t("Dismiss")) { dismiss(blobKey) }
                    .buttonStyle(.soft)
                    .accessibilityIdentifier("readingDismiss")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    /// The list of the signed-in account's readings. Signed out there are none; a failed call is logged and shows nothing.
    private func reload() async {
        guard SherlaneAuth.shared.isSignedIn else {
            cards = []
            return
        }
        do {
            let items = try await TicketReadings.list()
            cards = TicketReadingRule.cards(items, opened: TicketReadings.opened, dismissed: TicketReadings.dismissed)
        } catch {
            HangLog.shared.note("ticket readings not loaded: \(error.localizedDescription)")
            cards = []
        }
    }

    private func readAgain(_ blobKey: String) async {
        readingAgain = blobKey
        readAgainFailed = false
        defer { readingAgain = nil }
        do {
            try await TicketReadings.readAgain(blobKey: blobKey)
            await reload()
        } catch {
            HangLog.shared.note("ticket read again failed: \(error.localizedDescription)")
            readAgainFailed = true
        }
    }

    private func dismiss(_ blobKey: String) {
        TicketReadings.markDismissed(blobKey)
        cards = cards.filter { $0.key != blobKey }
    }
}

private extension TicketReadingCard {
    var key: String {
        switch self {
        case .ready(let blobKey): return blobKey
        case .failed(let blobKey, _): return blobKey
        }
    }
}

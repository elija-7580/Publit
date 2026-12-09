// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// The Sherlane account's part of the Tickets tab: the wallet and tickets, and the Shop when the server switched it on.
/// Signed out it shows nothing: the account is optional and the tab works without it.
struct SherlaneTicketsCard: View {
    @ObservedObject private var auth = SherlaneAuth.shared
    @State private var balance: String?
    @State private var shopShown = false

    var body: some View {
        if auth.isSignedIn {
            VStack(alignment: .leading, spacing: 0) {
                NavigationLink { SherlaneWalletScreen() } label: {
                    row(symbol: "wallet.pass", title: L10n.t("Wallet and Sherlane tickets"),
                        detail: balance.map { L10n.f("Balance %@", $0) })
                }
                .accessibilityIdentifier("sherlaneWallet")
                if shopShown {
                    Divider().padding(.leading, 46)
                    NavigationLink { SherlaneShopView() } label: {
                        row(symbol: "cart", title: L10n.t("Shop"), detail: L10n.t("Search and order tickets from the sellers"))
                    }
                    .accessibilityIdentifier("sherlaneShop")
                }
            }
            .buttonStyle(.plain)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .task(id: auth.isSignedIn) { await load() }
        }
    }

    private func row(symbol: String, title: String, detail: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.subheadline.weight(.semibold))
                if let detail { Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(14)
        .contentShape(Rectangle())
    }

    private func load() async {
        // The balance is a hint on the card; the screen says when it could not be read.
        if let wallet = try? await SherlaneWalletService.wallet() {
            balance = SherlaneMoney.text(wallet.balance, wallet.currency)
        } else {
            balance = nil
        }
        // Any failure reads as off: the Shop is hidden, never shown half-working.
        shopShown = await SherlaneShop.isShown()
    }
}

/// The wallet (balance, held and free money, the latest payments), the tickets bought through Sherlane and the tickets kept
/// on the account. Each part is read on its own: one that fails says so with Try again, and the others still show.
struct SherlaneWalletScreen: View {
    private enum Load<Value> {
        case loading
        case loaded(Value)
        case failed(String)
    }

    @State private var wallet: Load<SherlaneWallet?> = .loading
    @State private var tickets: Load<[SherlaneTicket]> = .loading
    @State private var imported: Load<[SherlaneImportedTicket]> = .loading

    var body: some View {
        List {
            walletSection
            historySection
            ticketsSection
            importedSection
        }
        .inkList()
        .navigationTitle("Wallet")
        .refreshable { await loadAll() }
        .task { await loadAll() }
    }

    // MARK: Sections

    @ViewBuilder
    private var walletSection: some View {
        Section {
            switch wallet {
            case .loading: loadingRow
            case .failed(let message): failedRow(message) { await loadWallet() }
            case .loaded(nil):
                Text("No wallet yet. It is made with your first top-up or purchase.").foregroundStyle(.secondary)
            case .loaded(let value?):
                LabeledContent(L10n.t("Balance")) {
                    Text(verbatim: SherlaneMoney.text(value.balance, value.currency)).monospacedDigit()
                }
                if let reserved = value.reserved, reserved != 0 {
                    LabeledContent(L10n.t("Held for orders")) {
                        Text(verbatim: SherlaneMoney.text(reserved, value.currency)).monospacedDigit()
                    }
                }
                if let available = value.available {
                    LabeledContent(L10n.t("Available")) {
                        Text(verbatim: SherlaneMoney.text(available, value.currency)).monospacedDigit()
                    }
                }
            }
        } header: {
            Text("Wallet")
        }
        .inkCard()
    }

    @ViewBuilder
    private var historySection: some View {
        if case .loaded(let value?) = wallet {
            Section {
                let rows = value.recentTransactions ?? []
                if rows.isEmpty {
                    Text("No payments yet.").foregroundStyle(.secondary)
                }
                ForEach(rows) { row in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: row.title).font(.subheadline.weight(.semibold))
                            if let text = row.description?.trimmingCharacters(in: .whitespaces), !text.isEmpty {
                                Text(verbatim: text).font(.footnote).foregroundStyle(.secondary)
                            }
                            if let at = SherlaneTicketTime.text(row.createdAt) {
                                Text(verbatim: at).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 8)
                        Text(verbatim: (row.isOutgoing ? "−" : "+") + SherlaneMoney.text(abs(row.amount), row.currency ?? value.currency))
                            .monospacedDigit()
                            .foregroundStyle(row.isOutgoing ? Color.ink : Color.live)
                    }
                }
            } header: {
                Text("Payment history")
            } footer: {
                Text("The latest payments of your Sherlane wallet.")
            }
            .inkCard()
        }
    }

    @ViewBuilder
    private var ticketsSection: some View {
        Section {
            switch tickets {
            case .loading: loadingRow
            case .failed(let message): failedRow(message) { await loadTickets() }
            case .loaded(let rows):
                if rows.isEmpty { Text("No tickets bought through Sherlane yet.").foregroundStyle(.secondary) }
                ForEach(rows) { ticket in
                    NavigationLink { SherlaneTicketView(ticket: ticket) } label: {
                        ticketRow(name: ticket.name, status: ticket.statusText, active: ticket.isActive,
                                  detail: validity(from: ticket.validFrom, to: ticket.validTo, zone: nil, withTime: true))
                    }
                }
            }
        } header: {
            Text("Bought tickets")
        }
        .inkCard()
    }

    @ViewBuilder
    private var importedSection: some View {
        Section {
            switch imported {
            case .loading: loadingRow
            case .failed(let message): failedRow(message) { await loadImported() }
            case .loaded(let rows):
                if rows.isEmpty { Text("No tickets kept on your account.").foregroundStyle(.secondary) }
                ForEach(rows) { ticket in
                    ticketRow(name: ticket.name, status: ticket.statusText, active: ticket.status == 0,
                              detail: [ticket.operatorNameSnapshot, ticket.route,
                                       validity(from: ticket.validFrom, to: ticket.validTo, zone: ticket.timeZoneId,
                                                withTime: ticket.validityHasTime ?? true)]
                                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                }
            }
        } header: {
            Text("Imported tickets")
        } footer: {
            Text("Tickets bought elsewhere and kept on your Sherlane account.")
        }
        .inkCard()
    }

    // MARK: Rows

    private var loadingRow: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text("Loading…").foregroundStyle(.secondary)
        }
    }

    private func failedRow(_ message: String, retry: @escaping () async -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            InlineNotice(text: message)
            Button(L10n.t("Try again")) { Task { await retry() } }
                .buttonStyle(.soft)
        }
    }

    private func ticketRow(name: String, status: String, active: Bool, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: name).font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Text(verbatim: status).font(.footnote.weight(.semibold))
                    .foregroundStyle(active ? Color.live : .secondary)
            }
            if let detail, !detail.isEmpty {
                Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func validity(from: String?, to: String?, zone: String?, withTime: Bool) -> String? {
        let start = SherlaneTicketTime.text(from, zone: zone, withTime: withTime)
        let end = SherlaneTicketTime.text(to, zone: zone, withTime: withTime)
        switch (start, end) {
        case let (s?, e?): return L10n.f("%1$@ – %2$@", s, e)
        case let (nil, e?): return L10n.f("Valid until %@", e)
        case let (s?, nil): return L10n.f("Valid from %@", s)
        default: return nil
        }
    }

    // MARK: Loading

    private func loadAll() async {
        async let a: Void = loadWallet()
        async let b: Void = loadTickets()
        async let c: Void = loadImported()
        _ = await (a, b, c)
    }

    private func loadWallet() async {
        do { wallet = .loaded(try await SherlaneWalletService.wallet()) } catch { wallet = .failed(ApiMessages.text(for: error)) }
    }

    private func loadTickets() async {
        do { tickets = .loaded(try await SherlaneWalletService.tickets()) } catch { tickets = .failed(ApiMessages.text(for: error)) }
    }

    private func loadImported() async {
        do { imported = .loaded(try await SherlaneWalletService.importedTickets()) } catch { imported = .failed(ApiMessages.text(for: error)) }
    }
}

/// One bought ticket: its code (a QR code is drawn here; any other kind is shown as its reference), validity and status.
struct SherlaneTicketView: View {
    let ticket: SherlaneTicket

    var body: some View {
        List {
            Section {
                if ticket.isQR, let data = ticket.data, let image = Self.qrImage(data) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 260)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .accessibilityLabel(Text("Ticket code"))
                } else if let data = ticket.data ?? ticket.externalTicketId {
                    LabeledContent(L10n.t("Reference")) { Text(verbatim: data).textSelection(.enabled) }
                }
            }
            .inkCard()
            Section {
                LabeledContent(L10n.t("Status"), value: ticket.statusText)
                if let from = SherlaneTicketTime.text(ticket.validFrom) { LabeledContent(L10n.t("Valid from"), value: from) }
                if let to = SherlaneTicketTime.text(ticket.validTo) { LabeledContent(L10n.t("Valid until"), value: to) }
                if let option = ticket.option, let price = option.price, let currency = option.currency {
                    LabeledContent(L10n.t("Price"), value: SherlaneMoney.text(price, currency))
                }
                if let seller = ticket.option?.adapterName { LabeledContent(L10n.t("Sold by"), value: seller) }
            } footer: {
                Text("Times are shown in this iPhone's time zone.")
            }
            .inkCard()
        }
        .inkList()
        .navigationTitle(Text(verbatim: ticket.name))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// A sharp QR code of the ticket's text: whole pixels, no smoothing.
    static func qrImage(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

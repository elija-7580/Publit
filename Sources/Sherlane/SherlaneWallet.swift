// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// `WalletResponse`: the balance, what is held for orders under way, what is free to spend, and the latest movements.
struct SherlaneWallet: Decodable, Equatable, Sendable {
    let balance: Decimal
    let reserved: Decimal?
    let available: Decimal?
    let currency: String
    let recentTransactions: [SherlaneWalletTransaction]?
}

/// `WalletTransactionResponse`. `type` is `TransactionType` as a number (Deposit 0, Withdrawal 1, TicketPurchase 2, Refund 3,
/// Hold 4, Release 5).
struct SherlaneWalletTransaction: Decodable, Identifiable, Equatable, Sendable {
    let id: Int
    let amount: Decimal
    let type: Int
    let description: String?
    let createdAt: String?
    let currency: String?

    var title: String {
        switch type {
        case 0: return L10n.t("Top-up")
        case 1: return L10n.t("Withdrawal")
        case 2: return L10n.t("Ticket purchase")
        case 3: return L10n.t("Refund")
        case 4: return L10n.t("Held for an order")
        case 5: return L10n.t("Released")
        default: return L10n.t("Payment")
        }
    }

    /// Money that left the wallet (a purchase, a withdrawal, a hold) is shown with a minus.
    var isOutgoing: Bool { [1, 2, 4].contains(type) }
}

/// `TicketOptionResponse`, the fields a bought ticket shows.
struct SherlaneTicketOption: Decodable, Equatable, Sendable {
    let name: String?
    let description: String?
    let adapterName: String?
    let price: Decimal?
    let currency: String?
}

/// `TicketResponse`: a ticket bought through Sherlane. `format` is `TicketFormat` (QR 0, Barcode 1, PDF 2, NFC 3,
/// Reference 4) and `status` is `TicketStatus` (Active 0, Used 1, Expired 2, Cancelled 3, Refunded 4), both as numbers.
struct SherlaneTicket: Decodable, Identifiable, Equatable, Sendable {
    let id: Int
    let externalTicketId: String?
    let format: Int
    let data: String?
    let validFrom: String?
    let validTo: String?
    let status: Int
    let option: SherlaneTicketOption?

    var name: String { option?.name?.trimmingCharacters(in: .whitespaces).isEmpty == false ? option!.name! : L10n.t("Ticket") }
    var isQR: Bool { format == 0 }
    var statusText: String { SherlaneTicketStatus.text(status) }
    var isActive: Bool { status == 0 }
}

/// `ImportedTicketResponse`, the fields the list shows: a ticket bought elsewhere and kept on the account. `status` is
/// `ImportedTicketStatus` (Active 0, Used 1, Expired 2, Cancelled 3).
struct SherlaneImportedTicket: Decodable, Identifiable, Equatable, Sendable {
    let id: Int
    let operatorNameSnapshot: String?
    let status: Int
    let ticketName: String?
    let routeDescription: String?
    let originName: String?
    let destinationName: String?
    let price: Decimal?
    let currency: String?
    let validFrom: String?
    let validTo: String?
    let timeZoneId: String?
    let validityHasTime: Bool?
    // The fields the ticket sync reads (`ImportedTicketResponse`). The list leaves `rawPayload` and `payloadBytes` out; a
    // single ticket (`GET importedtickets/{id}`) has them.
    var clientId: String? = nil
    /// `ImportSource` as its number.
    var source: Int? = nil
    var rawPayload: String? = nil
    /// `BarcodeSymbology`: QrCode 0, Aztec 1, Pdf417 2, DataMatrix 3, Code128 4, Code39 5, Ean13 6, Itf 7.
    var payloadSymbology: Int? = nil
    /// `TicketFormat`: QR 0, Barcode 1, PDF 2, NFC 3, Reference 4.
    var payloadFormat: Int? = nil
    /// The code's bytes, base64.
    var payloadBytes: String? = nil
    var payloadBytesExact: Bool? = nil
    /// `GateCodeKind`: None 0, OriginalImage 1, VerifiedRedraw 2. Above None, `GET importedtickets/{id}/code` has the image.
    var gateKind: Int? = nil
    var sourceFileContentType: String? = nil
    var filesRemovedAt: String? = nil
    var journeyId: Int? = nil
    var createdAt: String? = nil
    var updatedAt: String? = nil

    var name: String {
        if let name = ticketName?.trimmingCharacters(in: .whitespaces), !name.isEmpty { return name }
        if let route = routeDescription?.trimmingCharacters(in: .whitespaces), !route.isEmpty { return route }
        return L10n.t("Ticket")
    }

    var route: String? {
        guard let from = originName, let to = destinationName, !from.isEmpty, !to.isEmpty else { return nil }
        return "\(from) → \(to)"
    }

    var statusText: String { SherlaneTicketStatus.text(status) }
}

enum SherlaneTicketStatus {
    static func text(_ status: Int) -> String {
        switch status {
        case 0: return L10n.t("Valid")
        case 1: return L10n.t("Used")
        case 2: return L10n.t("Expired")
        case 3: return L10n.t("Cancelled")
        case 4: return L10n.t("Refunded")
        default: return L10n.t("Unknown")
        }
    }
}

private struct SherlaneImportedPage: Decodable {
    let data: [SherlaneImportedTicket]
}

/// The wallet and tickets of the signed-in account. Read only here: buying goes through the shop.
enum SherlaneWalletService {
    /// The wallet, or nil when the account has none yet (`WALLET_NOT_FOUND`): absence, said as absence.
    static func wallet() async throws -> SherlaneWallet? {
        do {
            return try await SherlaneClient.shared.get("wallet")
        } catch let problem as ApiProblem where problem.status == 404 {
            return nil
        }
    }

    static func tickets() async throws -> [SherlaneTicket] {
        try await SherlaneClient.shared.get("tickets")
    }

    static func importedTickets() async throws -> [SherlaneImportedTicket] {
        let page: SherlaneImportedPage = try await SherlaneClient.shared.get(
            "importedtickets", query: [URLQueryItem(name: "page", value: "1"), URLQueryItem(name: "perPage", value: "100")])
        return page.data
    }
}

/// Times of a ticket, in the phone's zone (a bought ticket's validity is shown where the phone is, CLAUDE.md, named
/// exceptions) or, for an imported ticket, in its own zone when it has one.
enum SherlaneTicketTime {
    static func text(_ iso: String?, zone: String? = nil, withTime: Bool = true) -> String? {
        guard let iso, let date = SherlaneDates.parse(iso) else { return nil }
        let formatter = DateFormatter()
        formatter.timeZone = zone.flatMap(TimeZone.init(identifier:)) ?? .current
        formatter.dateStyle = .medium
        formatter.timeStyle = withTime ? .short : .none
        return formatter.string(from: date)
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// `JourneyPriceResponse` as SherlaneAPI answers a price call. Lists that the server always sends are optional here, so an
/// answer missing one reads as empty rather than failing the whole price.
struct SherlanePriceResponse: Codable, Equatable, Sendable {
    let legs: [SherlanePricedLeg]?
    let tickets: [SherlanePricedTicket]?
    let totals: [SherlanePriceTotal]?
    let unknownPriceCount: Int?
    let pricedAt: String?
    /// The tickets were grouped greedily, not by the exact search: the total may not be the cheapest set.
    var groupedGreedily: Bool? = nil
}

/// `PricedLegDto`: how one leg is covered. `state` is one of `LegPriceStates` (NoTicketNeeded, Covered, BuyElsewhere, NoTicketFound).
struct SherlanePricedLeg: Codable, Equatable, Sendable {
    let index: Int
    let state: String
    let ticketIndex: Int?
    let whereToBuyEn: String?
}

/// `PricedTicketDto`: one ticket that covers one or more legs. `priceState` is one of `TicketPriceStates`.
struct SherlanePricedTicket: Codable, Equatable, Sendable {
    let index: Int
    /// The fare product. A usual route's price check matches the saved and the new ticket by it.
    var productId: Int? = nil
    let nameEn: String?
    let nameHr: String?
    let schemeName: String?
    let operatorLabel: String?
    let legIndexes: [Int]?
    let priceState: String
    let amount: Decimal?
    let currency: String?
    /// The day the price was last confirmed, `yyyy-MM-dd` (the "as of" date riders see).
    let priceAsOf: String?
    let isStale: Bool?
    let purchaseOptions: [SherlanePurchaseOption]?
    let priceNoteEn: String?
    let unknownReason: String?
    let lookupError: String?
    let origin: String?
}

/// `TicketPurchaseOptionDto`: a way to buy the ticket (`Channel`), with its own note and link.
struct SherlanePurchaseOption: Codable, Equatable, Sendable {
    let channel: String
    let noteEn: String?
    let url: String?
}

/// `PriceTotalDto(Currency, Amount)`: the server's total per currency. Never summed on the phone.
struct SherlanePriceTotal: Codable, Equatable, Sendable {
    let currency: String
    let amount: Decimal
}

/// What the trip screen says about a price answer. Every number here is the server's own; the phone adds nothing and never
/// fills a missing price from another source (CLAUDE.md, failure and fallback paths).
enum SherlanePriceSummary {
    enum TicketState: Equatable, Sendable {
        case priced
        case free
        case unknown
        case lookupFailed
    }

    struct TicketLine: Equatable, Sendable {
        let name: String
        let state: TicketState
        let amount: Decimal?
        let currency: String
        let asOf: String?
        let isStale: Bool
        let channels: [String]
    }

    static func totals(_ response: SherlanePriceResponse) -> [SherlanePriceTotal] {
        response.totals ?? []
    }

    static func unknownCount(_ response: SherlanePriceResponse) -> Int {
        response.unknownPriceCount ?? 0
    }

    /// True only when every leg is covered or needs no ticket, and no price is unknown or failed. Only then is the total the
    /// whole cost of the trip; otherwise the screen says the total is partial.
    static func isComplete(_ response: SherlanePriceResponse) -> Bool {
        let legs = response.legs ?? []
        let legsCovered = !legs.isEmpty && legs.allSatisfy { $0.state == "NoTicketNeeded" || $0.state == "Covered" }
        let tickets = response.tickets ?? []
        let anyFailed = tickets.contains { $0.priceState == "LookupFailed" }
        return legsCovered && unknownCount(response) == 0 && !anyFailed
    }

    /// The tickets in the order the server gave them, with what the screen needs to show each.
    static func ticketLines(_ response: SherlanePriceResponse) -> [TicketLine] {
        (response.tickets ?? []).map { ticket in
            TicketLine(
                name: ticket.nameEn ?? ticket.nameHr ?? ticket.schemeName ?? "",
                state: state(of: ticket.priceState),
                amount: ticket.amount,
                currency: ticket.currency ?? "EUR",
                asOf: ticket.priceAsOf,
                isStale: ticket.isStale ?? false,
                channels: (ticket.purchaseOptions ?? []).map(\.channel)
            )
        }
    }

    /// The oldest "as of" date among the priced tickets (`yyyy-MM-dd`), the date the whole answer is at least that current.
    static func earliestAsOf(_ response: SherlanePriceResponse) -> String? {
        (response.tickets ?? []).compactMap { $0.amount == nil ? nil : $0.priceAsOf }.min()
    }

    /// The legs that have no ticket and no price yet, by index: they show as "price unknown" and never as zero.
    static func legsWithoutPrice(_ response: SherlanePriceResponse) -> [Int] {
        (response.legs ?? []).filter { $0.state == "NoTicketFound" || $0.state == "BuyElsewhere" }.map(\.index)
    }

    static func state(of priceState: String) -> TicketState {
        switch priceState {
        case "Priced": .priced
        case "Free": .free
        case "LookupFailed": .lookupFailed
        default: .unknown
        }
    }
}

/// The two anonymous price calls. Neither sends the account's token: a price is the same for everyone.
enum SherlaneFares {
    /// `POST fares/price` for one trip's legs.
    static func price(_ legs: [SherlaneLeg]) async throws -> SherlanePriceResponse {
        try await SherlaneClient.shared.post("fares/price", body: LegsBody(legs: legs.map(\.forPricing)), authorized: false)
    }

    /// `POST fares/price-many` for the planner's route cards, one answer per journey, in the same order.
    static func priceMany(_ journeys: [[SherlaneLeg]]) async throws -> [SherlanePriceResponse] {
        let body = JourneysBody(journeys: journeys.map { LegsBody(legs: $0.map(\.forPricing)) })
        return try await SherlaneClient.shared.post("fares/price-many", body: body, authorized: false)
    }

    private struct LegsBody: Encodable {
        let legs: [SherlaneLeg]
    }

    private struct JourneysBody: Encodable {
        let journeys: [LegsBody]
    }
}

/// Money as the phone shows it, in the ticket's own currency (nothing is converted).
enum SherlaneMoney {
    static func text(_ amount: Decimal, _ currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        formatter.locale = .current
        return formatter.string(from: NSDecimalNumber(decimal: amount)) ?? "\(amount) \(currency)"
    }

    /// The server's totals, one per currency, joined: "€3.20 + 450 Ft". Nil when there is none.
    static func totals(_ response: SherlanePriceResponse) -> String? {
        let totals = SherlanePriceSummary.totals(response)
        guard !totals.isEmpty else { return nil }
        return totals.map { text($0.amount, $0.currency) }.joined(separator: " + ")
    }

    /// The one line a route card shows: the total, "€3.20 + price unknown" when part of it is not known, or "Price unknown".
    /// Never a total that leaves a leg out without saying so.
    static func cardLine(_ response: SherlanePriceResponse) -> String {
        guard let total = totals(response) else { return L10n.t("Price unknown") }
        return SherlanePriceSummary.isComplete(response) ? total : L10n.f("%@ + price unknown", total)
    }

    /// `yyyy-MM-dd` as a day in the phone's style (the date itself, in no zone).
    static func day(_ text: String) -> String {
        let parser = DateFormatter()
        parser.calendar = Calendar(identifier: .gregorian)
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(identifier: "UTC")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: text) else { return text }
        let out = DateFormatter()
        out.timeZone = TimeZone(identifier: "UTC")
        out.dateStyle = .medium
        out.timeStyle = .none
        return out.string(from: date)
    }
}

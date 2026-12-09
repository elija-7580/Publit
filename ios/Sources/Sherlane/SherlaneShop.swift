// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The Shop, behind the server's switches (`shop/status`). Everything here is hidden unless `enabled` is true; buying also
/// needs `buyingEnabled`. Enums are numbers on the wire (no string converter on these DTOs).
enum SherlaneShop {
    /// `ShopStatusResponse`.
    struct Status: Decodable, Equatable, Sendable {
        let enabled: Bool
        let buyingEnabled: Bool
        let livePricesEnabled: Bool
    }

    /// The switches. Any failure reads as off: the Shop is hidden, never shown half-working.
    static func status() async -> Status? {
        try? await SherlaneClient.shared.get("shop/status")
    }

    static func isShown() async -> Bool {
        (await status())?.enabled ?? false
    }

    /// `ShopOffer`, the fields the screen shows. `departure` is the server's offset date-time text.
    struct Offer: Decodable, Equatable, Sendable, Identifiable {
        var id: String { offerRef }
        let offerRef: String
        let seller: String
        let sellerName: String
        let sandbox: Bool?
        let official: Bool?
        let price: Price?
        let priceProblem: String?
        let carrierName: String?
        let departure: String?

        struct Price: Decodable, Equatable, Sendable {
            let amount: Decimal
            let currency: String
            let note: String?
        }
    }

    /// One result of the merged search (`ShopResult`), the offer and its notes.
    struct Result: Decodable, Equatable, Sendable {
        let offer: Offer
    }

    /// One place of the shop's place search (`ShopPlaceSearchItem`): a Sherlane station or city whose `globalId` names a search end.
    struct Place: Decodable, Equatable, Sendable, Identifiable {
        var id: String { globalId }
        let globalId: String
        let name: String
        let level: String
        let kind: String?
        let countryIso: String
        let parentName: String?
    }

    /// `GET shop/places/search?q=`: the places the rider can search from and to. Signed in only (the server's own rule).
    static func placeSearch(_ text: String) async throws -> [Place] {
        try await SherlaneClient.shared.get("shop/places/search", query: [URLQueryItem(name: "q", value: text)])
    }

    /// `ShopSearchRequest`. The place ids come from the shop's place search (`shop/places/search`).
    struct SearchRequest: Encodable, Equatable, Sendable {
        let fromPlaceId: String?
        let toPlaceId: String?
        /// The travel day, `yyyy-MM-dd`.
        let date: String
        let travellers: [Traveller]
        let currency: String?
        let sort: String?
        let includeSandbox: Bool
        let showWithheld: Bool

        struct Traveller: Encodable, Equatable, Sendable {
            let ref: String
            let type: String?
            let age: Int?
        }
    }

    /// Searches the sellers and returns the merged results. Reads the NDJSON stream line by line; a `results` line carries the
    /// merged offers, a `seller` line one seller's answer (not used here), `cap`, `plan` and `end` carry no offers. A line that
    /// cannot be read is an error, never skipped silently.
    static func search(_ request: SearchRequest) async throws -> [Result] {
        var urlRequest = URLRequest(url: try APITransport.url(base: AppConfig.apiBaseURL, path: "shop/search", query: []))
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/x-ndjson", forHTTPHeaderField: "Accept")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONEncoder().encode(request)
        if let token = await SherlaneTokens.shared.accessToken() {
            urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (bytes, response) = try await URLSession.shared.bytes(for: urlRequest)
        guard let http = response as? HTTPURLResponse else {
            throw ApiProblem(status: 0, code: ApiProblem.networkCode, title: nil)
        }
        guard (200..<300).contains(http.statusCode) else {
            // A refusal carries a ProblemDetails body like every other answer: read it (at most 64 KB) as the client does.
            var body = Data()
            for try await byte in bytes {
                body.append(byte)
                if body.count >= 64 * 1024 { break }
            }
            let problem = ApiProblem.decode(status: http.statusCode, data: body)
            if problem.code == nil, problem.title == nil {
                throw ApiProblem(status: http.statusCode, code: "SHOP_SEARCH_FAILED", title: nil)
            }
            throw problem
        }
        var results: [Result] = []
        for try await line in bytes.lines where !line.isEmpty {
            let data = Data(line.utf8)
            let envelope = try APITransport.decode(Envelope.self, from: data)
            if envelope.type == "results" {
                results += try APITransport.decode(ResultsLine.self, from: data).results
            }
        }
        return results
    }

    /// `POST shop/orders`: a sandbox order for one offer. `travellers` is the travellers' names and dates.
    static func order(offerRef: String, travellers: [OrderTraveller]) async throws -> Order {
        try await SherlaneClient.shared.post("shop/orders", body: OrderCreate(offerRef: offerRef, travellers: travellers))
    }

    /// `GET shop/orders/{id}`: the order's status and, once booked, its reference.
    static func orderStatus(id: Int) async throws -> Order {
        try await SherlaneClient.shared.get("shop/orders/\(id)")
    }

    /// `ShopOrderTravellerRequest`. `type`: TravellerType as a number (Adult 0, Child 1).
    struct OrderTraveller: Encodable, Equatable, Sendable {
        let givenName: String?
        let familyName: String?
        let bornOn: String?
        let type: Int
    }

    /// `ShopOrderResponse`, the fields the screen shows. `status` is `ShopOrderStatus` as a number.
    struct Order: Decodable, Equatable, Sendable {
        let id: Int
        let status: Int
        let offerRef: String?
        let sellerName: String?
        let sandbox: Bool?
        let amount: Decimal?
        let currency: String?
        let bookingReference: String?
        let failureCode: String?

        /// The name of the status (`ShopOrderStatus`), or "Unknown" for a number the phone does not know.
        var statusName: String {
            let names = ["Booking", "Held", "Paying", "Issuing", "Issued", "Cancelling", "Cancelled", "Refunding", "Refunded", "Failed", "Unknown"]
            return names.indices.contains(status) ? names[status] : "Unknown"
        }
    }

    private struct OrderCreate: Encodable {
        let offerRef: String
        let travellers: [OrderTraveller]
    }

    private struct Envelope: Decodable {
        let type: String
    }

    private struct ResultsLine: Decodable {
        let results: [Result]
    }
}

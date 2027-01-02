// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// A route is only a candidate. The service decides if a fare is for sale.
enum RideBeta {
    struct Config: Decodable {
        let scheduled: Bool?
        let paymentsTest: Bool
        let payments: String
        var enabled: Bool { scheduled == true && paymentsTest && payments == "stripe" }
    }
    struct Catalogue: Decodable {
        struct Product: Decodable {
            struct Validity: Decodable {
                struct Service: Decodable { let feed, line: String }
                let service: Service?
            }
            let id, operatorId, `operator`: String
            let validity: Validity
        }
        let products: [Product]
    }
    struct Selection: Encodable, Equatable {
        let operatorId, feed, date, tripId, from, to: String
        let passenger = "adult"
    }
    struct Offer: Decodable {
        struct Trip: Decodable {
            let operatorId, feed, date, tripId, from, to, line: String
            let departure, arrival: Int64
        }
        struct Quote: Decodable { let amount: Int }
        let id, productId: String
        let expiresAt: Int64
        let trip: Trip
        let quote: Quote
    }
    struct Response: Decodable { let offer: Offer }
    struct Booking: Encodable {
        let offerId, locale: String
        let app = true
    }
    struct Fare {
        let offer: Offer
        let seller: String
        let attempt = UUID().uuidString
    }

    static func candidate(_ itinerary: Itinerary) -> Leg? {
        let legs = itinerary.transitLegs
        guard legs.count == 1, let leg = legs.first, ["BUS", "COACH"].contains(leg.mode),
              leg.cancelled != true, leg.tripId != nil, leg.from.stopId != nil, leg.to.stopId != nil else { return nil }
        return leg
    }

    /// The router prefixes timetable IDs with the feed. Keep the service date for runs after midnight.
    static func selection(_ leg: Leg, product: Catalogue.Product) -> Selection? {
        guard let service = product.validity.service, !service.feed.isEmpty,
              let id = leg.tripId, let date = Crowding.tripIdDay(id),
              let start = leg.from.stopId, let end = leg.to.stopId else { return nil }
        let parts = id.split(separator: "_", maxSplits: 2, omittingEmptySubsequences: false)
        let prefix = service.feed + "_"
        guard parts.count == 3, parts[2].hasPrefix(prefix), parts[2].count > prefix.count,
              start.hasPrefix(prefix), end.hasPrefix(prefix), start != end,
              start.count > prefix.count, end.count > prefix.count else { return nil }
        return Selection(operatorId: product.operatorId, feed: service.feed, date: date,
                         tripId: String(parts[2].dropFirst(prefix.count)),
                         from: String(start.dropFirst(prefix.count)), to: String(end.dropFirst(prefix.count)))
    }

    static func matches(_ offer: Offer, _ input: Selection, leg: Leg) -> Bool {
        let trip = offer.trip
        return trip.operatorId == input.operatorId && trip.feed == input.feed && trip.date == input.date
            && trip.tripId == input.tripId && trip.from == input.from && trip.to == input.to
            && trip.departure == Int64((leg.scheduledStartTime.timeIntervalSince1970 * 1000).rounded())
            && trip.arrival == Int64((leg.scheduledEndTime.timeIntervalSince1970 * 1000).rounded())
            && UUID(uuidString: offer.id) != nil && offer.quote.amount > 0
    }

    static func quote(_ leg: Leg, client: AccountClient) async throws -> Fare? {
        guard TicketShop.isTestBuild, try await client.get("/v1/config", as: Config.self).enabled else { return nil }
        let products = try await client.get("/v1/products?sellable=1", as: Catalogue.self).products
        let matches = products.compactMap { selection(leg, product: $0) }
        guard let input = matches.first, matches.allSatisfy({ $0 == input }) else { return nil }
        let offer = try await client.post("/v1/offers", input, as: Response.self).offer
        guard self.matches(offer, input, leg: leg),
              let product = products.first(where: { $0.id == offer.productId && $0.operatorId == input.operatorId }),
              product.validity.service?.line == offer.trip.line, product.validity.service?.feed == input.feed else { return nil }
        return Fare(offer: offer, seller: product.operator)
    }

    static func checkout(_ answer: OrderAnswer, amount: Int) -> URL? {
        guard answer.order.amount == amount, answer.order.currency == "EUR",
              answer.order.id.range(of: "^[A-Z0-9]{4,20}$", options: .regularExpression) != nil,
              answer.payment.kind == "stripe", let url = answer.payment.url,
              url.scheme == "https", url.host == "checkout.stripe.com", url.user == nil,
              url.password == nil, url.port == nil,
              // Stripe names the mode in the session: never a page that takes real money.
              url.path.contains("/cs_test_") else { return nil }
        return url
    }
}

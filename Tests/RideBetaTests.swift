// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

final class RideBetaTests: XCTestCase {
    func testMatchRequiresFeedAndScheduledTimesAcrossMidnight() throws {
        let json = """
        {"mode":"BUS","from":{"name":"A","stopId":"at-bus_A_1","lat":48,"lon":16},
         "to":{"name":"B","stopId":"at-bus_B","lat":48,"lon":16},"duration":600,
         "startTime":"2027-03-02T00:05:00Z","endTime":"2027-03-02T00:15:00Z",
         "scheduledStartTime":"2027-03-02T00:00:00Z","scheduledEndTime":"2027-03-02T00:10:00Z",
         "tripId":"20270301_25:00_at-bus_R_8","realTime":true,
         "legGeometry":{"points":"","precision":6,"length":0}}
        """
        var leg = try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
        let product = RideBeta.Catalogue.Product(id: "p", operatorId: "bus", operator: "Bus",
                                                validity: .init(service: .init(feed: "at-bus", line: "8")))
        let input = try XCTUnwrap(RideBeta.selection(leg, product: product))
        XCTAssertEqual(input, .init(operatorId: "bus", feed: "at-bus", date: "2027-03-01", tripId: "R_8", from: "A_1", to: "B"))
        let dep = Int64(leg.scheduledStartTime.timeIntervalSince1970 * 1000)
        let trip = RideBeta.Offer.Trip(operatorId: "bus", feed: "at-bus", date: input.date, tripId: "R_8", from: "A_1",
                                      to: "B", line: "8", departure: dep, arrival: dep + 600000)
        let offer = RideBeta.Offer(id: UUID().uuidString, productId: "p", expiresAt: dep, trip: trip, quote: .init(amount: 1000))
        XCTAssertTrue(RideBeta.matches(offer, input, leg: leg))
        leg.scheduledStartTime.addTimeInterval(60)
        XCTAssertFalse(RideBeta.matches(offer, input, leg: leg))
        leg = try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.replacingOccurrences(of: "at-bus_A_1", with: "other_A_1").utf8))
        XCTAssertNil(RideBeta.selection(leg, product: product))
    }

    func testOnlyStripeTestAndExactPrice() throws {
        for flag in [true, false, nil] as [Bool?] {
            XCTAssertEqual(RideBeta.Config(scheduled: flag, paymentsTest: true, payments: "stripe").enabled, flag == true)
        }
        XCTAssertFalse(RideBeta.Config(scheduled: true, paymentsTest: false, payments: "stripe").enabled)
        let order = OrderAnswer.Order(id: "O12345", secret: UUID().uuidString, amount: 1000, currency: "EUR")
        for host in ["checkout.stripe.com", "checkout.stripe.com.invalid", "invalid@checkout.stripe.com"] {
            let answer = OrderAnswer(order: order, payment: .init(kind: "stripe", url: URL(string: "https://\(host)/c/pay/cs_test_a1")))
            XCTAssertEqual(RideBeta.checkout(answer, amount: 1000) != nil, host == "checkout.stripe.com")
            XCTAssertNil(RideBeta.checkout(answer, amount: 900))
        }
        let live = OrderAnswer(order: order, payment: .init(kind: "stripe", url: URL(string: "https://checkout.stripe.com/c/pay/cs_live_a1")))
        XCTAssertNil(RideBeta.checkout(live, amount: 1000))
        let data = try AccountClient.makeEncoder().encode(RideBeta.Booking(offerId: UUID().uuidString, locale: "de"))
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(fields.keys), ["offerId", "locale", "app"])
        XCTAssertEqual(fields["app"] as? Bool, true)
    }
}

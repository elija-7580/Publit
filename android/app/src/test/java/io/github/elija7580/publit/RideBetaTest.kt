// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.*
import java.time.Instant
import java.util.UUID
import org.junit.Assert.*
import org.junit.Test

class RideBetaTest {
    @Test fun matchingUsesFeedAndScheduledTimesAcrossMidnight() {
        val departure = Instant.parse("2027-03-02T00:00:00Z")
        val leg = Leg(mode = "BUS", tripId = "20270301_25:00_at-bus_R_8",
            from = Place("A", "at-bus_A_1", lat = 48.0, lon = 16.0),
            to = Place("B", "at-bus_B", lat = 48.0, lon = 16.0),
            startTime = departure.plusSeconds(300), endTime = departure.plusSeconds(900),
            scheduledStartTime = departure, scheduledEndTime = departure.plusSeconds(600))
        val product = RideBeta.Product("p", "bus", "Bus", RideBeta.Validity(RideBeta.Service("at-bus", "8")))
        val input = requireNotNull(RideBeta.selection(leg, product))
        assertEquals(RideBeta.Selection("bus", "at-bus", "2027-03-01", "R_8", "A_1", "B"), input)
        val dep = departure.toEpochMilli()
        val trip = RideBeta.Trip("bus", "at-bus", input.date, "R_8", "A_1", "B", "8", dep, dep + 600000)
        val offer = RideBeta.Offer(UUID.randomUUID().toString(), "p", dep, trip, RideBeta.Quote(1000))
        assertTrue(RideBeta.matches(offer, input, leg))
        assertFalse(RideBeta.matches(offer, input, leg.copy(scheduledStartTime = departure.plusSeconds(60))))
        assertNull(RideBeta.selection(leg.copy(from = leg.from.copy(stopId = "other_A_1")), product))
    }

    @Test fun onlyStripeTestAndExactPrice() {
        assertTrue(RideBeta.Config(true, true, "stripe").enabled)
        assertFalse(RideBeta.Config(true, false, "stripe").enabled)
        assertFalse(RideBeta.Config(false, true, "stripe").enabled)
        val order = OrderInfo("O12345", UUID.randomUUID().toString(), 1000, "EUR")
        listOf("checkout.stripe.com", "checkout.stripe.com.invalid", "invalid@checkout.stripe.com").forEach { host ->
            val answer = OrderAnswer(order, PaymentInfo("stripe", "https://$host/c/pay/cs_test_a1"))
            assertEquals(host == "checkout.stripe.com", RideBeta.checkout(answer, 1000) != null)
            assertNull(RideBeta.checkout(answer, 900))
        }
        val live = OrderAnswer(order, PaymentInfo("stripe", "https://checkout.stripe.com/c/pay/cs_live_a1"))
        assertNull(RideBeta.checkout(live, 1000))
        val payload = PublitAccount.json.encodeToString(RideBeta.Booking.serializer(), RideBeta.Booking(UUID.randomUUID().toString(), "de"))
        assertTrue(payload.contains("\"app\":true"))
    }
}

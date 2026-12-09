// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.Place
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SherlanePricingTest {
    private fun ticket(state: String, amount: Double? = null, asOf: String? = null, channel: String? = null) = PricedTicket(
        nameEn = "Ticket",
        priceState = state,
        amount = amount,
        currency = "EUR",
        priceAsOf = asOf,
        purchaseOptions = channel?.let { listOf(PurchaseOption(channel = it, url = "https://example.test/$it")) } ?: emptyList(),
    )

    @Test
    fun totalsOnlyKeepValidCurrencies() {
        val price = JourneyPrice(
            totals = listOf(PriceTotal("EUR", 2.5), PriceTotal("eur", 1.0), PriceTotal("EURO", 9.0), PriceTotal("HRK", -1.0)),
        )
        val summary = PriceSummary.of(price)
        assertEquals(listOf(PriceTotal("EUR", 2.5)), summary.totals)
    }

    @Test
    fun failedLookupsAreCountedApartFromUnknownPrices() {
        val price = JourneyPrice(
            tickets = listOf(ticket(TicketPriceState.LOOKUP_FAILED), ticket(TicketPriceState.PRICE_UNKNOWN)),
            unknownPriceCount = 2,
        )
        val summary = PriceSummary.of(price)
        assertEquals(1, summary.failedCount)
        assertEquals(1, summary.unknownCount)
        assertFalse(summary.isComplete)
    }

    @Test
    fun completeOnlyWhenEveryTicketIsPriced() {
        val price = JourneyPrice(tickets = listOf(ticket(TicketPriceState.PRICED, 1.5, "2026-12-01")), totals = listOf(PriceTotal("EUR", 1.5)))
        val summary = PriceSummary.of(price)
        assertTrue(summary.isComplete)
        assertEquals(0, summary.unknownCount)
    }

    @Test
    fun asOfIsTheOldestPricedDay() {
        val price = JourneyPrice(
            tickets = listOf(ticket(TicketPriceState.PRICED, 1.0, "2026-11-02"), ticket(TicketPriceState.PRICED, 2.0, "2026-12-03")),
        )
        assertEquals("2026-11-02", PriceSummary.of(price).asOf)
        assertNull(PriceSummary.of(JourneyPrice()).asOf)
    }

    @Test
    fun buyOptionsAreDistinct() {
        val price = JourneyPrice(tickets = listOf(ticket(TicketPriceState.PRICED, 1.0, channel = "web"), ticket(TicketPriceState.PRICED, 1.0, channel = "web")))
        assertEquals(1, PriceSummary.of(price).buyOptions.size)
    }

    @Test
    fun legConvertsFromPublitLeg() {
        val leg = Leg(
            mode = "BUS",
            from = Place(name = "A", lat = 45.8, lon = 15.9, stopId = "gt-st-1", tz = "Europe/Zagreb"),
            to = Place(name = "B", lat = 45.9, lon = 16.0, stopId = "gt-st-2", tz = "Europe/Zagreb"),
            startTime = Instant.parse("2026-12-07T09:00:00Z"),
            endTime = Instant.parse("2026-12-07T09:30:00Z"),
        )
        val route = RouteLegs.fromLeg(leg)
        assertEquals("BUS", route.mode)
        assertEquals("2026-12-07T09:00:00Z", route.startTime)
        assertEquals("Europe/Zagreb", route.fromTimeZone)
        assertEquals("gt-st-2", route.toStopId)
    }

    @Test
    fun mapLegsParseOrRefuse() {
        val ok = """[{"mode":"BUS","isTransit":true,"startTime":"2026-12-07T09:00:00Z","endTime":"2026-12-07T09:30:00Z","fromLat":45.8,"fromLon":15.9,"toLat":45.9,"toLon":16.0,"fromName":"A","toName":"B"}]"""
        assertEquals(1, RouteLegs.fromJson(ok)?.size)
        assertNull(RouteLegs.fromJson("not json"))
        assertNull(RouteLegs.fromJson("[]"))
    }
}

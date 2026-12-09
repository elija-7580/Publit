// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import io.github.elija7580.publit.data.SherlaneClient
import kotlinx.serialization.Serializable

/** The ticket price states the server gives (`TicketPriceStates` in SherlaneShared). */
object TicketPriceState {
    const val PRICED = "Priced"
    const val FREE = "Free"
    const val PRICE_UNKNOWN = "PriceUnknown"
    /** A live lookup failed outright. Never a substitute price: the screen says so and offers Retry. */
    const val LOOKUP_FAILED = "LookupFailed"
}

@Serializable
data class PriceJourneyRequest(val legs: List<RouteLeg>)

@Serializable
data class PriceTotal(val currency: String = "", val amount: Double = 0.0)

@Serializable
data class PurchaseOption(val channel: String = "", val noteEn: String? = null, val url: String? = null)

@Serializable
data class PricedLeg(val index: Int = 0, val state: String = "", val ticketIndex: Int? = null)

@Serializable
data class PricedTicket(
    val index: Int = 0,
    val productId: Int = 0,
    val nameHr: String = "",
    val nameEn: String = "",
    val schemeName: String = "",
    val operatorLabel: String? = null,
    val legIndexes: List<Int> = emptyList(),
    val priceState: String = "",
    val amount: Double? = null,
    val currency: String = "",
    /** The day the price was last checked, `yyyy-MM-dd` in Zagreb time (the server's rule). */
    val priceAsOf: String? = null,
    val isStale: Boolean = false,
    val purchaseOptions: List<PurchaseOption> = emptyList(),
    val isLivePrice: Boolean = false,
    val priceNoteEn: String? = null,
    val unknownReason: String? = null,
    val lookupError: String? = null,
    val seller: String? = null,
)

/** A route's `fares/price` answer (`JourneyPriceResponse`). Only the fields the app shows are read. */
@Serializable
data class JourneyPrice(
    val legs: List<PricedLeg> = emptyList(),
    val tickets: List<PricedTicket> = emptyList(),
    val totals: List<PriceTotal> = emptyList(),
    val unknownPriceCount: Int = 0,
    val pricedAt: String? = null,
    val liveLimitedUntilUtc: String? = null,
)

/**
 * What the trip screen shows for one priced route. The totals are the server's, filtered to valid currencies; a total
 * is complete only when every ticket has a known price. Pure: no Android types.
 */
data class PriceSummary(
    val totals: List<PriceTotal>,
    val tickets: List<PricedTicket>,
    /** Tickets with no known price (not counting failed lookups, which have their own count). */
    val unknownCount: Int,
    /** Tickets whose live lookup failed. They are not in the total and are never guessed. */
    val failedCount: Int,
    /** The latest "as of" day among the tickets, or null when none has one. */
    val asOf: String?,
    /** How to buy, the distinct purchase options of the tickets. */
    val buyOptions: List<PurchaseOption>,
) {
    /** True when the totals cover every ticket of the route. */
    val isComplete: Boolean get() = unknownCount == 0 && failedCount == 0

    companion object {
        private val currencyCode = Regex("[A-Z]{3}")

        fun of(price: JourneyPrice): PriceSummary {
            val failed = price.tickets.count { it.priceState == TicketPriceState.LOOKUP_FAILED }
            // The server counts unknown prices with the failed ones in it, as the map's parser does.
            val unknown = maxOf(0, price.unknownPriceCount - failed)
            val totals = price.totals.filter { it.currency.matches(currencyCode) && it.amount.isFinite() && it.amount >= 0.0 }
            val asOf = price.tickets.mapNotNull { if (it.amount == null) null else it.priceAsOf }.minOrNull() // the oldest price, as iOS
            val buy = price.tickets.flatMap { it.purchaseOptions }.distinctBy { it.channel to it.url }
            return PriceSummary(totals, price.tickets, unknown, failed, asOf, buy)
        }
    }
}

/**
 * Prices a route's legs with `POST fares/price`. Anonymous on the server, rate-limited there. A failure throws (an
 * [io.github.elija7580.publit.data.ApiProblem] or an IOException); nothing is priced from another source.
 */
object SherlanePricing {
    /** The server's batch limit (`FarePricingManager.MaxJourneys`). */
    const val MAX_ROUTES = 10

    suspend fun price(legs: List<RouteLeg>): JourneyPrice =
        SherlaneClient.post<PriceJourneyRequest, JourneyPrice>("fares/price", PriceJourneyRequest(legs))

    /**
     * Prices up to [MAX_ROUTES] routes in one call, in order: `fares/price-many`, or `shop/price-routes` for a signed-in rider
     * (the same answers, with the shop's live seller prices while the server has them on), as the map handoff of a3ccb62 did.
     * An answer whose count does not match the request is a failure (thrown), never matched up by guess.
     */
    suspend fun priceMany(routes: List<List<RouteLeg>>, signedIn: Boolean): List<JourneyPrice> {
        require(routes.size in 1..MAX_ROUTES) { "1 to $MAX_ROUTES routes per call" }
        val path = if (signedIn) "shop/price-routes" else "fares/price-many"
        val answer = SherlaneClient.post<PriceJourneysRequest, List<JourneyPrice>>(path, PriceJourneysRequest(routes.map { PriceJourneyRequest(it) }))
        if (answer.size != routes.size) throw IllegalStateException("price-many answered ${answer.size} of ${routes.size} routes")
        return answer
    }
}

/** `PriceJourneysRequest`: several routes in one call. */
@Serializable
data class PriceJourneysRequest(val journeys: List<PriceJourneyRequest>)

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import kotlinx.serialization.Serializable
import java.net.URI
import java.util.UUID

/** Match feed-scoped IDs and service day, never a station name or a live delay. */
object RideBeta {
    @Serializable data class Config(val scheduled: Boolean = false, val paymentsTest: Boolean, val payments: String) {
        val enabled get() = scheduled && paymentsTest && payments == "stripe"
    }
    @Serializable data class Service(val feed: String, val line: String)
    @Serializable data class Validity(val service: Service? = null)
    @Serializable data class Product(val id: String, val operatorId: String, val operator: String, val validity: Validity)
    @Serializable data class Catalogue(val products: List<Product>)
    @Serializable data class Selection(val operatorId: String, val feed: String, val date: String, val tripId: String,
                                       val from: String, val to: String, val passenger: String = "adult")
    @Serializable data class Trip(val operatorId: String, val feed: String, val date: String, val tripId: String,
                                  val from: String, val to: String, val line: String, val departure: Long, val arrival: Long)
    @Serializable data class Quote(val amount: Int)
    @Serializable data class Offer(val id: String, val productId: String, val expiresAt: Long, val trip: Trip, val quote: Quote)
    @Serializable data class Response(val offer: Offer)
    @Serializable data class Booking(val offerId: String, val locale: String, val app: Boolean = true)
    data class Fare(val offer: Offer, val seller: String, val attempt: String = UUID.randomUUID().toString())

    fun candidate(itinerary: Itinerary): Leg? = itinerary.legs.singleOrNull { it.isTransit }?.takeIf {
        it.mode in listOf("BUS", "COACH") && it.cancelled != true && it.tripId != null &&
            it.from.stopId != null && it.to.stopId != null
    }

    fun selection(leg: Leg, product: Product): Selection? {
        val feed = product.validity.service?.feed?.takeIf { it.isNotBlank() } ?: return null
        val id = leg.tripId ?: return null
        val date = Crowding.tripIdDay(id) ?: return null
        val prefix = feed + "_"
        fun local(value: String?) = value?.takeIf { it.startsWith(prefix) && it.length > prefix.length }?.drop(prefix.length)
        val trip = local(id.split('_', limit = 3).getOrNull(2)) ?: return null
        val from = local(leg.from.stopId) ?: return null
        val to = local(leg.to.stopId) ?: return null
        if (from == to) return null
        return Selection(product.operatorId, feed, date, trip, from, to)
    }

    fun matches(offer: Offer, input: Selection, leg: Leg): Boolean = with(offer.trip) {
        operatorId == input.operatorId && feed == input.feed && date == input.date && tripId == input.tripId &&
            from == input.from && to == input.to && departure == leg.scheduledStartTime?.toEpochMilli() &&
            arrival == leg.scheduledEndTime?.toEpochMilli() && offer.quote.amount > 0 &&
            runCatching { UUID.fromString(offer.id).toString().equals(offer.id, true) }.getOrDefault(false)
    }

    fun quote(leg: Leg, client: AccountClient): Fare? {
        if (!client.get("/v1/config", Config.serializer()).enabled) return null
        val products = client.get("/v1/products?sellable=1", Catalogue.serializer()).products
        val input = products.mapNotNull { selection(leg, it) }.distinct().singleOrNull() ?: return null
        val offer = client.post("/v1/offers", input, Selection.serializer(), Response.serializer()).offer
        val product = products.singleOrNull { it.id == offer.productId && it.operatorId == input.operatorId } ?: return null
        if (!matches(offer, input, leg) || product.validity.service != Service(input.feed, offer.trip.line)) return null
        return Fare(offer, product.operator)
    }

    fun checkout(answer: OrderAnswer, amount: Int): String? {
        val url = answer.payment.url ?: return null
        val uri = runCatching { URI(url) }.getOrNull() ?: return null
        return url.takeIf {
            answer.order.amount == amount && answer.order.currency == "EUR" && answer.order.id.matches(Regex("[A-Z0-9]{4,20}")) &&
                answer.payment.kind == "stripe" && uri.scheme == "https" && uri.host == "checkout.stripe.com" &&
                uri.userInfo == null && uri.port == -1 &&
                // Stripe names the mode in the session: never a page that takes real money.
                uri.path.orEmpty().contains("/cs_test_")
        }
    }
}

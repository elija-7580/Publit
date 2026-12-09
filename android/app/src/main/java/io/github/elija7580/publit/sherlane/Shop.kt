// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import io.github.elija7580.publit.data.AppConfig
import io.github.elija7580.publit.data.SherlaneClient
import io.github.elija7580.publit.data.SherlaneAuth
import io.github.elija7580.publit.data.apiCall
import io.github.elija7580.publit.data.apiJson
import io.github.elija7580.publit.data.decodeJson
import io.github.elija7580.publit.data.encodeJson
import io.github.elija7580.publit.data.retryOnceAfter401
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import java.util.UUID

/** `ShopStatusResponse`: the shop's switches. The app shows the shop only while [enabled]. */
@Serializable
data class ShopStatus(val enabled: Boolean = false, val buyingEnabled: Boolean = false, val livePricesEnabled: Boolean = false)

/** A place for the shop's search (`shop/places/search`). */
@Serializable
data class ShopPlaceItem(val globalId: String = "", val name: String = "", val level: String = "", val countryIso: String = "", val parentName: String? = null)

@Serializable
data class ShopMoney(val amount: Double = 0.0, val currency: String = "", val note: String? = null)

/** One offer of a search result (`ShopOffer`). The [offerRef] is what a booking names; the seller's own ids never reach the app. */
@Serializable
data class ShopOfferDto(
    val offerRef: String = "",
    val sellerName: String = "",
    val sandbox: Boolean = false,
    val official: Boolean = false,
    val price: ShopMoney? = null,
    val priceProblem: String? = null,
    val carrierName: String? = null,
    val departure: String? = null,
    val arrival: String? = null,
    val durationMinutes: Int? = null,
    val refundable: Boolean? = null,
)

@Serializable
data class ShopResultDto(val offer: ShopOfferDto = ShopOfferDto())

@Serializable
data class ShopTravellerRequest(val ref: String, val type: String = "Adult")

@Serializable
data class ShopSearchRequest(
    val fromPlaceId: String,
    val toPlaceId: String,
    val date: String,
    val travellers: List<ShopTravellerRequest>,
)

/** A traveller of a booking (`ShopOrderTravellerRequest`). `Type` travels as its number: 0 is an adult. */
@Serializable
data class ShopTravellerOrder(val givenName: String, val familyName: String, val type: Int = 0)

@Serializable
data class ShopOrderCreate(val offerRef: String, val travellers: List<ShopTravellerOrder>)

@Serializable
data class ShopDocumentDto(val id: Int = 0, val type: String = "", val downloadPath: String? = null, val barcodeData: String? = null)

/** `ShopOrderResponse`. [status] travels as its number (`ShopOrderStatus`). */
@Serializable
data class ShopOrderDto(
    val id: Int = 0,
    val status: Int = 0,
    val offerRef: String = "",
    val sellerName: String = "",
    val sandbox: Boolean = false,
    val amount: Double? = null,
    val currency: String? = null,
    val bookingReference: String? = null,
    val conditions: String? = null,
    val failureCode: String? = null,
    val documents: List<ShopDocumentDto> = emptyList(),
)

/** The words for an order's status number. Only the states the app names; any other is "in progress". */
object ShopOrderStates {
    const val BOOKING = 0
    const val ISSUED = 4
    const val CANCELLED = 6

    fun label(status: Int): String = when (status) {
        BOOKING -> "Booking"
        ISSUED -> "Issued"
        CANCELLED -> "Cancelled"
        else -> "In progress"
    }
}

/**
 * The shop, from the business API: the switches, place search, the search (`shop/search` answers NDJSON; each `results`
 * line gives the merged offers), and a sandbox booking (`shop/orders`, with an `Idempotency-Key` per tap). Shop calls need
 * a signed-in account, except the switches and the places.
 */
object SherlaneShop {
    suspend fun status(): ShopStatus = SherlaneClient.get<ShopStatus>("shop/status")

    suspend fun places(query: String): List<ShopPlaceItem> =
        SherlaneClient.get<List<ShopPlaceItem>>("shop/places/search", mapOf("q" to query.trim()))

    /** The merged offers of a search for one traveller on [date] (`yyyy-MM-dd`). Lines of other kinds are skipped. */
    suspend fun search(fromPlaceId: String, toPlaceId: String, date: String): List<ShopOfferDto> {
        val body = encodeJson(ShopSearchRequest(fromPlaceId, toPlaceId, date, listOf(ShopTravellerRequest(ref = "1"))))
        val bytes = authed("POST", "shop/search", emptyMap(), body)
        return parseResults(bytes.decodeToString())
    }

    /** Books an offer for one adult. The idempotency key makes a repeated tap book once. */
    suspend fun book(offerRef: String, givenName: String, familyName: String): ShopOrderDto {
        val body = encodeJson(ShopOrderCreate(offerRef, listOf(ShopTravellerOrder(givenName.trim(), familyName.trim()))))
        val bytes = authed("POST", "shop/orders", mapOf("Idempotency-Key" to UUID.randomUUID().toString()), body)
        return decodeJson(bytes)
    }

    suspend fun order(id: Int): ShopOrderDto = SherlaneClient.get<ShopOrderDto>("shop/orders/$id")

    /** The offers of the `results` lines of an NDJSON answer. Pure: a line that is not JSON or not a results line is skipped. */
    fun parseResults(ndjson: String): List<ShopOfferDto> {
        val out = ArrayList<ShopOfferDto>()
        for (line in ndjson.lineSequence()) {
            if (line.isBlank()) continue
            val obj = runCatching { apiJson.parseToJsonElement(line) as? JsonObject }.getOrNull() ?: continue
            val type = (obj["type"] as? JsonPrimitive)?.contentOrNull
            if (type != "results") continue
            val results = obj["results"] as? JsonArray ?: continue
            val decoded = runCatching { apiJson.decodeFromJsonElement(ListSerializer(ShopResultDto.serializer()), results) }.getOrNull() ?: continue
            decoded.forEach { out += it.offer }
        }
        return out
    }

    private suspend fun authed(method: String, path: String, headers: Map<String, String>, body: String?): ByteArray =
        retryOnceAfter401(
            token = { SherlaneAuth.accessTokenOrNull() },
            refresh = { rejected -> SherlaneAuth.refreshAfterRejection(rejected) },
            call = { token ->
                val all = if (token == null) headers else headers + ("Authorization" to "Bearer $token")
                apiCall(AppConfig.apiBaseUrl, method, path, emptyMap(), all, body)
            },
        )
}

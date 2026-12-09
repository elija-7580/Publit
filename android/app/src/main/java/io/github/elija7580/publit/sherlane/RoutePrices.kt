// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.util.Log
import androidx.compose.runtime.mutableStateMapOf
import io.github.elija7580.publit.data.AuthState
import io.github.elija7580.publit.data.Fares
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.SherlaneAuth
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** A route row's price from Sherlane: the complete total, or why there is none (never an estimate in its place). */
sealed class RowPrice {
    /** Every ticket of the route has a known price: "€1.20" (several currencies joined with " + "). */
    data class Total(val text: String) : RowPrice()
    /** Some ticket's price is unknown or its lookup failed: no total is shown. */
    object Incomplete : RowPrice()
    /** The call failed: nothing is said on the row (the route's own page says why, with Try again). */
    object Failed : RowPrice()
}

/**
 * The prices of the planned routes' rows (owner, 2026-12-09; a3ccb62 priced the map's results the same way): the routes on screen are
 * collected for a moment and priced ten at a time with `fares/price-many`, or `shop/price-routes` for a signed-in rider while the
 * server has the shop's live prices on (`shop/status`). Answers are kept per route for the app's run.
 */
object RoutePrices {
    private const val TAG = "RoutePrices"
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val pending = LinkedHashMap<String, List<RouteLeg>>()
    private var batch: Job? = null
    @Volatile private var liveFor: String? = null

    /** Route key → its price. Read by the rows; written on the main thread. */
    val prices = mutableStateMapOf<String, RowPrice>()

    /** One route's key: its rides by line, stop and time (the same route planned twice is priced once). */
    fun key(it: Itinerary): String =
        it.legs.joinToString("|") { l -> "${l.startTime.epochSecond}/${l.lineName}/${l.from.name}/${l.to.name}" }

    /** Asks for the route's price; a route already priced or waiting is not asked again. Main thread. */
    fun want(it: Itinerary) {
        if (it.transitLegs.isEmpty()) return
        val k = key(it)
        if (prices.containsKey(k) || pending.containsKey(k)) return
        pending[k] = RouteLegs.fromLegs(it.legs).take(RouteLegs.MAX_LEGS)
        if (batch?.isActive != true) batch = scope.launch {
            delay(300)
            while (pending.isNotEmpty()) {
                val part = pending.entries.take(SherlanePricing.MAX_ROUTES).map { e -> e.key to e.value }
                part.forEach { (key, _) -> pending.remove(key) }
                val answers = try {
                    SherlanePricing.priceMany(part.map { p -> p.second }, useShop())
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    Log.w(TAG, "routes not priced: ${e.javaClass.simpleName}")
                    null
                }
                part.forEachIndexed { i, (key, _) -> prices[key] = answers?.getOrNull(i)?.let(::rowPrice) ?: RowPrice.Failed }
            }
        }
    }

    /** Signed in and the shop's live prices on (read once per account; a failed read prices without the shop). */
    private suspend fun useShop(): Boolean {
        val auth = SherlaneAuth.state.value as? AuthState.SignedIn ?: return false
        val who = auth.email.orEmpty()
        if (liveFor == who) return true
        val on = try { SherlaneShop.status().let { it.enabled && it.livePricesEnabled } } catch (e: CancellationException) { throw e } catch (e: Exception) { false }
        if (on) liveFor = who
        return on
    }

    internal fun rowPrice(price: JourneyPrice): RowPrice {
        val s = PriceSummary.of(price)
        if (!s.isComplete || s.totals.isEmpty()) return RowPrice.Incomplete
        return RowPrice.Total(s.totals.joinToString(" + ") { Fares.format(it.amount, it.currency) })
    }
}

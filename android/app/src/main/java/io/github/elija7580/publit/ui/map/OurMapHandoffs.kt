// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui.map

import android.util.Log
import io.github.elija7580.publit.data.SherlaneClient
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject

private const val TAG = "OurMapHandoffs"

/**
 * The planner's route prices for a `/__gtapp/prices` handoff, as the script the screen runs in the page.
 * A signed-in rider's routes go to `shop/price-routes` (live seller prices where the server has them), a guest's to
 * `fares/price-many`. Either failing gives every card `failed`, so the page offers Retry; nothing is substituted.
 */
suspend fun pricesScript(req: String, keys: List<Int>, itineraries: JsonArray, signedIn: Boolean): String {
    val path = if (signedIn) "shop/price-routes" else "fares/price-many"
    val items: List<JsonObject> = try {
        val replies: List<JourneyPricePart> = withContext(Dispatchers.IO) {
            SherlaneClient.post<JsonArray, List<JourneyPricePart>>(path, itineraries)
        }
        if (replies.size != keys.size) {
            Log.w(TAG, "prices answer has ${replies.size} routes for ${keys.size} asked")
            keys.map { OurMapHandoffParser.failedItem(it) }
        } else {
            keys.zip(replies) { key, reply -> OurMapHandoffParser.summarize(key, reply) }
        }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        Log.w(TAG, "prices not checked: ${e.javaClass.simpleName}")
        keys.map { OurMapHandoffParser.failedItem(it) }
    }
    return OurMapHandoffParser.answerScript(req, items)
}

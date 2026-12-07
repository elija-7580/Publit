// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.util.Log
import io.github.elija7580.publit.data.FavoritesStore
import io.github.elija7580.publit.data.SavedPlace
import io.github.elija7580.publit.data.TransitGraphClient
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable

private const val TAG = "GuestFavourites"

/** `StationResponse` from the map (`GET stations/{id}`): the fields a saved stop needs. */
@Serializable
data class StationDetail(
    val id: Int = 0,
    val onestopId: String = "",
    val name: String = "",
    val latitude: Double = 0.0,
    val longitude: Double = 0.0,
)

/**
 * The star for a rider who is not signed in: the stop is saved in the app's own favourites (on this phone). Its
 * coordinates come from the map's `GET stations/{id}` when it is added; a removal needs none.
 */
object GuestFavourites {
    suspend fun station(stationId: Int): StationDetail = TransitGraphClient.get<StationDetail>("stations/$stationId")

    /** Adds the stop, or removes it when it is already saved. A failed lookup saves nothing. */
    suspend fun toggle(favorites: FavoritesStore, stationId: Int, onestopId: String, name: String) {
        val existing = favorites.state.value.items.firstOrNull { it.id == onestopId || it.stopId == onestopId }
        if (existing != null) {
            favorites.toggle(existing)
            return
        }
        val station = station(stationId)
        favorites.toggle(
            SavedPlace(
                id = onestopId,
                name = station.name.ifBlank { name },
                subtitle = null,
                lat = station.latitude,
                lon = station.longitude,
                stopId = onestopId,
            ),
        )
    }

    /** The star's callback: runs [toggle] on the caller's scope and logs a failure. */
    fun launchToggle(scope: kotlinx.coroutines.CoroutineScope, favorites: FavoritesStore, stationId: Int, onestopId: String, name: String) {
        scope.launch {
            try {
                toggle(favorites, stationId, onestopId, name)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "guest favourite not saved: ${e.javaClass.simpleName}")
            }
        }
    }
}

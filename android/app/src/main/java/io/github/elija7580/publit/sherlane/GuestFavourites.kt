// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.util.Log
import io.github.elija7580.publit.data.FavoritesStore
import io.github.elija7580.publit.data.SavedPlace
import io.github.elija7580.publit.data.TransitGraphClient
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable

private const val TAG = "GuestFavourites"

/** `StationResponse` from the map (`GET stations/{id}`): the fields a saved stop needs. */
@Serializable
data class StationDetail(
    val id: Int = 0,
    val globalId: String = "",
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
    /**
     * The map's `flagged=` ids for the stops saved on this phone: each stop's own id (the map's OnestopId, which the star
     * saves) and its permanent id. Ids that name no station on the map flag nothing.
     */
    fun flaggedIds(stops: List<SavedPlace>): List<String> =
        stops.flatMap { listOfNotNull(it.id, it.stopId) }.filter { it.isNotBlank() }.distinct()

    suspend fun station(stationId: Int): StationDetail = TransitGraphClient.get<StationDetail>("stations/$stationId")

    /** The stop the star names on this phone: saved by the star (its OnestopId) or elsewhere with that id as its stop. */
    fun saved(items: List<SavedPlace>, onestopId: String): SavedPlace? =
        items.firstOrNull { it.id == onestopId || it.stopId == onestopId }

    /** The stop to save for the star, with its name and place from the map. Throws when the map cannot be read. */
    suspend fun place(stationId: Int, onestopId: String, name: String): SavedPlace {
        val station = station(stationId)
        return SavedPlace(
            id = onestopId,
            name = station.name.ifBlank { name },
            subtitle = null,
            lat = station.latitude,
            lon = station.longitude,
            // Home reads the stop by its permanent id (`gt-…`); the OnestopId stays the item's id, so the
            // map's star finds it again.
            stopId = station.globalId.ifBlank { onestopId },
        )
    }

    /**
     * The star when signed out: [starred] is what the page now shows. Unstarred, the stop leaves this phone's list;
     * starred, it is saved with its place from the map. A failed lookup saves nothing and is thrown.
     */
    suspend fun star(favorites: FavoritesStore, stationId: Int, onestopId: String, name: String, starred: Boolean) {
        val local = saved(favorites.state.value.items, onestopId)
        if (!starred) {
            if (local != null) favorites.toggle(local)
            return
        }
        if (local == null) favorites.toggle(place(stationId, onestopId, name))
    }

    /**
     * The signed-in rider's favourite stops (`favouritestops`) that are not on this phone yet are added to its list, so
     * Home shows their departures and alerts. A stop that cannot be read is left for the next time.
     */
    suspend fun addFromAccount(favorites: FavoritesStore, account: List<FavouriteStopDto>) {
        for (fav in account) {
            if (fav.kind == "Dock" || fav.stationId <= 0) continue
            val saved = favorites.state.value.items.any { it.id == fav.stationOnestopId || it.stopId == fav.stationOnestopId }
            if (saved) continue
            try {
                val station = station(fav.stationId)
                favorites.toggle(SavedPlace(id = fav.stationOnestopId, name = station.name.ifBlank { fav.name }, subtitle = null,
                    lat = station.latitude, lon = station.longitude, stopId = station.globalId.ifBlank { fav.stationOnestopId }))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "account favourite not added: ${e.javaClass.simpleName}")
            }
        }
    }
}

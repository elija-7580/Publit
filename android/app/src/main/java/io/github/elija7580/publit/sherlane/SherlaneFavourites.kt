// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import io.github.elija7580.publit.data.FavoritesStore
import io.github.elija7580.publit.data.SherlaneClient
import kotlinx.serialization.Serializable

/** `CreateFavouriteStopRequest`. [kind] is `Stop` or `Dock`: the server's enum travels as its name. */
@Serializable
data class CreateFavouriteStop(val stationOnestopId: String, val stationId: Int, val name: String, val kind: String = "Stop")

/** `FavouriteStopResponse`. */
@Serializable
data class FavouriteStopDto(
    val id: Int = 0,
    val stationOnestopId: String = "",
    val stationId: Int = 0,
    val name: String = "",
    val createdAt: String = "",
    val kind: String = "Stop",
)

/** The signed-in rider's favourite stops (`favouritestops`). Guests keep none on the server. */
object SherlaneFavourites {
    suspend fun list(): List<FavouriteStopDto> = SherlaneClient.get<List<FavouriteStopDto>>("favouritestops")

    /**
     * The map's star when signed in: [starred] is what the page now shows. Unstarred, the stop leaves the account and
     * this phone; starred, it joins both (a bike dock only the account). The map is read before anything is written, so a
     * failed lookup changes nothing; a failure is thrown.
     */
    suspend fun star(favorites: FavoritesStore, stationId: Int, onestopId: String, name: String, isDock: Boolean, starred: Boolean) {
        val local = GuestFavourites.saved(favorites.state.value.items, onestopId)
        if (!starred) {
            list().firstOrNull { it.stationOnestopId == onestopId }?.let { SherlaneClient.delete<Unit>("favouritestops/${it.id}") }
            if (local != null) favorites.toggle(local)
            return
        }
        val place = if (!isDock && local == null) GuestFavourites.place(stationId, onestopId, name) else null
        if (list().none { it.stationOnestopId == onestopId }) {
            SherlaneClient.post<CreateFavouriteStop, FavouriteStopDto>(
                "favouritestops",
                CreateFavouriteStop(stationOnestopId = onestopId, stationId = stationId, name = name, kind = if (isDock) "Dock" else "Stop"),
            )
        }
        if (place != null) favorites.toggle(place)
    }
}

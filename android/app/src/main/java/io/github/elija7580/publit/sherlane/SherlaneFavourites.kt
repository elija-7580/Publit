// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.util.Log
import io.github.elija7580.publit.data.SherlaneClient
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable

private const val TAG = "SherlaneFavourites"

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
     * The star on the map: removes the stop when it is a favourite, else adds it. Returns true when the stop is a
     * favourite afterwards.
     */
    suspend fun toggle(stationId: Int, onestopId: String, name: String, isDock: Boolean): Boolean {
        val existing = list().firstOrNull { it.stationOnestopId == onestopId }
        if (existing != null) {
            SherlaneClient.delete<Unit>("favouritestops/${existing.id}")
            return false
        }
        val kind = if (isDock) "Dock" else "Stop"
        SherlaneClient.post<CreateFavouriteStop, FavouriteStopDto>(
            "favouritestops",
            CreateFavouriteStop(stationOnestopId = onestopId, stationId = stationId, name = name, kind = kind),
        )
        return true
    }

    /** The map's star from the UI: runs [toggle] in [scope]. A failure is logged; the star shows the last saved state. */
    fun launchToggle(scope: CoroutineScope, stationId: Int, onestopId: String, name: String, isDock: Boolean) {
        scope.launch {
            try {
                toggle(stationId, onestopId, name, isDock)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "favourite stop not saved: ${e.javaClass.simpleName}")
            }
        }
    }
}

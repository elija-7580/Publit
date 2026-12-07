// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.content.Context
import io.github.elija7580.publit.data.FavoritesStore
import io.github.elija7580.publit.data.TripStore

/**
 * The ids the app keeps across the P8 update. An id is kept when it is all digits (a map station id, as a string), starts
 * with `gt-` or `sl-` (a permanent GlobalId), or starts with `veh:` (a live vehicle's trip id). Any other id is one of
 * Publit's old Transitous ids and is dropped. Nothing is judged by a colon.
 */
object TransitousIds {
    fun isKept(id: String): Boolean =
        id.isNotEmpty() && (id.all { it in '0'..'9' } || id.startsWith("gt-") || id.startsWith("sl-") || id.startsWith("veh:"))

    /** True when an id is present and must be dropped. A null or blank id is not a Transitous id and is never dropped. */
    fun isDropped(id: String?): Boolean = !id.isNullOrBlank() && !isKept(id)

    fun anyDropped(ids: List<String?>): Boolean = ids.any { isDropped(it) }
}

/**
 * P8: saved stops, places and trips with Transitous ids are not migrated. They are dropped once, on the first start of this
 * build, and the rider sees a one-line notice. Nothing is sent to our APIs for them.
 */
object TransitousMigration {
    const val NOTICE_TEXT = "Saved stops and trips from before the update could not be kept"
    private const val PREFS = "publit-p8"
    private const val DONE_KEY = "migrated"
    private const val NOTICE_KEY = "noticePending"

    /**
     * Runs the migration once. Returns the number of saved items dropped (trips and places). A fresh install has nothing to
     * drop and shows no notice.
     */
    fun runOnce(context: Context, trips: TripStore, favorites: FavoritesStore): Int {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (prefs.getBoolean(DONE_KEY, false)) return 0
        val droppedTrips = trips.state.value.trips.filter { trip ->
            TransitousIds.anyDropped(trip.itinerary.legs.flatMap { listOf(it.tripId, it.from.stopId, it.to.stopId) })
        }
        droppedTrips.forEach { trips.remove(it.id) }
        val droppedPlaces = favorites.state.value.items.filter { TransitousIds.anyDropped(listOf(it.id, it.stopId)) }
        // FavoritesStore has no remove for a place: toggling a saved place takes it out.
        droppedPlaces.forEach { favorites.toggle(it) }
        val dropped = droppedTrips.size + droppedPlaces.size
        prefs.edit()
            .putBoolean(DONE_KEY, true)
            .putBoolean(NOTICE_KEY, dropped > 0)
            .apply()
        return dropped
    }

    /** True until the notice has been shown once. */
    fun noticePending(context: Context): Boolean =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(NOTICE_KEY, false)

    fun noticeShown(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(NOTICE_KEY, false).apply()
    }
}

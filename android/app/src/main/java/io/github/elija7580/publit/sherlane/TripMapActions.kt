// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.SavedTrip
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter

/** What the map page is asked for from a saved trip: "See on map" (its own route) or "Show alternatives" (a new plan). */
data class TripMapRequest(val fragment: String?, val plan: PlanRequest)

/** The map inputs of a trip. Pure. */
object TripMapRequests {
    private val WALL: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss")

    /**
     * "See on map": the trip's legs as the fragment, planat as its departure on the origin's wall clock (no offset, as the map
     * reads it), and planpick with the transit trips to select. Null when the trip has no legs.
     */
    fun seeOnMap(trip: SavedTrip): TripMapRequest? {
        val legs = RouteLegs.fromLegs(trip.itinerary.legs)
        if (legs.isEmpty()) return null
        val first = trip.itinerary.legs.first()
        val at = wallTime(trip.itinerary, first.from.tz)
        val picks = trip.itinerary.legs.filter { it.isTransit }.mapNotNull { it.tripId }
        return TripMapRequest(SavedTripFragment.build(legs), PlanRequest(at = at, picks = picks))
    }

    /** "Show alternatives": a plan from the trip's first stop to its last, as the map's planfrom and planto. Null without legs. */
    fun alternatives(trip: SavedTrip): TripMapRequest? {
        val first = trip.itinerary.legs.firstOrNull() ?: return null
        val last = trip.itinerary.legs.last()
        return TripMapRequest(
            fragment = null,
            plan = PlanRequest(
                from = PlanPoint(first.from.lat, first.from.lon, first.from.name),
                to = PlanPoint(last.to.lat, last.to.lon, last.to.name),
            ),
        )
    }

    private fun wallTime(itinerary: Itinerary, zoneName: String?): String? {
        val zone = zoneName?.let { runCatching { ZoneId.of(it) }.getOrNull() } ?: return null
        return ZonedDateTime.ofInstant(itinerary.startTime, zone).format(WALL)
    }
}

/** The "See on map" and "Show alternatives" buttons of a saved trip. */
@Composable
fun TripMapActions(trip: SavedTrip, onOpenMap: (TripMapRequest) -> Unit) {
    TextButton(onClick = { TripMapRequests.seeOnMap(trip)?.let(onOpenMap) }) { Text(L10n.t("See on map")) }
    TextButton(onClick = { TripMapRequests.alternatives(trip)?.let(onOpenMap) }) { Text(L10n.t("Show alternatives")) }
}

/** Holds a map request from a trip screen until the map opens; [take] hands it over once. */
object PendingMapInputs {
    @Volatile private var request: TripMapRequest? = null

    fun set(value: TripMapRequest) {
        request = value
    }

    fun take(): TripMapRequest? {
        val value = request
        request = null
        return value
    }
}

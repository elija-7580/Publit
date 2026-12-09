// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.LatLon
import java.time.Instant
import kotlin.math.cos
import kotlin.math.max

/**
 * "I'm already on board" (Nearby; Aboard.swift on iOS, Publit#326): the trams, buses and trains around you right
 * now, nearest first, so you can pick the one you sit in and plan on from it without first finding its stop and
 * departure. Positions are the vehicles' reported positions, as on the live map (`realtime/vehicles`).
 */
object Aboard {
    /** Vehicles farther away than this are not the one you sit in (GPS and estimated positions both drift). */
    const val RADIUS = 400.0
    const val MAX_SHOWN = 8

    data class Candidate(val vehicle: LiveVehicle, val meters: Double) { val id: String get() = vehicle.id }

    /** A box of [meters] around [here], for the map request. */
    fun box(here: LatLon, meters: Double): Pair<LatLon, LatLon> {
        val dLat = meters / 111_000
        val dLon = meters / (111_000 * max(0.1, cos(Math.toRadians(here.lat))))
        return LatLon(here.lat - dLat, here.lon - dLon) to LatLon(here.lat + dLat, here.lon + dLon)
    }

    /** The vehicles within [radius] of [here] at [t], nearest first, at most [MAX_SHOWN]. */
    fun candidates(tracks: List<VehicleTrack>, here: LatLon, t: Instant, radius: Double = RADIUS): List<Candidate> =
        tracks.mapNotNull { track ->
            val v = track.vehicle(t) ?: return@mapNotNull null
            val d = here.distanceTo(v.coordinate)
            if (d <= radius) Candidate(v, d) else null
        }.sortedWith(compareBy<Candidate>({ it.meters }, { it.id })).take(MAX_SHOWN)

    /**
     * Asks the server for the vehicles around [here] now. Airplanes are not on the list, as on the live map; the mode filter
     * is the one the live map starts with (all modes).
     */
    suspend fun load(client: TransitousClient, here: LatLon, now: Instant = Instant.now()): List<Candidate> {
        val (lo, hi) = box(here, RADIUS * 1.5)
        val filter = ModeFilter()
        val tracks = client.mapTrips(lo, hi, now.minusSeconds(LiveMap.LOOK_BACK_SECONDS), now.plusSeconds(300))
            .filter { it.mode != "AIRPLANE" && filter.allows(it.mode) }
        return candidates(tracks, here, now)
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.core.Polyline
import io.github.elija7580.publit.live.LiveFix
import io.github.elija7580.publit.live.LiveOverlay
import io.github.elija7580.publit.live.LiveRide
import java.time.Instant
import kotlin.math.cos
import kotlin.math.max

/**
 * "I'm already on board" (Nearby; Aboard.swift on iOS, Publit#326): the trams, buses and trains around you right
 * now, nearest first, so you can pick the one you sit in and plan on from it without first finding its stop and
 * departure. Positions are the same estimates as on the live map (`/map/trips`).
 */
object Aboard {
    /** Vehicles farther away than this are not the one you sit in (GPS and estimated positions both drift). */
    const val RADIUS = 400.0
    const val MAX_SHOWN = 8
    /** Zoom asked from `/map/trips`: close in, with buses and fine shapes. */
    const val ZOOM = 16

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
     * A vehicle without live times from Transitous (Austria, where ÖBB and Wiener Linien times come from the extra
     * sources) is drawn where the timetable puts it. Running late it is behind that spot, so you sitting in it were
     * not offered it (feedback 09.12.2026, a late train near Vienna). Vehicles due at your spot up to this long ago
     * are looked up (iOS `Aboard.maxLate`).
     */
    const val MAX_LATE_SECONDS = 30 * 60L
    /** At most this many of them are asked about (one board request each, side by side). */
    const val MAX_LOOKUPS = 8

    /** A vehicle without live times whose way passes you and that was due here a while ago. */
    data class Suspect(
        val tripId: String,
        /** Its departure from the stop before you, to ask the extra sources about. */
        val ride: LiveRide,
        /** When the timetable has it where you are. */
        val due: Instant,
    )

    /**
     * The vehicles without live times (and not in [excluding]) whose way passes within [radius] of [here] and that
     * were due there between [MAX_LATE_SECONDS] and a minute ago, least late first.
     */
    fun lateSuspects(segments: List<TripSegment>, here: LatLon, now: Instant, excluding: Set<String> = emptySet(),
                     radius: Double = RADIUS, precision: Int = 5): List<Suspect> {
        val best = HashMap<String, Pair<Suspect, Double>>()
        for (s in segments) {
            if (s.realTime || s.mode == "AIRPLANE" || s.arrival < s.departure) continue
            val trip = s.trips.firstOrNull() ?: continue
            if (trip.tripId in excluding) continue
            val decoded = Polyline.decode(s.polyline, precision)
            val path = if (decoded.size >= 2) decoded else listOf(LatLon(s.from.lat, s.from.lon), LatLon(s.to.lat, s.to.lon))
            val spot = PathGeometry.locate(here, path) ?: continue
            if (spot.offset > radius) continue
            val length = PathGeometry.length(path)
            val f = if (length > 0) (spot.along / length).coerceIn(0.0, 1.0) else 0.0
            val span = s.arrival.toEpochMilli() - s.departure.toEpochMilli()
            val due = s.departure.plusMillis((f * span).toLong())
            if (!due.isBefore(now.minusSeconds(60)) || due.isBefore(now.minusSeconds(MAX_LATE_SECONDS))) continue
            val lines = listOfNotNull(trip.routeShortName, trip.displayName).filter { it.isNotEmpty() }
            val ride = LiveRide(LatLon(s.from.lat, s.from.lon), s.from.stopId, s.from.name, lines, null, s.scheduledDeparture,
                s.mode, live = false, tripId = trip.tripId)
            val had = best[trip.tripId]
            if (had != null && had.second <= spot.offset) continue
            best[trip.tripId] = Suspect(trip.tripId, ride, due) to spot.offset
        }
        return best.values.map { it.first }.sortedWith(compareByDescending<Suspect> { it.due }.thenBy { it.tripId }).take(MAX_LOOKUPS)
    }

    /** What an extra source found for a suspect, as a known delay for the map and the trip. */
    fun known(s: Suspect, fix: LiveFix): TripLive.Known? {
        val expected = fix.departure ?: return null
        return TripLive.Known(s.ride.stopId, s.ride.stopName, s.ride.scheduled, expected, source = TransitLabels.clean(fix.source))
    }

    /**
     * Asks the server for the vehicles around [here] now. Late vehicles without live times from Transitous are looked
     * up in the extra sources first, so they are where they really are.
     */
    suspend fun load(client: TransitousClient, here: LatLon, now: Instant = Instant.now(),
                     memory: LiveTripMemory = LiveTripMemory.shared): List<Candidate> {
        val (lo, hi) = box(here, RADIUS * 1.5)
        val segments = client.mapTrips(lo, hi, ZOOM, now.minusSeconds(MAX_LATE_SECONDS), now.plusSeconds(300))
        fun found(): List<Candidate> =
            candidates(LiveMap.build(segments, ModeFilter(), precision = 5, tolerance = 2.0, known = memory.delays(now)).tracks, here, now)
        val first = found()
        if (!LiveOverlay.enabled) return first
        val suspects = lateSuspects(segments, here, now, first.map { it.id }.toSet() + memory.delays(now).keys)
            .filter { LiveOverlay.wanted(it.ride, now) }
        if (suspects.isEmpty()) return first
        val fixes = LiveOverlay.lookup(suspects.map { it.ride }, now, 4000)
        var noted = false
        for (s in suspects) {
            val k = fixes[s.ride]?.let { known(s, it) } ?: continue
            memory.note(k, s.tripId, now)
            noted = true
        }
        return if (noted) found() else first
    }
}

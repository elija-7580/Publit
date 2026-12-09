// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import java.time.Instant

/**
 * Live times in a vehicle's whole trip (its stop list and the map), the same as on the departure board and in
 * routes (wish #58, port of iOS `TripLive`).
 *
 * - MOTIS marks a trip `realTime` only by its first departure and last arrival: a trip starting without live data
 *   (VRR S1 Düsseldorf → Dortmund) read "no live data" though most stops were live. Each stop's timestamp reason counts.
 * - The departure the trip was opened from carries over into its stops and the map.
 */
object TripLive {
    /** MOTIS timestamp reasons that are a real-time time (not NO_RT_DATA or INCONSISTENT_RT). */
    val liveReasons = setOf("OBSERVED", "PROPAGATED", "PREDICTED", "REALTIME")

    fun isLive(p: Place): Boolean =
        listOf(p.arrivalTimestampReason, p.departureTimestampReason).any { it != null && it in liveReasons }

    /** The trip has live data somewhere, not only at its two ends. */
    fun hasLive(leg: Leg): Boolean = leg.realTime || leg.allStops.any(::isLive)

    /** What is known about the trip at one of its stops from elsewhere (the board or a route). */
    data class Known(
        val stopId: String? = null,
        val stopName: String,
        /** Timetable departure at that stop. */
        val scheduled: Instant,
        /** Live departure; null when only the platform or a cancellation is known. */
        val expected: Instant? = null,
        val track: String? = null,
        val cancelled: Boolean = false,
    ) {
        val delaySeconds: Long? get() = expected?.let { it.epochSecond - scheduled.epochSecond }
    }

    /** A departure from a board as [Known]; null when it carries nothing live. */
    fun known(st: StopTime): Known? {
        val scheduled = st.scheduledDepartureTime ?: return null
        val track = TransitLabels.clean(st.place.track)
        val movedTrack = track != null && track != TransitLabels.clean(st.place.scheduledTrack)
        if (!st.realTime && !st.isCancelled && !movedTrack) return null
        return Known(st.place.stopId, st.place.name, scheduled, if (st.realTime) st.departureTime else null, track,
            st.place.cancelled == true || st.cancelled == true)
    }

    /** A ride of a route as [Known] at its boarding stop. */
    fun known(leg: Leg): Known? {
        val scheduled = leg.from.scheduledDeparture ?: leg.scheduledStartTime ?: return null
        return Known(leg.from.stopId, leg.from.name, scheduled, if (leg.realTime) leg.startTime else null,
            TransitLabels.clean(leg.from.track), leg.cancelled == true)
    }

    /** Index of the trip's stop [k] is about: same stop (or name) at the same timetable time (loops pass twice). */
    fun index(k: Known, stops: List<Place>, toleranceSeconds: Long = 120): Int? {
        val name = TransitLabels.identity(k.stopName)
        fun same(p: Place) = (k.stopId != null && (k.stopId == p.stopId || k.stopId == p.parentId)) ||
            (name.isNotEmpty() && TransitLabels.identity(p.name) == name)
        val candidates = stops.indices.filter { same(stops[it]) }
        val timed = candidates.mapNotNull { i ->
            val s = stops[i].scheduledDeparture ?: stops[i].scheduledArrival ?: return@mapNotNull null
            val gap = kotlin.math.abs(s.epochSecond - k.scheduled.epochSecond)
            if (gap <= toleranceSeconds) i to gap else null
        }
        timed.minByOrNull { it.second }?.let { return it.first }
        val only = candidates.singleOrNull() ?: return null
        return only.takeIf { stops[it].scheduledDeparture == null && stops[it].scheduledArrival == null }
    }

    /**
     * The trip with what is known about it from elsewhere. Live times the trip already has win; a known delay moves
     * the stops from there on that have none (later ones only later, never earlier). `realTime` then says whether
     * any stop is live.
     */
    fun merge(leg: Leg, known: List<Known>): Leg {
        val stops = leg.allStops.toMutableList()
        if (stops.size < 2) return leg
        var appliedLive = false
        for (k in known) {
            val i = index(k, stops) ?: continue
            val stopLive = isLive(stops[i])
            if (k.track != null && (!stopLive || TransitLabels.clean(stops[i].track) == null)) {
                stops[i] = stops[i].copy(track = k.track)
            }
            if (k.cancelled) stops[i] = stops[i].copy(cancelled = true)
            val delay = k.delaySeconds
            if (stopLive || delay == null) continue
            for (j in i until stops.size) {
                val p = stops[j]
                if (isLive(p)) continue
                stops[j] = if (j == i) p.copy(
                    departure = (p.scheduledDeparture ?: p.departure)?.plusSeconds(delay),
                    // Arrival only later, never before it came in.
                    arrival = (p.scheduledArrival ?: p.arrival)?.plusSeconds(maxOf(0, delay)))
                else p.copy(
                    arrival = (p.scheduledArrival ?: p.arrival)?.plusSeconds(maxOf(0, delay)),
                    departure = (p.scheduledDeparture ?: p.departure)?.plusSeconds(maxOf(0, delay)))
            }
            appliedLive = true
        }
        val from = stops.first()
        val to = stops.last()
        val start = if (from.departure != null && from.departure != leg.from.departure) from.departure else leg.startTime
        val endRaw = if (to.arrival != null && to.arrival != leg.to.arrival) to.arrival else leg.endTime
        val end = if (endRaw < start) start else endRaw
        val out = leg.copy(from = from, to = to,
            intermediateStops = if (leg.intermediateStops == null && stops.size == 2) null else stops.subList(1, stops.size - 1).toList(),
            startTime = start, endTime = end, duration = (end.epochSecond - start.epochSecond).toInt())
        return out.copy(realTime = appliedLive || hasLive(out))
    }

    /** The trip with the departure it was opened from. */
    fun merge(leg: Leg, opened: StopTime?): Leg = merge(leg, listOfNotNull(opened?.let(::known)))
}

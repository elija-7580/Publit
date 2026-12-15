// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.core.Polyline
import io.github.elija7580.publit.live.LiveFix
import io.github.elija7580.publit.live.LiveOverlay
import io.github.elija7580.publit.live.LiveRide
import java.time.Instant
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToLong

/**
 * "I'm already on board" (Nearby; Aboard.swift on iOS, Publit#326): the trams, buses and trains you may be sitting in
 * right now, most likely first, so you can pick yours and plan on from it without first finding its stop and departure.
 *
 * How it finds them (15.12.2026, "it never really worked"): not by where the live map draws the vehicles. Without live
 * times (all of Austria, most of Transitous) those spots are the timetable's, and a train only a minute late is a
 * kilometre behind its spot: before, it was then left out of a 400 m circle (measured at Wien Handelskai: of 16
 * vehicles, 5 found at 30 s late, none at 1 min). Instead every trip whose way passes where you are counts, ranked by
 * when the timetable has it there: one due just now first, one due a few minutes ago next (it is late), one not due
 * yet only a little behind.
 */
object Aboard {
    /** At most this many rows, and at most [PER_LINE] of one line in one direction (its runs before and after). */
    const val MAX_SHOWN = 10
    const val PER_LINE = 2
    /** Zoom asked from `/map/trips`: close in, with buses and fine shapes. */
    const val ZOOM = 16
    /** Due at your spot up to this long ago: a vehicle running that late (no live times) can still be yours. */
    const val MAX_LATE_SECONDS = 30 * 60L
    /** Not yet due at your spot by up to this much: early, or the timetable's straight run from stop to stop is off. */
    const val MAX_EARLY_SECONDS = 4 * 60L
    /** With live times from Transitous the time at your spot is close to the truth. */
    const val MAX_LATE_LIVE_SECONDS = 10 * 60L
    const val MAX_EARLY_LIVE_SECONDS = 3 * 60L
    /** At most this many late runs are looked up in the extra sources (one board request each, side by side). */
    const val MAX_LOOKUPS = 6
    /** A hop without a shape longer than this is a straight line across the land, not the route. */
    const val MAX_STRAIGHT_HOP = 3_000.0

    /** How far from your fix a vehicle's way may pass: GPS in a vehicle drifts, a station has several tracks. */
    fun reach(accuracy: Double): Double = min(400.0, max(150.0, accuracy * 1.5))

    data class Candidate(
        /** Line, colour, next stop and a delay known from live data; `coordinate` is your spot on its way. */
        val vehicle: LiveVehicle,
        /** When the timetable has it where you are. */
        val scheduledHere: Instant,
        /** How late it is if it is yours (it should have been here that long ago); 0 when not late. */
        val lateSeconds: Long,
        /** Its departure from the stop before you: to look it up in the extra sources, and for an estimated delay. */
        val ride: LiveRide,
        /** Lower is likelier. */
        val score: Double,
    ) { val id: String get() = vehicle.id }

    /** A box of [meters] around [here], for the map request. */
    fun box(here: LatLon, meters: Double): Pair<LatLon, LatLon> {
        val dLat = meters / 111_000
        val dLon = meters / (111_000 * max(0.1, cos(Math.toRadians(here.lat))))
        return LatLon(here.lat - dLat, here.lon - dLon) to LatLon(here.lat + dLat, here.lon + dLon)
    }

    /** The angle between two compass directions, 0…180. */
    fun angle(a: Double, b: Double): Double { val d = abs((a - b) % 360); return if (d > 180) 360 - d else d }

    /** How unlikely a trip due at your spot [gap] seconds ago (negative: not yet) is to be yours; null when it cannot be. */
    fun score(gap: Long, live: Boolean, offset: Double): Double? {
        if (gap < -(if (live) MAX_EARLY_LIVE_SECONDS else MAX_EARLY_SECONDS) || gap > (if (live) MAX_LATE_LIVE_SECONDS else MAX_LATE_SECONDS)) return null
        // Late is common, early is not; with live times either is a sign it is another run.
        return (if (gap >= 0) gap.toDouble() else -2.0 * gap) * (if (live) 2 else 1) + offset * 0.5
    }

    /**
     * Every trip whose way passes within [reach] of [here] and that can be the one you sit in at [now], likeliest first
     * (not yet cut to [MAX_SHOWN]). [course]: your direction of travel when moving, which leaves out the other direction.
     * [known]: delays the extra sources found, by trip.
     */
    fun candidates(segments: List<TripSegment>, here: LatLon, now: Instant, reach: Double = 150.0, course: Double? = null,
                   known: Map<String, TripLive.Known> = emptyMap(), precision: Int = 5): List<Candidate> {
        val best = HashMap<String, Candidate>()
        for (s in segments) {
            if (s.mode == "AIRPLANE" || s.arrival < s.departure) continue
            val trip = s.trips.firstOrNull() ?: continue
            val decoded = Polyline.decode(s.polyline, precision)
            val path = if (decoded.size >= 2) decoded else listOf(LatLon(s.from.lat, s.from.lon), LatLon(s.to.lat, s.to.lon))
            if (path.size <= 2 && path.first().distanceTo(path.last()) > MAX_STRAIGHT_HOP) continue
            val spot = PathGeometry.locate(here, path) ?: continue
            if (spot.offset > reach) continue
            val ruler = PolylineRuler(path)
            val point = ruler.point(spot.along)
            val heading = point?.second
            if (course != null && heading != null && angle(course, heading) > 100) continue
            val f = if (ruler.length > 0) (spot.along / ruler.length).coerceIn(0.0, 1.0) else 0.0
            val k = if (s.realTime) null else known[trip.tripId]
            val shift = if (s.realTime) 0L else LiveMap.knownShift(s, k)
            val span = s.arrival.toEpochMilli() - s.departure.toEpochMilli()
            val due = s.departure.plusMillis((f * span).toLong()).plusSeconds(shift)
            val scheduledSpan = (s.scheduledArrival ?: s.arrival).toEpochMilli() - s.scheduledDeparture.toEpochMilli()
            val scheduled = s.scheduledDeparture.plusMillis((f * scheduledSpan).toLong())
            val live = s.realTime || shift > 0
            val gap = now.epochSecond - due.epochSecond
            val score = score(gap, live, spot.offset) ?: continue
            val had = best[trip.tripId]
            if (had != null && had.score <= score) continue
            val line = TransitLabels.clean(trip.routeShortName) ?: TransitLabels.clean(trip.displayName)
            val delay = ((due.epochSecond - scheduled.epochSecond) / 60.0).roundToLong().coerceIn(-1440, 1440).toInt()
            val vehicle = LiveVehicle(trip.tripId, line ?: ModeStyle.label(s.mode), s.mode,
                LiveMap.colorHex(s.routeColor, s.mode, LiveMap.Tier.DETAIL, line, trip.tripId),
                point?.first ?: here, heading, s.to.name, if (live) delay else 0, live)
            val ride = LiveRide(LatLon(s.from.lat, s.from.lon), s.from.stopId, s.from.name,
                listOfNotNull(trip.routeShortName, trip.displayName).filter { it.isNotEmpty() }, null, s.scheduledDeparture,
                s.mode, live = s.realTime, tripId = trip.tripId)
            best[trip.tripId] = Candidate(vehicle, scheduled, max(0L, gap), ride, score)
        }
        return best.values.sortedWith(compareBy<Candidate>({ it.score }, { it.id }))
    }

    /** The rows: likeliest first, at most [PER_LINE] runs of one line towards one stop, at most [MAX_SHOWN]. */
    fun shown(list: List<Candidate>): List<Candidate> {
        val count = HashMap<String, Int>()
        val out = ArrayList<Candidate>()
        for (c in list) {
            val key = c.vehicle.name + "|" + c.vehicle.nextStop
            if ((count[key] ?: 0) >= PER_LINE) continue
            count[key] = (count[key] ?: 0) + 1
            out += c
            if (out.size >= MAX_SHOWN) break
        }
        return out
    }

    /** What an extra source found for a run, as a known delay for the map and the trip. */
    fun known(c: Candidate, fix: LiveFix): TripLive.Known? {
        val expected = fix.departure ?: return null
        return TripLive.Known(c.ride.stopId, c.ride.stopName, c.ride.scheduled, expected, source = TransitLabels.clean(fix.source))
    }

    /**
     * You picked a run that has no live times and should have been here a while ago: you sitting in it says it is that
     * late. As a known delay at the stop before you, so the ride and the plan from it count from where you really are,
     * not from where the timetable has it. Null when not late.
     */
    fun estimated(c: Candidate): TripLive.Known? {
        if (c.vehicle.realTime || c.lateSeconds < 60) return null
        val minutes = (c.lateSeconds / 60.0).roundToLong()
        return TripLive.Known(c.ride.stopId, c.ride.stopName, c.ride.scheduled, c.ride.scheduled.plusSeconds(minutes * 60), source = null)
    }

    /**
     * Asks the server for the runs passing [here] now. Late ones without live times are looked up in the extra sources
     * first, so their delay is known and they rank where they really are.
     */
    suspend fun load(client: TransitousClient, here: LatLon, accuracy: Double = 50.0, course: Double? = null,
                     now: Instant = Instant.now(), memory: LiveTripMemory = LiveTripMemory.shared): List<Candidate> {
        val reach = reach(accuracy)
        val (lo, hi) = box(here, reach + 100)
        val segments = client.mapTrips(lo, hi, ZOOM, now.minusSeconds(MAX_LATE_SECONDS), now.plusSeconds(MAX_EARLY_SECONDS + 60))
        fun found(): List<Candidate> = shown(candidates(segments, here, now, reach, course, memory.delays(now)))
        val first = found()
        if (!LiveOverlay.enabled) return first
        val late = first.filter { !it.vehicle.realTime && it.lateSeconds >= 60 && LiveOverlay.wanted(it.ride, now) }.take(MAX_LOOKUPS)
        if (late.isEmpty()) return first
        val fixes = LiveOverlay.lookup(late.map { it.ride }, now, 4000)
        var noted = false
        for (c in late) {
            val k = fixes[c.ride]?.let { known(c, it) } ?: continue
            memory.note(k, c.id, now)
            noted = true
        }
        return if (noted) found() else first
    }
}

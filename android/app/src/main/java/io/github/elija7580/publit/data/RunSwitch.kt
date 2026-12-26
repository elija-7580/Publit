// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import java.time.Duration
import java.time.Instant
import kotlin.math.abs
import kotlin.math.max

/**
 * You caught another run of the same line than planned: an earlier U-Bahn because you were quick, or a later one
 * because you missed yours (port of iOS `RunSwitch`, Publit#306). Seen from the location fixes of a started trip:
 * they move along the ride's line faster than walking, from the boarding stop on, at a time the planned run cannot
 * be there. When the run you are on must have left the boarding stop follows from where you are and the planned
 * travel times; the departure of the same line closest to that time is your run (`RunSwitchWatch` loads it and the
 * live trip follows it, with the rest planned again from where it gets off).
 *
 * Underground there are no fixes: the sighting comes once you are back above ground, from the last fix before the
 * tunnel and the first one after it. Pure logic.
 */
object RunSwitch {
    enum class Kind { EARLIER, LATER }

    /** `leftBoarding`: when the run you are on left the boarding stop (estimated); `at`/`point`: the fix it was seen at. */
    data class Sighting(val legIndex: Int, val kind: Kind, val leftBoarding: Instant, val at: Instant, val point: LatLon)

    const val WINDOW_SECONDS = 15 * 60.0
    const val MAX_AGE_SECONDS = 90.0
    const val ON_LINE_METRES = 150.0
    const val LEFT_STOP_METRES = 400.0
    const val MIN_RIDDEN_METRES = 400.0
    const val RIDING_SPEED = 3.0
    const val MAX_SPEED = 90.0
    const val MIN_SPAN_SECONDS = 30.0
    const val MIN_GAP_SECONDS = 90.0
    const val MAX_GAP_SECONDS = 4 * 60.0
    const val LOOK_AHEAD_SECONDS = 40 * 60L
    const val LATER_FOR_SECONDS = 30 * 60L

    private fun seconds(from: Instant, to: Instant): Double = (to.toEpochMilli() - from.toEpochMilli()) / 1000.0

    /**
     * The rides that may be on another run now: the one under way by the plan (or one missed, until half an hour after
     * its planned arrival while the next ride has not left), and the next one once that one has arrived by the plan.
     */
    fun ridesToCheck(route: Itinerary, now: Instant): List<Int> {
        val legs = route.legs
        val rides = legs.indices.filter { i -> legs[i].isTransit }
        val missed = rides.lastOrNull { i ->
            val next = rides.firstOrNull { j -> j > i }?.let { j -> legs[j].startTime }
            !legs[i].startTime.isAfter(now) && !legs[i].endTime.plusSeconds(LATER_FOR_SECONDS).isBefore(now) && (next == null || next.isAfter(now))
        }
        val active = RideCheck.activeRide(route, now) ?: missed
        val out = mutableListOf<Int>()
        if (active != null) out += active
        if (active == null || !legs[active].endTime.isAfter(now)) {
            val next = rides.firstOrNull { i ->
                i != active && legs[i].startTime.isAfter(now) && !legs[i].startTime.isAfter(now.plusSeconds(LOOK_AHEAD_SECONDS))
            }
            if (next != null) out += next
        }
        return out
    }

    /** On another run of `leg` than the planned one, from the fixes; null when not (or not sure). */
    fun sighting(track: List<RideCheck.Fix>, leg: Leg, legIndex: Int, now: Instant): Sighting? {
        val ride = RideCheck.Ride(leg)
        val line = ride.line
        if (ride.stops.size < 2 || line.size < 2) return null
        val good = RideCheck.usable(track, now).filter { seconds(it.at, now) <= WINDOW_SECONDS }
        val last = good.lastOrNull() ?: return null
        if (seconds(last.at, now) > MAX_AGE_SECONDS) return null
        fun along(f: RideCheck.Fix): Double? {
            val p = PathGeometry.locate(f.point, line) ?: return null
            return if (p.offset <= max(ON_LINE_METRES, 1.5 * f.accuracy)) p.along else null
        }
        val here = along(last) ?: return null
        val board = PathGeometry.locate(ride.stops.first().coordinate, line)?.along ?: 0.0
        val exit = PathGeometry.locate(ride.stops.last().coordinate, line)?.along ?: PathGeometry.length(line)
        if (here - board < LEFT_STOP_METRES || here > exit + ON_LINE_METRES) return null
        // Ridden there: an earlier fix further back on the line, faster than walking.
        val rode = good.dropLast(1).any { f ->
            val a = along(f) ?: return@any false
            val secs = seconds(f.at, last.at); val metres = here - a
            if (secs < MIN_SPAN_SECONDS || metres < MIN_RIDDEN_METRES) return@any false
            val speed = metres / secs
            speed >= RIDING_SPEED && speed <= MAX_SPEED
        }
        if (!rode) return null
        val elapsed = travelTime(here, ride, line) ?: return null
        val left = last.at.minusMillis((elapsed * 1000).toLong())
        val gap = seconds(leg.startTime, left)
        // The planned run has not left yet, or left clearly earlier or later than yours.
        val notLeftYet = last.at.isBefore(leg.startTime.minusSeconds(30))
        if (!notLeftYet && abs(gap) < MIN_GAP_SECONDS) return null
        return Sighting(legIndex, if (notLeftYet || gap < 0) Kind.EARLIER else Kind.LATER, left, last.at, last.point)
    }

    /** Seconds from leaving the first stop until `along` metres along the line, by the ride's (live) stop times. */
    fun travelTime(along: Double, ride: RideCheck.Ride, line: List<LatLon>): Double? {
        val start = ride.stops.firstOrNull()?.let { it.departure ?: it.arrival } ?: return null
        data class Mark(val along: Double, val arrival: Instant, val departure: Instant)
        val marks = ArrayList<Mark>()
        var last = 0.0
        for (s in ride.stops) {
            val arrival = s.arrival ?: s.departure ?: continue
            val departure = s.departure ?: s.arrival ?: continue
            last = max(last, PathGeometry.locate(s.coordinate, line)?.along ?: last)
            marks += Mark(last, arrival, departure)
        }
        val first = marks.firstOrNull() ?: return null
        val end = marks.last()
        if (along <= first.along) return 0.0
        if (along >= end.along) return max(0.0, seconds(start, end.arrival))
        for ((a, b) in marks.zipWithNext()) {
            if (along > b.along) continue
            val span = b.along - a.along
            val f = if (span > 0) (along - a.along) / span else 1.0
            val t = seconds(start, a.departure) + f * seconds(a.departure, b.arrival)
            return max(0.0, t)
        }
        return null
    }

    /**
     * Your run among the departures at the boarding stop: the same line and direction, leaving closest to when yours
     * left. Null when the planned run is about as close (a late planned run without live times is still yours) or
     * none is near enough.
     */
    fun pick(departures: List<StopTime>, leg: Leg, sighting: Sighting): StopTime? {
        val left = sighting.leftBoarding
        var best: StopTime? = null
        var bestGap = Double.MAX_VALUE
        for (d in departures) {
            if (d.tripId == leg.tripId || d.isCancelled || !CatchEarlier.sameLine(d, leg)) continue
            val g = abs(seconds(d.departureTime, left))
            if (g < bestGap) { bestGap = g; best = d }
        }
        val planned = abs(seconds(leg.startTime, left))
        if (best == null || bestGap > MAX_GAP_SECONDS || bestGap + 60 > planned || bestGap * 2 > planned) return null
        val earlier = best.departureTime.isBefore(leg.startTime)
        return if (earlier == (sighting.kind == Kind.EARLIER)) best else null
    }

    /** The ride of `leg` (same boarding and exit stop) cut out of another run's whole trip, with the stop indices. */
    fun ride(trip: Leg, leg: Leg): Triple<Leg, Int, Int>? {
        val stops = trip.allStops
        val b = stops.indexOfFirst { RouteBuilder.samePlace(it, leg.from) }
        if (b < 0) return null
        val e = (b + 1 until stops.size).firstOrNull { RouteBuilder.samePlace(stops[it], leg.to) } ?: return null
        val cut = OnBoardPlan.ride(trip, b, e) ?: return null
        return Triple(cut, b, e)
    }

    /** The run's own times put it about where you were seen (within two stops). */
    fun confirms(ride: Leg, sighting: Sighting): Boolean {
        val stops = ride.allStops
        if (stops.size < 2) return false
        val mine = TripProgress.located(sighting.point, stops, ride.legGeometry?.mapPoints.orEmpty(), 300.0) ?: return false
        val byTime = TripProgress.at(sighting.at, stops)
        if (byTime == TripProgress.NotStarted) return false
        return abs(mine.stopValue(stops.size) - byTime.stopValue(stops.size)) <= 2
    }

    /**
     * The way on from where the new run gets off: the connection as planned (same next vehicle) unless another one
     * arrives more than two minutes sooner; else the earliest. Ways that leave before the run arrives, or ride on with
     * the same vehicle, are no choice.
     */
    fun rest(found: List<Itinerary>, ride: Leg, original: Itinerary, index: Int): Itinerary? {
        val usable = found.filter { way ->
            RouteBuilder.fits(way, listOf(ride)) && way.legs.none { it.isTransit && it.tripId != null && it.tripId == ride.tripId }
        }
        val best = usable.minWithOrNull(compareBy<Itinerary>({ it.endTime }, { it.transfers })) ?: return null
        val planned = original.legs.drop(index + 1).firstOrNull { it.isTransit }?.tripId
        if (planned != null) {
            val same = usable.filter { w -> w.legs.firstOrNull { it.isTransit }?.tripId == planned }.minByOrNull { it.endTime }
            if (same != null && !same.endTime.isAfter(best.endTime.plusSeconds(120))) return same
        }
        return best
    }

    /**
     * Keep earlier rides, move the walk to the new departure and follow the new run through its trip ID.
     * Shifted walks have no planned ID of their own and stay as they are on refresh (iOS RouteBuilder.otherRun).
     */
    fun follow(route: Itinerary, index: Int, ride: Leg, tripId: String, from: Int, to: Int, rest: Itinerary?): Itinerary? {
        if (index !in route.legs.indices) return null
        if (rest != null && !RouteBuilder.fits(rest, listOf(ride))) return null
        var walkStart = index
        while (walkStart > 0 && !route.legs[walkStart - 1].isTransit) walkStart--
        val legs = route.legs.take(walkStart).toMutableList()
        val parts = RouteBuilder.parts(route, end = walkStart).toMutableList()

        fun addWalks(walks: List<Leg>, shift: Duration, floor: Instant? = null) {
            for (walk in walks) {
                val moved = walk.startTime.plus(shift)
                val start = if (floor != null && moved < floor) floor else moved
                val length = maxOf(Duration.ZERO, Duration.between(walk.startTime, walk.endTime))
                legs += walk.copy(startTime = start, endTime = start.plus(length))
            }
            parts += RoutePart("", 0, walks.size)
        }

        if (walkStart < index) {
            val walks = route.legs.subList(walkStart, index)
            addWalks(walks, Duration.between(walks.last().endTime, ride.startTime), legs.lastOrNull()?.endTime)
        }
        legs += ride
        parts += RoutePart(OnBoardPlan.encodeId(OnBoardPlan.Ref(tripId, from, to)), 0, 1)
        if (rest != null) {
            legs += rest.legs
            parts += RouteBuilder.parts(rest)
        } else {
            val after = route.legs.drop(index + 1)
            if (after.isNotEmpty() && after.none { it.isTransit }) {
                addWalks(after, Duration.between(route.legs[index].endTime, ride.endTime))
            } else {
                legs += after
                parts += RouteBuilder.parts(route, start = index + 1)
            }
        }
        return RouteBuilder.make(legs, parts)
    }

    fun title(kind: Kind, lineName: String): String =
        if (kind == Kind.EARLIER) L10n.f("On an earlier %@", lineName) else L10n.f("On a later %@", lineName)

    fun message(lineName: String, departure: String, arrival: String): String =
        L10n.f("Your trip now follows the %1\$@ that left at %2\$@. Arrival: %3\$@.", lineName, departure, arrival)
}

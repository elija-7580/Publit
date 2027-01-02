// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import java.time.Duration
import java.time.Instant

/**
 * Build your own connection, leg by leg (RouteBuilder.swift on iOS, #91/#142/#143): keep the first legs
 * of a route and plan the rest again, from where a ride starts or from a new place to change. Pure logic.
 */
object RouteBuilder {
    /** Where and when the search for the rest starts when a route is cut at one of its legs. */
    data class Restart(val from: Place, val to: Place, val earliest: Instant)

    /** The rest must start where the kept legs end, within this many metres. */
    const val JOIN_RADIUS = 400.0

    fun restart(route: Itinerary, index: Int): Restart? {
        if (index !in route.legs.indices) return null
        val earliest = if (index == 0) route.startTime else route.legs[index - 1].endTime
        return Restart(route.legs[index].from, route.legs.last().to, earliest)
    }

    /** Whether `rest` can follow the kept legs: it starts where they end and not before they arrive. */
    fun fits(rest: Itinerary, kept: List<Leg>): Boolean {
        val first = rest.legs.firstOrNull() ?: return false
        val last = kept.lastOrNull() ?: return true
        return !first.startTime.isBefore(last.endTime) && last.to.coordinate.distanceTo(first.from.coordinate) <= JOIN_RADIUS
    }

    /** Keep the original route IDs and leg offsets, even for a cut within a previously built route. */
    internal fun parts(route: Itinerary, start: Int = 0, end: Int = route.legs.size): List<RoutePart> {
        val all = route.builtFrom ?: listOf(RoutePart(route.id, 0, route.legs.size))
        if (start == 0 && end == route.legs.size) return all
        var offset = 0
        return all.mapNotNull { part ->
            val skip = maxOf(0, start - offset)
            val take = minOf(part.legCount, end - offset) - skip
            offset += part.legCount
            if (take <= 0) null else part.copy(firstLeg = part.firstLeg + skip, legCount = take)
        }
    }

    internal fun make(legs: List<Leg>, parts: List<RoutePart>, id: String? = null): Itinerary? {
        val first = legs.firstOrNull() ?: return null
        val last = legs.last()
        val changes = legs.filter { it.isTransit }.drop(1).count { it.interlineWithPreviousLeg != true }
        return Itinerary(id = id ?: "built|" + legs.joinToString("|") { it.identity },
            duration = (last.endTime.epochSecond - first.startTime.epochSecond).toInt(),
            startTime = first.startTime, endTime = last.endTime, transfers = changes, legs = legs, builtFrom = parts)
    }

    /** `route` up to (not including) leg `index`, continued with `rest`; null when it does not fit. */
    fun splice(route: Itinerary, index: Int, rest: Itinerary): Itinerary? {
        if (index !in route.legs.indices) return null
        val kept = route.legs.subList(0, index)
        if (!fits(rest, kept)) return null
        return make(kept + rest.legs, parts(route, end = index) + parts(rest))
    }

    /**
     * Leave earlier (CatchEarlier): `way` to where leg `index` starts, then the route from that leg on as it is
     * (RouteBuilder.lead on iOS). Null when `way` arrives after the leg leaves or ends somewhere else.
     */
    fun lead(way: Itinerary, route: Itinerary, index: Int): Itinerary? {
        if (index <= 0 || index !in route.legs.indices) return null
        val end = way.legs.lastOrNull() ?: return null
        val rest = route.legs.subList(index, route.legs.size)
        if (rest[0].startTime.isBefore(end.endTime) || end.to.coordinate.distanceTo(rest[0].from.coordinate) > JOIN_RADIUS) return null
        return make(way.legs + rest, parts(way) + parts(route, start = index))
    }

    /** Locate each source slice in the current route. Reject inconsistent saved offsets before loading. */
    private fun partLegs(route: Itinerary): List<Pair<RoutePart, List<Leg>>>? {
        val parts = route.builtFrom?.takeIf { it.isNotEmpty() } ?: return null
        var at = 0
        val slices = parts.map { part ->
            if (part.firstLeg < 0 || part.legCount !in 1..(route.legs.size - at)) return null
            val start = at
            at += part.legCount
            part to route.legs.subList(start, at)
        }
        return slices.takeIf { at == route.legs.size }
    }

    /** Street-only sections carry no live times. A planned route may contribute several slices. */
    fun refreshIds(route: Itinerary): List<String> {
        if (route.builtFrom == null) return listOf(route.id)
        return partLegs(route).orEmpty().filter { (_, legs) -> legs.any { it.isTransit } }
            .map { it.first.itineraryId }.distinct()
    }

    /** Same scheduled ride after a timetable update changed the feed's trip IDs (#437). */
    private fun sameRide(fresh: Leg, old: Leg): Boolean {
        if (fresh.identity == old.identity) return true
        if (fresh.mode != old.mode) return false
        val moved = Duration.between(old.scheduledStartTime ?: old.startTime, fresh.scheduledStartTime ?: fresh.startTime).abs()
        if (!fresh.isTransit) return moved <= Duration.ofSeconds(90)
        fun sameStop(a: Place, b: Place) = a.stationId == b.stationId || a.name == b.name
        return moved <= Duration.ofSeconds(60) && fresh.lineName == old.lineName &&
            sameStop(fresh.from, old.from) && sameStop(fresh.to, old.to)
    }

    /** Only replace the route if every slice still matches. Keep its local ID and renew the source IDs. */
    fun refreshed(route: Itinerary, fresh: Map<String, Itinerary>): Itinerary? {
        val slices = partLegs(route) ?: return null
        val legs = mutableListOf<Leg>()
        val updated = mutableListOf<RoutePart>()
        for ((part, current) in slices) {
            val source = fresh[part.itineraryId]
            if (source == null) {
                if (current.any { it.isTransit }) return null
                legs += current
                updated += part
                continue
            }
            if (part.firstLeg > source.legs.size - part.legCount) return null
            val cut = source.legs.subList(part.firstLeg, part.firstLeg + part.legCount)
            if (!cut.indices.all { sameRide(cut[it], current[it]) }) return null
            legs += cut
            updated += part.copy(itineraryId = source.id)
        }
        return make(legs, updated, id = route.id)
    }

    internal suspend fun refresh(route: Itinerary, load: suspend (String) -> Itinerary): Itinerary {
        val ids = refreshIds(route)
        // Older saved connections have a local ID but no parts. Keep their times without asking the server.
        check(ids.none { it.isBlank() || it.startsWith("built|") }) { "Missing source route" }
        if (route.builtFrom == null) return load(route.id)
        val fresh = ids.associateWith { load(it) }
        return checkNotNull(refreshed(route, fresh)) { "Route no longer matches" }
    }

    /** Rebuild a shared connection (#145) even when a new delay has broken the change. */
    fun assemble(parts: List<RoutePart>, fetched: Map<String, Itinerary>): Itinerary? {
        val legs = mutableListOf<Leg>()
        val updated = mutableListOf<RoutePart>()
        for (part in parts) {
            val source = fetched[part.itineraryId] ?: return null
            if (part.legCount <= 0 || part.firstLeg !in 0..(source.legs.size - part.legCount)) return null
            val cut = source.legs.subList(part.firstLeg, part.firstLeg + part.legCount)
            val last = legs.lastOrNull()
            if (last != null && last.to.coordinate.distanceTo(cut.first().from.coordinate) > JOIN_RADIUS) return null
            legs += cut
            updated += part.copy(itineraryId = source.id)
        }
        return make(legs, updated)
    }

    fun firstBrokenLeg(route: Itinerary): Int? =
        (1 until route.legs.size).firstOrNull { route.legs[it].startTime < route.legs[it - 1].endTime }

    private fun sorted(list: List<Itinerary>): List<Itinerary> {
        val seen = HashSet<String>()
        return list.filter { seen.add(it.routeKey) }.sortedWith(compareBy<Itinerary>({ it.endTime }, { it.startTime }))
    }

    /** The ways to go on from leg `index` ("Go on another way"), each as the whole route, earliest arrival first. */
    fun choices(route: Itinerary, index: Int, found: List<Itinerary>): List<Itinerary> =
        sorted(found.mapNotNull { splice(route, index, it) })

    // Choose where to change (#143)

    /** The same stop: by ID, else by name within a few hundred metres. */
    fun samePlace(a: Place, b: Place): Boolean {
        if (a.stopId != null && a.stopId == b.stopId) return true
        return a.name == b.name && a.coordinate.distanceTo(b.coordinate) <= JOIN_RADIUS
    }

    /** Where the ride can be left: every stop after boarding, from the vehicle's whole trip when known. */
    fun exitStops(leg: Leg, trip: Leg?): List<Place> {
        var stops = leg.intermediateStops.orEmpty() + leg.to
        if (trip != null) {
            val at = trip.allStops.indexOfFirst { samePlace(it, leg.from) }
            if (at >= 0) trip.allStops.drop(at + 1).takeIf { it.isNotEmpty() }?.let { stops = it }
        }
        return stops.filter { it.cancelled != true }
    }

    /** The way to the new change point that can follow the kept legs: the same vehicle first, else the earliest arrival. */
    fun wayToChange(route: Itinerary, index: Int, tripId: String?, found: List<Itinerary>): Itinerary? {
        if (index !in route.legs.indices) return null
        val kept = route.legs.subList(0, index)
        val usable = found.filter { fits(it, kept) }
        if (tripId != null) usable.firstOrNull { w -> w.transitLegs.size == 1 && w.transitLegs[0].tripId == tripId }?.let { return it }
        return usable.minWithOrNull(compareBy<Itinerary>({ it.endTime }, { it.startTime }))
    }

    /** The route with its change moved: legs before `index`, `way` to the new point, `rest` on to the destination. */
    fun changeAt(route: Itinerary, index: Int, way: Itinerary, rest: Itinerary): Itinerary? {
        val first = splice(route, index, way) ?: return null
        if (!fits(rest, first.legs)) return null
        return make(first.legs + rest.legs, parts(first) + parts(rest))
    }

    fun choices(route: Itinerary, index: Int, way: Itinerary, found: List<Itinerary>): List<Itinerary> =
        sorted(found.mapNotNull { changeAt(route, index, way, it) })
}

/**
 * Skip a ride, take the next one (wish #47, Publit#324, iOS `SkipRide`): the legs before the ride stay as they are,
 * and the rest is planned again from the ride's stop, leaving after the ride you skip. Of the ways found, the one
 * that arrives first (then the one that leaves first); never the skipped vehicle itself.
 */
object SkipRide {
    /** Where the search for the rest starts: the ride's stop, one minute after the ride leaves. */
    fun restart(route: Itinerary, index: Int): RouteBuilder.Restart? {
        val ride = route.legs.getOrNull(index)?.takeIf { it.isTransit } ?: return null
        return RouteBuilder.Restart(ride.from, route.legs.last().to, ride.startTime.plusSeconds(60))
    }

    /** The route with the ride at `index` skipped, from the routes `found` from its stop; null when none fits. */
    fun next(route: Itinerary, index: Int, found: List<Itinerary>): Itinerary? {
        val skipped = route.legs.getOrNull(index)?.takeIf { it.isTransit } ?: return null
        return RouteBuilder.choices(route, index, found).mapNotNull { c ->
            val ride = c.legs.drop(index).firstOrNull { it.isTransit } ?: return@mapNotNull null
            if (!ride.startTime.isAfter(skipped.startTime)) return@mapNotNull null
            if (ride.tripId != null && ride.tripId == skipped.tripId) return@mapNotNull null
            c to ride
        }.minWithOrNull(compareBy<Pair<Itinerary, Leg>>({ it.first.endTime }, { it.second.startTime }))?.first
    }
}

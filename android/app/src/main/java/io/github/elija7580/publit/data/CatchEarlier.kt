// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import java.time.Instant

/**
 * A change on a route no longer works (or hardly): leave earlier and still catch the same connection
 * (CatchEarlier.swift on iOS, build 109). The router plans with the timetable; where live times only come from
 * another operator afterwards (LiveOverlay: Wiener Linien, ÖBB, …), a late feeder can break a change on a route
 * that has not started yet. The router never offers the earlier feeder by itself: it leaves earlier and arrives
 * at the same time. Example (27 Nov 2026): U1 → U4 → REX to Krems, the U4 late at Heiligenstadt.
 */
object CatchEarlier {
    /** Arrive at the connection's platform this long before it leaves. */
    const val PLATFORM_MARGIN_SECONDS = 120L
    /** A way that is not safe on its own is offered only when its changes leave this many minutes more than the target's. */
    const val MARGIN_MINUTES = 2.0

    /** [readyAt]: when the way as planned reaches the connection's platform (live arrival plus the walk). */
    data class Target(val outgoingIndex: Int, val outgoing: Leg, val stopName: String, val spareMinutes: Double, val readyAt: Instant? = null) {
        val latestArrival: Instant get() = outgoing.startTime.minusSeconds(PLATFORM_MARGIN_SECONDS)
    }

    /** The route that still makes it, the connection it catches, and how many minutes earlier it leaves. */
    data class Rescue(val route: Itinerary, val connection: Leg, val minutesEarlier: Int)

    /** The first change ahead that is missed or tight, while the route has not started yet. */
    fun target(route: Itinerary, changes: List<SmartRouting.Change>, now: Instant): Target? {
        if (!route.startTime.isAfter(now) || route.legs.size < 2) return null
        val c = changes.firstOrNull { it.state == SmartRouting.Change.State.Missed || it.state == SmartRouting.Change.State.Tight } ?: return null
        if (c.outgoingIndex <= 0 || !c.outgoing.startTime.minusSeconds(PLATFORM_MARGIN_SECONDS).isAfter(now)) return null
        return Target(c.outgoingIndex, c.outgoing, c.stopName, c.spareMinutes, c.incoming.endTime.plusSeconds(c.walkSeconds.toLong()))
    }

    /**
     * Out of the ways found to the connection's platform: the route that takes one and then goes on as before.
     * The latest way on which every change up to the connection leaves at least the tight line; else the one with
     * the most minutes left, if its changes leave [MARGIN_MINUTES] more than the target's.
     */
    fun pick(ways: List<Itinerary>, route: Itinerary, target: Target, now: Instant, changes: (Itinerary) -> List<SmartRouting.Change>): Itinerary? {
        val candidates = ways.mapNotNull { way ->
            if (way.startTime.isBefore(now) || way.endTime.isAfter(target.outgoing.startTime)) return@mapNotNull null
            val joined = RouteBuilder.lead(way, route, target.outgoingIndex) ?: return@mapNotNull null
            if (joined.routeKey == route.routeKey) return@mapNotNull null
            val ahead = changes(joined).filter { it.outgoingIndex <= way.legs.size }
            if (ahead.any { it.spareMinutes < 0 }) return@mapNotNull null
            joined to (ahead.minOfOrNull { it.spareMinutes } ?: Double.MAX_VALUE)
        }
        candidates.filter { it.second >= SmartRouting.TIGHT_MINUTES }.maxWithOrNull(compareBy({ it.first.startTime }, { it.second }))?.let { return it.first }
        val most = candidates.maxByOrNull { it.second } ?: return null
        return if (most.second >= target.spareMinutes + MARGIN_MINUTES) most.first else null
    }

    fun minutesEarlier(rescued: Itinerary, route: Itinerary): Int =
        maxOf(0, Math.round((route.startTime.epochSecond - rescued.startTime.epochSecond) / 60.0).toInt())

    /**
     * Plans the way to the connection (`plan` applies live times) and picks one. Null when nothing is needed or
     * works, or when simply waiting for the next run of the same line costs less than leaving earlier.
     *
     * The principle (feedback 2 Dec 2026: "take the train an hour earlier to catch the U4", while the U4 runs every
     * five minutes): leaving earlier only pays when missing the connection costs more. That cost, the wait for the
     * next reachable run, is looked up first and cheaply (the router's alternatives, else one departures query).
     * A line that runs more often than any earlier way could save skips the route search altogether.
     */
    suspend fun search(route: Itinerary, plan: suspend (from: Place, to: Place, arriveBy: Instant) -> List<Itinerary>,
                       now: Instant = Instant.now(),
                       departures: (suspend (stopId: String, mode: String, from: Instant, windowSeconds: Int) -> List<StopTime>)? = null): Rescue? {
        val target = target(route, SmartRouting.changes(route, now), now) ?: return null
        val start = route.legs.firstOrNull()?.from ?: return null
        val wait = waitForNextRun(target, departures)
        if (wait != null && wait <= minimumSaving(target)) return null
        val ways = runCatching { plan(start, target.outgoing.from, target.latestArrival) }.getOrNull() ?: return null
        val rescued = pick(ways, route, target, now) { SmartRouting.changes(it, now) } ?: return null
        val earlier = minutesEarlier(rescued, route)
        if (worthWaiting(wait, earlier)) return null
        return Rescue(rescued, target.outgoing, earlier)
    }

    /** How far ahead the next run is looked for (seconds). A longer wait counts as "rather leave earlier". */
    const val WAIT_HORIZON_SECONDS = 3600

    /** Waiting [wait] seconds for the next run is no worse than leaving [minutesEarlier] earlier (null: unknown). */
    fun worthWaiting(wait: Long?, minutesEarlier: Int): Boolean =
        wait != null && minutesEarlier > 0 && wait <= minutesEarlier * 60L

    /** The least any earlier way has to leave earlier: reaching the platform by latestArrival instead of readyAt. */
    fun minimumSaving(target: Target): Long {
        val ready = target.readyAt ?: return 0
        return maxOf(0L, ready.epochSecond - target.latestArrival.epochSecond)
    }

    /**
     * Seconds from the connection to the next run of the same line that the way as planned still reaches. From the
     * router's alternatives when it sent them, else the stop's departures. Null when unknown or none within the hour.
     */
    suspend fun waitForNextRun(target: Target,
                               departures: (suspend (stopId: String, mode: String, from: Instant, windowSeconds: Int) -> List<StopTime>)?): Long? {
        val leg = target.outgoing
        val ready = target.readyAt ?: leg.startTime
        SmartRouting.backup(leg)?.let { b ->
            if (!b.leg.startTime.isBefore(ready)) return b.leg.startTime.epochSecond - leg.startTime.epochSecond
        }
        val stopId = leg.from.stopId ?: return null
        val deps = departures ?: return null
        val list = runCatching { deps(stopId, leg.mode, leg.startTime, WAIT_HORIZON_SECONDS) }.getOrNull() ?: return null
        val next = nextRun(list, leg, target.readyAt) ?: return null
        return next.epochSecond - leg.startTime.epochSecond
    }

    /** The first later departure of the same line in the same direction that is still reachable. */
    fun nextRun(deps: List<StopTime>, leg: Leg, readyAt: Instant?): Instant? {
        val earliest = maxOf(leg.startTime.plusSeconds(59), readyAt ?: Instant.EPOCH)
        return deps.filter { d ->
            d.tripId != leg.tripId && d.cancelled != true && d.tripCancelled != true &&
                sameLine(d, leg) && !d.departureTime.isBefore(earliest)
        }.minOfOrNull { it.departureTime }
    }

    /** Same route (by id, or by name when the feed has no id) and the same headsign. */
    fun sameLine(d: StopTime, leg: Leg): Boolean {
        val a = d.routeId; val b = leg.routeId
        val route = if (a != null && b != null) a == b
            else if (d.routeShortName != null && leg.routeShortName != null) d.routeShortName == leg.routeShortName
            else return false
        if (!route) return false
        val h = leg.headsign
        return h.isNullOrEmpty() || d.headsign == h
    }
}

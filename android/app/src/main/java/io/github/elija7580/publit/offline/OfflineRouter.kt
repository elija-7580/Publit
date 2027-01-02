// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.offline

import io.github.elija7580.publit.data.TransferTime
import kotlin.math.abs
import kotlin.math.max

/**
 * Plans routes in an [OfflinePack], without a network, as `OfflineRouter.swift`: RAPTOR (Delling, Pajor, Werneck:
 * "Round-Based Public Transit Routing"), one round per ride. A search by arrival runs the same way with time turned
 * round. Scheduled times only; walks are straight lines with a detour factor, because the file holds no streets.
 */
class OfflineRouter(val pack: OfflinePack) {
    /** A stop reached on foot from the start, or from which the destination is reached on foot. */
    data class Access(val stop: Int, val seconds: Int, val metres: Double)

    data class Query(
        val from: List<Access>,
        val to: List<Access>,
        /** Seconds since 1970: leaving from (or, `arriveBy`, arriving until) then. */
        val time: Long,
        val arriveBy: Boolean = false,
        val maxTransfers: Int = 6,
        /** Allowed modes by their place in `OfflinePack.MODES`; null = all. */
        val modes: Set<Int>? = null,
        /** Seconds between getting off and the next ride, at least ([TransferTime]). */
        val minTransfer: Int = TransferTime.MINIMUM_MINUTES * 60,
        /** Seconds of walking per metre as the crow flies. */
        val pace: Double = pace(null),
        /** Only journeys that are over this many seconds after the time asked (searching by arrival: begin before it). */
        val within: Int? = null,
    )

    /** A ride: a trip of a pattern on a day, from one of its calls to a later one. */
    data class Ride(val pattern: Int, val trip: Int, val day: Int, val board: Int, val alight: Int)

    /** `departure` and `arrival`: leaving the start and reaching the destination, seconds since 1970. */
    data class Journey(val access: Access, val rides: List<Ride>, val egress: Access, val departure: Long, val arrival: Long)

    // Times

    /** Arrival (0) or departure (1) at a call, seconds after the trip's service day began. */
    private fun seconds(trip: Int, position: Int, departure: Int): Int =
        pack.tripStart[trip] + pack.profiles[pack.tripProfile[trip] + 2 * position + departure] * OfflinePack.UNIT

    fun arrival(r: Ride): Long = pack.startOfDay(r.day) + seconds(r.trip, r.alight, 0)
    fun departure(r: Ride): Long = pack.startOfDay(r.day) + seconds(r.trip, r.board, 1)

    /** Rendering and searching must reserve the same time for a walk, even with no change margin. */
    private fun walk(edge: Int, pace: Double) = max(60, (pack.transferMetres[edge] * pace).toInt())

    fun transfer(from: Int, to: Int, pace: Double): Int? {
        if (from == to) return 0
        // Older files could list a walk only in the reverse direction, or differ by one metre.
        fun oneWay(a: Int, b: Int): Int? {
            for (c in pack.transferStart[a] until pack.transferStart[a + 1]) if (pack.transferStop[c] == b) return walk(c, pace)
            return null
        }
        val forward = oneWay(from, to)
        val backward = oneWay(to, from)
        return if (forward != null && backward != null) minOf(forward, backward) else forward ?: backward
    }

    /** The last 24:xx / 48:xx trips are still valid beyond the final service date. Only at that
     * boundary inspect actual services, so an expired file cannot answer a later "arrive by" query. */
    fun covers(time: Long, day: Int): Boolean {
        if (pack.covers(day)) return true
        if (day <= pack.lastServiceDay || day - pack.lastServiceDay > pack.previousServiceDays || pack.lastServiceDay < 0) return false
        for (d in max(0, day - pack.previousServiceDays)..pack.lastServiceDay) {
            val since = time - pack.startOfDay(d)
            for (p in 0 until pack.patternCount) {
                val last = pack.patternStops[p + 1] - pack.patternStops[p] - 1
                if (last < 0) continue
                for (t in pack.patternTrips[p + 1] - 1 downTo pack.patternTrips[p]) {
                    if (seconds(t, last, 0) < since) break
                    if (pack.runs(pack.tripService[t], d)) return true
                }
            }
        }
        return false
    }

    // Search

    private class Day(val day: Int, val start: Int)

    /** How stops were reached: by a ride (boarded at a stop reached as in `parent`) or, `pattern` < 0, from the start. */
    private class Labels {
        private var data = IntArray(WIDTH * 1024)
        var count = 0
            private set

        fun add(parent: Int, pattern: Int, trip: Int, day: Int, board: Int, alight: Int, access: Int, slot: Int = -1): Int {
            val at = (if (slot >= 0) slot else count) * WIDTH
            if (at + WIDTH > data.size) data = data.copyOf(data.size * 2)
            data[at] = parent; data[at + 1] = pattern; data[at + 2] = trip; data[at + 3] = day
            data[at + 4] = board; data[at + 5] = alight; data[at + 6] = access
            return if (slot >= 0) slot else count++
        }

        fun parent(i: Int) = data[i * WIDTH]
        fun access(i: Int) = data[i * WIDTH + 6]
        fun isRide(i: Int) = data[i * WIDTH + 1] >= 0
        fun ride(i: Int): Ride { val at = i * WIDTH; return Ride(data[at + 1], data[at + 2], data[at + 3], data[at + 4], data[at + 5]) }

        private companion object { const val WIDTH = 7 }
    }

    /** A list of numbers without boxes. */
    private class Numbers {
        private var data = IntArray(256)
        var size = 0
            private set
        operator fun get(i: Int) = data[i]
        fun add(v: Int) { if (size == data.size) data = data.copyOf(size * 2); data[size++] = v }
        fun clear() { size = 0 }
    }

    private class Hit(val label: Int, val target: Int)

    /**
     * The best journeys for the time asked, one per number of rides that arrives earlier than fewer rides do
     * (searching by arrival: leaves later).
     */
    fun search(q: Query, daysAhead: Int = 0): List<Journey> = search(q, Scratch(pack), daysAhead)

    // One workspace per page, never shared across callers. The reverse lookups for the best
    // departures reuse the same arrays and only reset the stops reached in the previous pass.
    private class StopBlock {
        val arrived = IntArray(256) { FAR }
        val ready = IntArray(256) { FAR }
        val readyLabel = IntArray(256)
        val reachedLabel = IntArray(256) { -1 }
        val toWalk = IntArray(256) { -1 }
        val isMarked = BooleanArray(256)
    }

    private class Scratch(pack: OfflinePack) {
        // The high bits select a block. Only the blocks visited by this page need time labels.
        private val blocks = arrayOfNulls<StopBlock>((pack.stopCount + 255) ushr 8)
        val queued = IntArray(pack.patternCount) { -1 }
        private val touched = Numbers()

        fun block(s: Int): StopBlock {
            val b = s ushr 8
            return blocks[b] ?: StopBlock().also { blocks[b] = it }
        }

        fun touch(s: Int, block: StopBlock) {
            val i = s and 255
            if (block.arrived[i] == FAR && block.ready[i] == FAR) touched.add(s)
        }

        fun reset() {
            // Each round clears queued. The last one leaves reachedLabel. readyLabel is written with ready.
            for (i in 0 until touched.size) {
                val s = touched[i]
                val block = block(s)
                val j = s and 255
                block.arrived[j] = FAR
                block.ready[j] = FAR
                block.reachedLabel[j] = -1
                block.isMarked[j] = false
            }
            touched.clear()
        }
    }

    private fun search(q: Query, work: Scratch, daysAhead: Int = 0): List<Journey> {
        // Time runs backwards for "arrive by": every time is negated, the calls of a pattern are read from the end.
        val back = q.arriveBy
        val today = pack.day(q.time)
        if (q.within == null && !covers(q.time, today)) return emptyList()
        // Include multi-day trips and tomorrow's service: 00:xx can fall tonight at a clock or time-zone change.
        val lo = max(0, today - max(pack.previousServiceDays, if (back) daysAhead else 0))
        val hi = minOf(pack.lastServiceDay, today + if (back) 1 else max(1, daysAhead))
        if (lo > hi) return emptyList()
        val days = (lo..hi).map { Day(it, (pack.startOfDay(it) - q.time).toInt()) }
            .let { if (back) it.asReversed() else it }
        val gap = (1 until days.size).minOfOrNull { abs(days[it].start - days[it - 1].start) } ?: Int.MAX_VALUE

        val labels = Labels()
        val sources = if (back) q.to else q.from
        val targets = if (back) q.from else q.to
        targets.forEachIndexed { i, t ->
            val toWalk = work.block(t.stop).toWalk
            val j = t.stop and 255
            if (toWalk[j] < 0 || t.seconds < targets[toWalk[j]].seconds) toWalk[j] = i
        }

        val marked = Numbers()
        sources.forEachIndexed { i, a ->
            val block = work.block(a.stop)
            val j = a.stop and 255
            if (a.seconds < block.ready[j]) {
                work.touch(a.stop, block)
                block.ready[j] = a.seconds
                block.readyLabel[j] = labels.add(-1, -1, -1, 0, 0, 0, i)
                if (!block.isMarked[j]) { block.isMarked[j] = true; marked.add(a.stop) }
            }
        }

        /** Time at a call in the direction of the search, relative to the time asked. */
        fun time(start: Int, trip: Int, position: Int, leaving: Boolean): Int =
            // Backwards, a ride is "boarded" where it arrives.
            if (back) -(start + seconds(trip, position, if (leaving) 0 else 1)) else start + seconds(trip, position, if (leaving) 1 else 0)

        var best = q.within?.let { it + 1 } ?: FAR
        val found = ArrayList<Hit>()
        val queued = work.queued
        val patterns = Numbers()
        val reached = Numbers()
        val next = Trip()
        var lastPatterns = BooleanArray(0)
        for (round in 0..max(0, q.maxTransfers)) {
            // Patterns that call at a stop reached in the last round, each from its earliest such call.
            patterns.clear()
            for (m in 0 until marked.size) {
                val s = marked[m]
                for (c in pack.stopCalls[s] until pack.stopCalls[s + 1]) {
                    val p = pack.atPattern[c]
                    if (lastPatterns.isNotEmpty() && !lastPatterns[p]) continue
                    val position = if (back) pack.patternStops[p + 1] - pack.patternStops[p] - 1 - pack.atPosition[c] else pack.atPosition[c]
                    if (queued[p] < 0) {
                        if (q.modes != null && pack.routeMode[pack.patternRoute[p]] !in q.modes) continue
                        queued[p] = position
                        patterns.add(p)
                    } else if (position < queued[p]) queued[p] = position
                }
            }
            if (patterns.size == 0) break

            reached.clear()
            var roundBest: Hit? = null
            for (x in 0 until patterns.size) {
                val p = patterns[x]
                val first = pack.patternStops[p]
                val calls = pack.patternStops[p + 1] - first
                val from = queued[p]
                queued[p] = -1
                // The builder excludes overtaking *within* a service day. Across midnight, an express
                // starting today can pass yesterday's 24:xx bus. Keep separate scans only for overlapping spans.
                val firstTrip = pack.patternTrips[p]
                val end = pack.patternTrips[p + 1]
                if (firstTrip >= end || from >= calls - 1) continue
                val begin = pack.tripStart[firstTrip]
                val finish = seconds(end - 1, calls - 1, 0)
                val separate = finish - begin >= gap
                for (index in 0 until (if (separate) days.size else 1)) {
                    if (separate) {
                        val start = days[index].start
                        if (if (back) start + begin > 0 || -(start + finish) >= best else start + finish < 0 || start + begin >= best) continue
                    }
                    var trip = -1; var tripStart = 0; var tripDay = 0; var boarded = 0; var parent = -1
                    for (i in from until calls) {
                        val position = if (back) calls - 1 - i else i
                        val s = pack.callStop[first + position]
                        val block = work.block(s)
                        val j = s and 255
                        val flags = pack.callFlags[first + position]
                        if (trip >= 0 && flags and (if (back) 1 else 2) == 0) {
                            val t = time(tripStart, trip, position, leaving = false)
                            if (t < block.arrived[j] && t < best) {
                                work.touch(s, block)
                                block.arrived[j] = t
                                // Parents always belong to earlier rounds. Reuse this round's slot on improvement.
                                val label = labels.add(parent, p, trip, tripDay, if (back) position else boarded,
                                    if (back) boarded else position, -1, block.reachedLabel[j])
                                if (block.reachedLabel[j] < 0) reached.add(s)
                                block.reachedLabel[j] = label
                                val k = block.toWalk[j]
                                if (k >= 0 && t + targets[k].seconds < best) {
                                    best = t + targets[k].seconds
                                    roundBest = Hit(label, k)
                                }
                            }
                        }
                        // An earlier trip of the same pattern, from here on.
                        if (block.isMarked[j] && i < calls - 1 && flags and (if (back) 2 else 1) == 0 && block.ready[j] < best &&
                            (trip < 0 || block.ready[j] <= time(tripStart, trip, position, leaving = true)) &&
                            earliest(p, position, block.ready[j], best, days, if (separate) index else -1, back, next) &&
                            // Equal departure times can still have different downstream arrivals.
                            (trip < 0 || next.time < time(tripStart, trip, position, leaving = true) ||
                                (next.day == tripDay && (if (back) next.trip > trip else next.trip < trip)))) {
                            trip = next.trip; tripStart = next.start; tripDay = next.day; boarded = position
                            parent = block.readyLabel[j]
                        }
                    }
                }
            }
            roundBest?.let { found += it }

            if (round >= q.maxTransfers) break

            // With one ride left only patterns serving a target can finish. Retain every call
            // and walk to them, preserving marked-stop order and ties in both directions.
            val lastBoard = if (round + 1 == q.maxTransfers) BooleanArray(pack.stopCount) else null
            if (lastBoard != null) {
                lastPatterns = BooleanArray(pack.patternCount)
                for (target in targets) {
                    for (c in pack.stopCalls[target.stop] until pack.stopCalls[target.stop + 1]) {
                        val p = pack.atPattern[c]
                        if (lastPatterns[p]) continue
                        lastPatterns[p] = true
                        for (j in pack.patternStops[p] until pack.patternStops[p + 1]) lastBoard[pack.callStop[j]] = true
                    }
                }
            }

            // Changing: at the same stop, or on foot to one nearby.
            for (m in 0 until marked.size) {
                val s = marked[m]
                work.block(s).isMarked[s and 255] = false
            }
            marked.clear()
            for (x in 0 until reached.size) {
                val s = reached[x]
                val block = work.block(s)
                val j = s and 255
                val label = block.reachedLabel[j]
                block.reachedLabel[j] = -1
                val t = block.arrived[j]
                fun reach(other: Int, at: Int) {
                    val dest = work.block(other)
                    val pos = other and 255
                    if (at >= dest.ready[pos] || at >= best || (lastBoard != null && !lastBoard[other])) return
                    work.touch(other, dest)
                    dest.ready[pos] = at
                    dest.readyLabel[pos] = label
                    if (!dest.isMarked[pos]) { dest.isMarked[pos] = true; marked.add(other) }
                }
                reach(s, t + max(0, q.minTransfer))
                for (c in pack.transferStart[s] until pack.transferStart[s + 1]) {
                    reach(pack.transferStop[c], t + max(q.minTransfer, walk(c, q.pace)))
                }
            }
            if (marked.size == 0) break
        }

        for (t in targets) work.block(t.stop).toWalk[t.stop and 255] = -1
        work.reset()
        return found.mapNotNull { hit ->
            val rides = ArrayList<Ride>()
            var at = hit.label
            while (at >= 0 && labels.isRide(at)) { rides += labels.ride(at); at = labels.parent(at) }
            if (at < 0 || rides.isEmpty()) return@mapNotNull null
            if (!back) rides.reverse()
            val source = sources[labels.access(at)]
            val access = if (back) targets[hit.target] else source
            val egress = if (back) source else targets[hit.target]
            Journey(access, rides, egress, departure(rides.first()) - access.seconds, arrival(rides.last()) + egress.seconds)
        }
    }

    /** A trip on a day and when it can be boarded; filled in by [earliest]. */
    private class Trip { var trip = 0; var day = 0; var start = 0; var time = 0 }

    /** The first trip of a pattern that can be boarded at a call from `notBefore` on (backwards: the last to arrive there). */
    private fun earliest(p: Int, position: Int, notBefore: Int, before: Int, days: List<Day>, index: Int, back: Boolean, into: Trip): Boolean {
        val first = pack.patternTrips[p]
        val count = pack.patternTrips[p + 1] - first
        for (x in (if (index < 0) days.indices else index..index)) {
            val d = days[x]
            fun time(k: Int): Int =
                if (back) -(d.start + seconds(first + count - 1 - k, position, 0)) else d.start + seconds(first + k, position, 1)
            if (count > 1 && time(count - 1) < notBefore) continue
            var low = 0
            var high = count
            while (low < high) {
                val mid = (low + high) / 2
                if (time(mid) < notBefore) low = mid + 1 else high = mid
            }
            while (low < count) {
                val t = time(low)
                // Later boardings cannot improve the answer in this monotone scan.
                if (t >= before) return false
                val trip = if (back) first + count - 1 - low else first + low
                if (pack.runs(pack.tripService[trip], d.day)) {
                    into.trip = trip; into.day = d.day; into.start = d.start; into.time = t
                    return true
                }
                low++
            }
        }
        return false
    }

    /** The trips of a pattern that leave a call from `time` on, on one service day, in order, with their times. */
    fun trips(p: Int, position: Int, day: Int, dayStart: Long, from: Long): Sequence<Pair<Int, Long>> {
        val end = pack.patternTrips[p + 1]
        var low = pack.patternTrips[p]
        var high = end
        while (low < high) {
            val mid = (low + high) / 2
            if (dayStart + seconds(mid, position, 1) < from) low = mid + 1 else high = mid
        }
        return (low until end).asSequence().filter { pack.runs(pack.tripService[it], day) }.map { it to dayStart + seconds(it, position, 1) }
    }

    // List

    /** A page of connections, and where the pages before and after it go on. */
    class Page(
        val journeys: List<Journey>,
        /** Everything leaving after (searching by arrival: arriving before) this time is still to be found. */
        val frontier: Long,
        /** The first journey's arrival (searching by arrival: departure); the page on the other side starts from it. */
        val edge: Long?,
    )

    /**
     * Connections from the time asked on (arriving by it: before it), without ones another beats: complete up to
     * the page's `frontier`. Where nothing runs for a while (a village at the weekend) the search goes on a few days.
     * Across a large country one search takes a while: after `patience` milliseconds the page ends with what it has,
     * and the next page goes on from there.
     */
    fun list(q: Query, count: Int = 5, daysAhead: Int = 3, patience: Long = 3000): Page {
        val began = System.nanoTime()
        val work = Scratch(pack)
        var frontier = q.time
        var edge: Long? = null
        var all = emptyList<Journey>()
        var step = q
        for (i in 0 until count * 4) {
            val iteration = System.nanoTime()
            var hits = search(step, work)
            // Do not advance the start: the first leg might leave tonight and connect after the gap.
            if (hits.isEmpty() && all.isEmpty() && daysAhead > (if (q.arriveBy) pack.previousServiceDays else 1)) {
                hits = search(step, work, daysAhead)
            }
            if (hits.isEmpty()) break
            if (edge == null) edge = if (q.arriveBy) hits.maxOf { it.departure } else hits.minOf { it.arrival }
            val tight = hits.map { tightened(it, step, work) }
            step = step.copy(time = if (q.arriveBy) tight.maxOf { it.arrival } - 1 else tight.minOf { it.departure } + 1)
            frontier = step.time
            all = best(all + tight)
            val enough = ready(all, step).size
            if (enough >= count) break
            // Reserve the last iteration’s cost before starting another group of reverse searches.
            val now = System.nanoTime()
            if (enough > 0 && (abs(step.time - q.time) > 24 * 3600 || (now - began) + (now - iteration) >= patience * 1_000_000)) break
        }
        return Page(ready(all, step).sortedWith(compareBy({ it.departure }, { it.arrival })), frontier, edge)
    }

    /** The journeys nothing found later can come before: one far beyond the time searched so far would leave a gap. */
    private fun ready(all: List<Journey>, step: Query) = all.filter { if (step.arriveBy) it.arrival > step.time else it.departure < step.time }

    /** The same arrival with the latest departure (no waiting that could be spent at home), and the other way round. */
    private fun tightened(j: Journey, q: Query, work: Scratch): Journey {
        val other = q.copy(arriveBy = !q.arriveBy, time = if (q.arriveBy) j.departure else j.arrival, maxTransfers = j.rides.size - 1,
            within = (j.arrival - j.departure).toInt())
        val options = search(other, work).filter { if (q.arriveBy) it.arrival <= j.arrival else it.departure >= j.departure }
        return (if (q.arriveBy) options.minByOrNull { it.arrival } else options.maxByOrNull { it.departure }) ?: j
    }

    companion object {
        private const val FAR = Int.MAX_VALUE / 4

        /** An extra change has to win at least this much. */
        private const val WORTH_A_CHANGE = 120

        /** Streets are longer than the crow flies. */
        const val DETOUR = 1.3

        fun pace(speed: Double?): Double = DETOUR / (speed?.takeIf { it > 0.3 } ?: 1.2)

        /**
         * Without journeys another one beats: leaves no earlier and arrives no later, where fewer rides may take a
         * little longer ([WORTH_A_CHANGE] per ride).
         */
        fun best(list: List<Journey>): List<Journey> {
            fun beats(a: Journey, b: Journey): Boolean {
                if (a.rides.size > b.rides.size) return false
                val slack = (b.rides.size - a.rides.size) * WORTH_A_CHANGE
                return a.departure >= b.departure - slack && a.arrival <= b.arrival + slack
            }
            val kept = ArrayList<Journey>()
            for (j in list) {
                if (kept.any { beats(it, j) }) continue
                kept.removeAll { beats(j, it) }
                kept += j
            }
            return kept
        }
    }
}

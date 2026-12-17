// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import java.time.Instant
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * Proactive rerouting (#446, port of iOS `Reroute`): while a trip runs, the rest of it is checked again with every
 * live refresh. When a ride ahead is cancelled, a change is unlikely to work, or the trip arrives clearly later than
 * planned, Publit looks for another way from the upcoming stops (the change stop, and stops of the ride you are on,
 * so getting off earlier counts too) and offers the best one with its arrival time and the reason. "Switch" takes it,
 * "Keep my trip" dismisses it; a cooldown keeps it from nagging.
 */
object Reroute {
    const val ENABLED = "proactiveReroute"
    val isEnabled get() = SmartRouting.prefs?.getBoolean(ENABLED, true) ?: true

    const val LATE_MINUTES = 5
    const val MUST_SAVE_MINUTES = 3
    const val RENOTIFY_AFTER = 10 * 60L
    const val CLEARLY_BETTER = 5 * 60L
    const val QUIET_AFTER_DISMISS = 15 * 60L
    const val SEARCH_EVERY = 3 * 60L
    const val PLATFORM_SECONDS = 120L
    const val MAX_GET_OFF_STOPS = 2

    sealed class Reason {
        data class Cancelled(val stop: String) : Reason()
        data class AtRisk(val stop: String) : Reason()
        data class Late(val minutes: Int) : Reason()
    }

    /** Where a new way may start: a stop ahead (on time to get there) or where you are now. */
    data class Origin(val name: String, val lat: Double, val lon: Double, val stopId: String?, val time: Instant, val getOff: Boolean = false) {
        val coordinate get() = LatLon(lat, lon)
    }

    data class Suggestion(val tripId: String, val reason: Reason, val origin: Origin, val option: Itinerary, val foundAt: Instant) {
        val key get() = option.routeKey
    }

    /** The first reason ahead to look for another way, and the change it concerns (null for a late trip). */
    fun reason(it: Itinerary, changes: List<SmartRouting.Change>, now: Instant): Pair<Reason, SmartRouting.Change?>? {
        val ahead = changes.filter { c -> c.source != SmartRouting.Change.Source.ThroughRun && c.outgoing.startTime > now }
        ahead.firstOrNull { c -> ChangeWatch.isCancelled(c) }?.let { c -> return Reason.Cancelled(c.stopName) to c }
        ahead.firstOrNull { c -> c.chance < ChangeWatch.THRESHOLD && ChangeWatch.gotWorse(c) }?.let { c -> return Reason.AtRisk(c.stopName) to c }
        it.transitLegs.firstOrNull { l -> l.cancelled == true && l.startTime > now }?.let { l -> return Reason.Cancelled(l.from.name) to null }
        val last = it.legs.lastOrNull() ?: return null
        if (last.endTime <= now || it.transitLegs.none { l -> l.endTime > now }) return null
        val late = ((last.endTime.epochSecond - last.scheduledEnd.epochSecond) / 60.0).roundToInt()
        return if (late >= LATE_MINUTES) Reason.Late(late) to null else null
    }

    private fun stop(p: Place, at: Instant, getOff: Boolean) = Origin(p.name, p.lat, p.lon, p.parentId ?: p.stopId, at, getOff)

    private fun getOffStops(leg: Leg, now: Instant): List<Origin> {
        val soon = now.plusSeconds(PLATFORM_SECONDS)
        val ahead = leg.intermediateStops.orEmpty().filter { p -> p.cancelled != true && (p.arrival ?: p.scheduledArrival)?.let { t -> t > soon } == true }
        if (ahead.isEmpty()) return emptyList()
        return listOf(0, ahead.size / 2).distinct().sorted().take(MAX_GET_OFF_STOPS).mapNotNull { i ->
            val p = ahead[i]
            (p.arrival ?: p.scheduledArrival)?.let { t -> stop(p, t.plusSeconds(60), true) }
        }
    }

    /** Where to search from: see iOS `Reroute.origins`. */
    fun origins(it: Itinerary, problem: SmartRouting.Change?, here: LatLon?, now: Instant): List<Origin> {
        val out = mutableListOf<Origin>()
        if (problem != null) {
            val walk = maxOf(PLATFORM_SECONDS, problem.walkSeconds / 2L)
            val t = problem.incoming.endTime.plusSeconds(walk)
            out += stop(problem.incoming.to, if (t > now) t else now, false)
            if (problem.incoming.endTime > now) out += getOffStops(problem.incoming, now)
            return out
        }
        val ride = it.transitLegs.firstOrNull { l -> l.startTime <= now && l.endTime > now }
        if (ride != null) {
            out += getOffStops(ride, now).take(1)
            val last = it.transitLegs.lastOrNull()
            val isLast = last == null || (last.tripId == ride.tripId && last.startTime == ride.startTime)
            if (!isLast) out += stop(ride.to, ride.endTime.plusSeconds(PLATFORM_SECONDS), false)
        } else {
            val next = it.transitLegs.firstOrNull()
            if (next != null && next.startTime > now) {
                out += if (here != null) Origin(L10n.t("Current location"), here.lat, here.lon, null, now) else stop(next.from, now, false)
            }
        }
        return out
    }

    fun same(a: Leg, b: Leg): Boolean {
        if (a.tripId != null && a.tripId == b.tripId) return true
        return a.routeShortName == b.routeShortName && a.from.stationId == b.from.stationId &&
            abs((a.scheduledStartTime ?: a.startTime).epochSecond - (b.scheduledStartTime ?: b.startTime).epochSecond) < 60
    }

    /** The best way among the search results (see iOS `Reroute.pick`). */
    fun pick(results: List<Pair<Origin, List<Itinerary>>>, current: Itinerary, reason: Reason, avoid: Leg?, now: Instant): Pair<Origin, Itinerary>? {
        val currentKey = current.routeKey
        var best: Pair<Origin, Itinerary>? = null
        for ((origin, options) in results) for (o in options) {
            val first = o.transitLegs.firstOrNull() ?: continue
            if (o.isCancelled || o.routeKey == currentKey || first.startTime < origin.time.minusSeconds(60) || first.startTime <= now) continue
            if (avoid != null && o.transitLegs.any { same(it, avoid) }) continue
            if (reason is Reason.Late && o.endTime > current.endTime.minusSeconds(MUST_SAVE_MINUTES * 60L)) continue
            val b = best
            if (b != null) {
                val earlier = o.endTime < b.second.endTime.minusSeconds(30)
                val tie = abs(o.endTime.epochSecond - b.second.endTime.epochSecond) <= 30
                val fewer = o.transfers < b.second.transfers || (o.transfers == b.second.transfers && !origin.getOff && b.first.getOff)
                if (!(earlier || (tie && fewer))) continue
            }
            best = origin to o
        }
        return best
    }

    @Serializable
    data class Memory(val arrival: Long, val at: Long, val key: String, val dismissedAt: Long? = null)

    /** Whether to offer a way now, given what was offered (and maybe dismissed) before for this trip. */
    fun shouldOffer(arrival: Instant, key: String, memory: Memory?, now: Instant): Boolean {
        val m = memory ?: return true
        val clearly = arrival.epochSecond <= m.arrival - CLEARLY_BETTER
        m.dismissedAt?.let { d -> return now.epochSecond - d >= QUIET_AFTER_DISMISS && clearly }
        if (key == m.key) return false
        return clearly || now.epochSecond - m.at >= RENOTIFY_AFTER
    }

    fun title(r: Reason): String = when (r) {
        is Reason.Cancelled -> L10n.f("Your connection at %@ is cancelled", r.stop)
        is Reason.AtRisk -> L10n.f("Your change at %@ is unlikely", r.stop)
        is Reason.Late -> L10n.f("Your trip runs %lld min late", r.minutes)
    }

    fun body(s: Suggestion): String {
        val o = s.option
        val first = o.transitLegs.firstOrNull()
        val line = first?.lineName ?: L10n.t("Walk")
        val dep = Fmt.time(first?.startTime ?: o.startTime, first?.from?.tz)
        val arr = Fmt.time(o.endTime, o.legs.lastOrNull()?.to?.tz)
        return if (s.origin.getOff) L10n.f("Get off at %@: %@ at %@, arrive %@.", s.origin.name, line, dep, arr)
        else L10n.f("Better: %@ at %@ from %@, arrive %@.", line, dep, first?.from?.name ?: s.origin.name, arr)
    }

    private const val MEMORY = "rerouteMemory"
    private val json = Json { ignoreUnknownKeys = true }
    private val memSer = MapSerializer(String.serializer(), Memory.serializer())

    private fun memories(): Map<String, Memory> =
        SmartRouting.prefs?.getString(MEMORY, null)?.let { runCatching { json.decodeFromString(memSer, it) }.getOrNull() } ?: emptyMap()

    fun memory(tripId: String): Memory? = memories()[tripId]

    fun remember(tripId: String, m: Memory?) {
        val all = memories().toMutableMap()
        if (m == null) all.remove(tripId) else all[tripId] = m
        val kept = all.entries.sortedBy { it.value.at }.takeLast(30).associate { it.key to it.value }
        SmartRouting.prefs?.edit()?.putString(MEMORY, json.encodeToString(memSer, kept))?.apply()
    }
}

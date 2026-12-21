// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import android.content.SharedPreferences
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.format.TextStyle
import java.util.Locale
import kotlin.math.roundToInt

/**
 * Smart Commute (#444, iOS `Commute`): a saved connection you ride on set weekdays to arrive by a set time. Publit finds
 * the connection for each of those mornings, says when to leave and tells you when it is late or cancelled.
 * Weekdays as on iOS: 1 = Sunday … 7 = Saturday. Kept on the device only.
 */
@Serializable
data class Commute(
    val weekdays: Set<Int>,
    /** The commute's time (minutes after midnight): arrive by it, or with [departs] leave at it. */
    val arriveBy: Int,
    val alerts: Boolean = true,
    /** The time is when you leave ("Depart at", Elijá 21.12.2026: not only arriving). */
    val departs: Boolean = false,
    /** The line of the first ride you take ("U1"); null = any. Publit prefers connections with it. */
    val line: String? = null,
) {
    val hour: Int get() = arriveBy / 60
    val minute: Int get() = arriveBy % 60

    companion object {
        val WORKDAYS = setOf(2, 3, 4, 5, 6)
        /** iOS weekday of a Java day (Monday = 2 … Sunday = 1). */
        fun weekday(d: DayOfWeek): Int = d.value % 7 + 1
    }
}

object CommuteSchedule {
    /** From this long before the arrival time the commute is "on". */
    const val WINDOW_SECONDS = 2 * 3600L
    /** "Leave" comes this long before leaving. */
    const val LEAVE_LEAD_SECONDS = 10 * 60L
    /** Publit plans the next commute this far ahead (the evening before a morning commute), so "Leave at …" is set
     *  early and the card on Nearby can show it, even when the app does not open in the morning. */
    const val LOOK_AHEAD_SECONDS = 18 * 3600L
    /** Within the window, a new search at most this often. */
    const val RECHECK_SECONDS = 2 * 60L

    fun arrival(c: Commute, day: LocalDate, zone: ZoneId = ZoneId.systemDefault()): Instant =
        day.atTime(LocalTime.of(c.hour, c.minute)).atZone(zone).toInstant()

    /** The next arrival time still ahead of [now] on one of the commute's weekdays (within a week). */
    fun next(c: Commute, now: Instant, zone: ZoneId = ZoneId.systemDefault()): Instant? {
        if (c.weekdays.isEmpty()) return null
        val today = now.atZone(zone).toLocalDate()
        for (offset in 0L..7L) {
            val day = today.plusDays(offset)
            if (Commute.weekday(day.dayOfWeek) !in c.weekdays) continue
            val at = arrival(c, day, zone)
            if (at > now) return at
        }
        return null
    }

    /** The arrival time when the commute is on now (at most two hours ahead), else null. */
    fun active(c: Commute, now: Instant, zone: ZoneId = ZoneId.systemDefault()): Instant? =
        next(c, now, zone)?.takeIf { it.epochSecond - now.epochSecond <= WINDOW_SECONDS }

    /** The next arrival time when it is at most [LOOK_AHEAD_SECONDS] away, else null. */
    fun upcoming(c: Commute, now: Instant, zone: ZoneId = ZoneId.systemDefault()): Instant? =
        next(c, now, zone)?.takeIf { it.epochSecond - now.epochSecond <= LOOK_AHEAD_SECONDS }

    /** Whether a new search is worth it: the first look at a commute day, then again only within the two-hour window,
     *  at most every [RECHECK_SECONDS], and not once the ride is gone (iOS `needsSearch`). */
    fun needsSearch(snap: CommuteSnapshot?, target: Instant, now: Instant): Boolean {
        if (snap == null || snap.target != target) return true
        if (snap.departure < now.minusSeconds(60)) return false
        if (target.epochSecond - now.epochSecond > WINDOW_SECONDS) return false
        val checked = snap.checked
        return checked == null || now.epochSecond - checked.epochSecond >= RECHECK_SECONDS
    }

    /** The commute for the card on Nearby: of the planned ones not gone yet, the one you leave for first. */
    fun card(snapshots: Map<String, CommuteSnapshot>, ids: Set<String>, now: Instant): Pair<String, CommuteSnapshot>? =
        snapshots.entries.filter { (id, s) -> id in ids && s.departure > now.minusSeconds(60) && s.target.epochSecond - now.epochSecond <= LOOK_AHEAD_SECONDS }
            .minByOrNull { it.value.leave }?.let { it.key to it.value }

    /** "Mon–Fri", "Every day", "Sat, Sun" … Monday first. */
    fun weekdaysText(days: Set<Int>, locale: Locale = Locale.getDefault()): String = when {
        days.size == 7 -> L10n.t("Every day")
        days == Commute.WORKDAYS -> L10n.t("Mon–Fri")
        else -> DayOfWeek.entries.filter { Commute.weekday(it) in days }.joinToString(", ") { it.getDisplayName(TextStyle.SHORT, locale) }
    }

    /** "Mon–Fri · arrive 8:30", "Mon–Fri · leave 7:45 · U1". */
    fun summary(c: Commute, zone: ZoneId = ZoneId.systemDefault()): String =
        listOfNotNull(weekdaysText(c.weekdays), L10n.f(if (c.departs) "leave %@" else "arrive %@", Fmt.time(arrival(c, LocalDate.now(zone), zone))), c.line)
            .joinToString(" · ")

    /** The connection to take for [c] at [target] (iOS `best(_:commute:target:now:)`): with "Depart at" the first leaving at that
     *  time or later, else the last arriving in time; connections on the commute's line first, when one is set. */
    fun best(routes: List<Itinerary>, c: Commute, target: Instant, now: Instant): Itinerary? {
        fun pick(list: List<Itinerary>): Itinerary? =
            if (!c.departs) best(list, target, now)
            else list.filter { !it.isCancelled && it.startTime >= target.minusSeconds(60) && it.startTime >= now.minusSeconds(60) }
                .minWithOrNull(compareBy<Itinerary> { it.startTime }.thenBy { it.transfers })
        c.line?.let { l -> pick(routes.filter { it.transitLegs.firstOrNull()?.lineName == l })?.let { return it } }
        return pick(routes)
    }

    /** Arrives by [target] (a minute of slack), leaves no earlier than [now], not cancelled; the latest leaving, then fewer changes. */
    fun best(routes: List<Itinerary>, target: Instant, now: Instant): Itinerary? =
        routes.filter { !it.isCancelled && it.endTime <= target.plusSeconds(60) && it.startTime >= now.minusSeconds(60) }
            .maxWithOrNull(compareBy<Itinerary> { it.startTime }.thenByDescending { it.transfers })
}

/** What Publit last told about today's commute (iOS `CommuteSnapshot`). */
@Serializable
data class CommuteSnapshot(
    val target: ApiInstant,
    val tripId: String? = null,
    val scheduledDeparture: ApiInstant,
    val leave: ApiInstant,
    val departure: ApiInstant,
    val arrival: ApiInstant,
    val line: String,
    val fromStop: String,
    val leaveNoticed: Boolean = false,
    val toldDelay: Int = 0,
    val toldCancelled: Boolean = false,
    /** When Publit last searched for it. */
    val checked: ApiInstant? = null,
) {
    /** Minutes the first ride leaves late (0 when on time). */
    val lateMinutes: Int get() = maxOf(0, ((departure.epochSecond - scheduledDeparture.epochSecond) / 60.0).roundToInt())
}

/** Decides what to tell about a commute after a new search (iOS `CommuteWatch`). */
object CommuteWatch {
    sealed interface Notice {
        data class Leave(val route: String) : Notice
        data class Late(val minutes: Int, val instead: String?) : Notice
        data class Cancelled(val instead: String?) : Notice
    }

    data class Outcome(val snapshot: CommuteSnapshot?, val notice: Notice?, val route: String?)

    const val LATE_MINUTES = 3

    fun snapshot(it: Itinerary, target: Instant): CommuteSnapshot? {
        val ride = it.transitLegs.firstOrNull() ?: return null
        return CommuteSnapshot(target, ride.tripId, ride.scheduledStartTime ?: ride.startTime, it.startTime, ride.startTime,
            it.endTime, ride.lineName, ride.from.name)
    }

    fun sameRide(previous: CommuteSnapshot, routes: List<Itinerary>): Itinerary? = routes.firstOrNull { it ->
        val ride = it.transitLegs.firstOrNull() ?: return@firstOrNull false
        if (previous.tripId != null && ride.tripId != null) ride.tripId == previous.tripId
        else ride.lineName == previous.line && (ride.scheduledStartTime ?: ride.startTime) == previous.scheduledDeparture
    }

    fun decide(previous: CommuteSnapshot?, routes: List<Itinerary>, target: Instant, now: Instant,
               commute: Commute = Commute(emptySet(), 0)): Outcome {
        val best = CommuteSchedule.best(routes, commute, target, now)
        if (previous == null || previous.target != target) {
            val b = best ?: return Outcome(null, null, null)
            val snap = snapshot(b, target) ?: return Outcome(null, null, null)
            return Outcome(snap.copy(leaveNoticed = true), Notice.Leave(b.id), b.id)
        }
        if (previous.departure <= now.minusSeconds(60)) return Outcome(previous, null, null)
        val same = sameRide(previous, routes)
        if (same?.isCancelled == true) {
            if (previous.toldCancelled) return Outcome(previous, null, null)
            val instead = best?.takeIf { sameRide(previous, listOf(it)) == null }
            val snap = instead?.let { snapshot(it, target)?.copy(leaveNoticed = true) } ?: previous.copy(toldCancelled = true)
            return Outcome(snap, Notice.Cancelled(instead?.id), instead?.id)
        }
        if (same == null) return Outcome(previous, null, null)
        val ride = same.transitLegs.firstOrNull() ?: return Outcome(previous, null, null)
        val late = maxOf(0, ((ride.startTime.epochSecond - (ride.scheduledStartTime ?: ride.startTime).epochSecond) / 60.0).roundToInt())
        var snap = previous.copy(departure = ride.startTime, leave = same.startTime, arrival = same.endTime)
        if (late < LATE_MINUTES || late < previous.toldDelay + LATE_MINUTES) return Outcome(snap, null, same.id)
        snap = snap.copy(toldDelay = late)
        val instead = best?.takeIf { b ->
            sameRide(previous, listOf(b)) == null && (if (commute.departs) b.endTime < same.endTime
                else same.endTime > target.plusSeconds(60) || b.startTime > same.startTime)
        }
        return Outcome(snap, Notice.Late(late, instead?.id), (instead ?: same).id)
    }
}

/** Learns regular trips from finished ones (iOS `CommuteLearning`), on the device only. */
object CommuteLearning {
    const val ENABLED = "commuteSuggestions"
    const val LOOKBACK_SECONDS = 42 * 24 * 3600L
    const val MIN_DAYS = 4
    const val SPAN_MINUTES = 60
    const val MIN_METERS = 500.0

    data class Suggestion(val key: String, val from: TravelLog.End, val to: TravelLog.End, val commute: Commute, val trips: Int)

    fun cell(lat: Double, lon: Double) = "${(lat * 400).roundToInt()},${(lon * 250).roundToInt()}"
    fun key(from: LatLon, to: LatLon) = cell(from.lat, from.lon) + ">" + cell(to.lat, to.lon)

    private fun minuteOfDay(t: Instant, zone: ZoneId): Int = t.atZone(zone).let { it.hour * 60 + it.minute }

    fun suggest(log: List<TravelLog.Entry>, skip: Set<String>, now: Instant, zone: ZoneId = ZoneId.systemDefault()): Suggestion? {
        val recent = log.filter { e ->
            val f = e.from; val t = e.to
            f != null && t != null && e.end <= now && now.epochSecond - e.end.epochSecond <= LOOKBACK_SECONDS &&
                f.coordinate.distanceTo(t.coordinate) >= MIN_METERS
        }
        val found = ArrayList<Suggestion>()
        for ((k, entries) in recent.groupBy { key(it.from!!.coordinate, it.to!!.coordinate) }) {
            if (k in skip) continue
            val cluster = densest(entries, zone) ?: continue
            val days = cluster.map { it.end.atZone(zone).toLocalDate() }.toSet()
            if (days.size < MIN_DAYS) continue
            val weekdays = cluster.map { Commute.weekday(it.end.atZone(zone).dayOfWeek) }.toSet()
            val shown = if (Commute.WORKDAYS.containsAll(weekdays) && weekdays.size >= 3) Commute.WORKDAYS else weekdays
            val minutes = cluster.map { minuteOfDay(it.end, zone) }.sorted()
            val median = minutes[minutes.size / 2]
            val arriveBy = minOf(23 * 60 + 55, (median + 4) / 5 * 5)
            val newest = cluster.maxBy { it.end }
            found += Suggestion(k, named(cluster.mapNotNull { it.from }, newest.from!!), named(cluster.mapNotNull { it.to }, newest.to!!),
                Commute(shown, arriveBy), cluster.size)
        }
        return found.maxWithOrNull(compareBy<Suggestion> { it.trips }.thenByDescending { it.key })
    }

    /** The most trips (one per day) whose arrivals lie within an hour of each other. */
    fun densest(entries: List<TravelLog.Entry>, zone: ZoneId): List<TravelLog.Entry>? {
        val perDay = LinkedHashMap<LocalDate, TravelLog.Entry>()
        for (e in entries.sortedBy { it.end }) perDay.putIfAbsent(e.end.atZone(zone).toLocalDate(), e)
        val sorted = perDay.values.sortedBy { minuteOfDay(it.end, zone) }
        var best: List<TravelLog.Entry> = emptyList()
        var lo = 0
        for (hi in sorted.indices) {
            while (minuteOfDay(sorted[hi].end, zone) - minuteOfDay(sorted[lo].end, zone) > SPAN_MINUTES) lo++
            if (hi - lo + 1 > best.size) best = sorted.subList(lo, hi + 1).toList()
        }
        return best.ifEmpty { null }
    }

    private fun named(ends: List<TravelLog.End>, newest: TravelLog.End): TravelLog.End {
        val counts = ends.map { it.name }.filter { it.isNotEmpty() }.groupingBy { it }.eachCount()
        val name = counts.entries.maxWithOrNull(compareBy<Map.Entry<String, Int>> { it.value }.thenByDescending { it.key })?.key
        return if (name != null) newest.copy(name = name) else newest
    }
}

/** Commutes per saved connection, dismissed suggestions and today's snapshots (iOS `CommuteStore`, same keys). */
class CommuteStore(private val prefs: SharedPreferences) {
    private val json = Json { ignoreUnknownKeys = true }
    private val commutesSer = MapSerializer(String.serializer(), Commute.serializer())
    private val snapsSer = MapSerializer(String.serializer(), CommuteSnapshot.serializer())

    fun commutes(): Map<String, Commute> =
        prefs.getString(COMMUTES, null)?.let { runCatching { json.decodeFromString(commutesSer, it) }.getOrNull() }.orEmpty()

    fun set(connectionId: String, commute: Commute?) {
        val all = commutes().toMutableMap()
        if (commute == null) all.remove(connectionId) else all[connectionId] = commute
        prefs.edit().putString(COMMUTES, json.encodeToString(commutesSer, all)).apply()
        saveSnapshot(connectionId, null)
    }

    fun dismissed(): Set<String> = prefs.getStringSet(DISMISSED, emptySet()).orEmpty()
    fun dismiss(key: String) { prefs.edit().putStringSet(DISMISSED, dismissed() + key).apply() }

    fun keepOnly(ids: Set<String>) { commutes().keys.filter { it !in ids }.forEach { set(it, null) } }

    fun snapshots(): Map<String, CommuteSnapshot> =
        prefs.getString(SNAPSHOTS, null)?.let { runCatching { json.decodeFromString(snapsSer, it) }.getOrNull() }.orEmpty()

    fun saveSnapshot(id: String, snap: CommuteSnapshot?) {
        val day = Instant.now().minusSeconds(24 * 3600)
        val all = snapshots().toMutableMap()
        if (snap == null) all.remove(id) else all[id] = snap
        prefs.edit().putString(SNAPSHOTS, json.encodeToString(snapsSer, all.filterValues { it.target > day })).apply()
    }

    companion object {
        const val COMMUTES = "publit.commutes.v1"
        const val DISMISSED = "publit.commuteDismissed.v1"
        const val SNAPSHOTS = "publit.commuteWatch.v1"
    }
}

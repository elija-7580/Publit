// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.LatLon
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json

/**
 * What Nearby leaves out or folds away, kept on the device only (iOS `NearbyPrefs`):
 * stops hidden for good (wish #38) and kinds of transport shown less (wish #39).
 * Routes never use any of it: Plan and "Where to now?" still find every stop and bus.
 */
object NearbyPrefs {
    const val HIDDEN_KEY = "nearbyHiddenStops"
    const val LESS_KEY = "nearbyLessModes"
    /** Stops ordered by their next departure instead of by distance (#430). */
    const val SOONEST_KEY = "nearbySoonestFirst"
    /** Only stops with a departure within so many minutes (one of [WITHIN_CHOICES]); 0 is off. */
    const val WITHIN_KEY = "nearbyWithinMinutes"
    val WITHIN_CHOICES = listOf(30, 60)

    /** A stop taken out of Nearby, with enough to list it in Settings and to find it again. */
    @Serializable
    data class HiddenStop(val id: String, val name: String, val lat: Double, val lon: Double, val stopIds: List<String> = emptyList()) {
        val coordinate: LatLon get() = LatLon(lat, lon)
        companion object {
            fun of(g: StopGroup) = HiddenStop(g.id, g.name, g.coordinate.lat, g.coordinate.lon, g.stopIds)
        }
    }

    const val HIDDEN_LINES_KEY = "nearbyHiddenLines"
    /** Stops folded to their name (wish 74): the card stays, its departures open with a tap (iOS NearbyPrefs.foldedKey). */
    const val FOLDED_KEY = "nearbyFoldedStops"

    fun folded(raw: String?): Set<String> = raw.orEmpty().split("\n").filter { it.isNotEmpty() }.toSet()

    /** Folds the stop, or opens it again; the last 200 stay remembered. */
    fun togglingFold(id: String, raw: String?): String {
        val list = raw.orEmpty().split("\n").filter { it.isNotEmpty() }.toMutableList()
        if (!list.remove(id)) list.add(id)
        return list.takeLast(200).joinToString("\n")
    }
    /** A hidden line stays hidden this far from where it was hidden: the "1" of another city is another line. */
    const val LINE_REACH = 30_000.0

    /** A line taken out of Nearby (tester feedback 12.12.2026: a citizens' bus that fills the board at home). */
    @Serializable
    data class HiddenLine(val id: String, val name: String, val lat: Double, val lon: Double) {
        val coordinate: LatLon get() = LatLon(lat, lon)
    }

    private val lineListSerializer = ListSerializer(HiddenLine.serializer())

    /** "bus|bb1": the kind of transport and the line's name without case, spaces and punctuation; null without a name. */
    fun lineKey(st: StopTime): String? {
        val name = TransitLabels.clean(st.routeShortName) ?: TransitLabels.clean(st.displayName) ?: return null
        val plain = name.lowercase().filter { it.isLetterOrDigit() }
        return if (plain.isEmpty()) null else ModeGroup.of(st.mode).raw + "|" + plain
    }

    fun hiddenLines(raw: String?): List<HiddenLine> =
        if (raw.isNullOrBlank()) emptyList() else runCatching { json.decodeFromString(lineListSerializer, raw) }.getOrDefault(emptyList())

    fun encodeLines(list: List<HiddenLine>): String = json.encodeToString(lineListSerializer, list)

    fun addingLine(st: StopTime, raw: String?): String {
        val list = hiddenLines(raw)
        val key = lineKey(st) ?: return raw.orEmpty()
        if (isHidden(st, list)) return raw.orEmpty()
        // Rounded to about 1 km: enough for the 30 km reach, without keeping the exact place (often near home).
        return encodeLines(list + HiddenLine(key, st.lineName, coarse(st.place.lat), coarse(st.place.lon)))
    }

    fun coarse(degrees: Double): Double = Math.round(degrees * 100) / 100.0

    fun removingLine(line: HiddenLine, raw: String?): String = encodeLines(hiddenLines(raw).filter { it != line })

    fun isHidden(st: StopTime, lines: List<HiddenLine>): Boolean {
        if (lines.isEmpty()) return false
        val key = lineKey(st) ?: return false
        return lines.any { it.id == key && it.coordinate.distanceTo(st.place.coordinate) <= LINE_REACH }
    }

    /** The board without the hidden lines. */
    fun visibleTimes(stopTimes: List<StopTime>, lines: List<HiddenLine>): List<StopTime> =
        if (lines.isEmpty()) stopTimes else stopTimes.filter { !isHidden(it, lines) }

    private val json = Json { ignoreUnknownKeys = true }
    private val listSerializer = ListSerializer(HiddenStop.serializer())

    fun hidden(raw: String?): List<HiddenStop> =
        if (raw.isNullOrBlank()) emptyList() else runCatching { json.decodeFromString(listSerializer, raw) }.getOrDefault(emptyList())

    fun encode(list: List<HiddenStop>): String = json.encodeToString(listSerializer, list)

    fun adding(g: StopGroup, raw: String?): String {
        val list = hidden(raw)
        return if (list.any { isSame(it, g) }) raw.orEmpty() else encode(list + HiddenStop.of(g))
    }

    fun removing(id: String, raw: String?): String = encode(hidden(raw).filter { it.id != id })

    fun less(raw: String?): Set<ModeGroup> =
        raw.orEmpty().split(",").mapNotNull { r -> ModeGroup.entries.firstOrNull { it.raw == r } }.toSet()

    fun encodeLess(less: Set<ModeGroup>): String = ModeGroup.entries.filter { it in less }.joinToString(",") { it.raw }

    /** The same stop: by ID (the group's or one of its stops), else by name within a few metres. */
    fun isSame(h: HiddenStop, g: StopGroup): Boolean {
        if (h.id == g.id) return true
        if ((h.stopIds + h.id).any { it in g.stopIds }) return true
        return StopGrouping.normalizedName(h.name) == StopGrouping.normalizedName(g.name) && h.coordinate.distanceTo(g.coordinate) <= 60
    }

    /** Nearby without the hidden stops. */
    fun visible(groups: List<StopGroup>, hidden: List<HiddenStop>): List<StopGroup> =
        if (hidden.isEmpty()) groups else groups.filter { g -> hidden.none { isSame(it, g) } }

    /** Whether every departure of the stop is of a kind shown less. */
    fun isLess(g: StopGroup, less: Set<ModeGroup>): Boolean =
        less.isNotEmpty() && g.departures.isNotEmpty() && g.departures.all { ModeGroup.of(it.mode) in less }

    /**
     * The stops in their order, those served only by kinds shown less taken out and kept apart.
     * When nothing else is left, nothing is folded away: an empty board helps nobody.
     */
    fun split(groups: List<StopGroup>, less: Set<ModeGroup>): Pair<List<StopGroup>, List<StopGroup>> {
        if (less.isEmpty()) return groups to emptyList()
        val main = groups.filter { !isLess(it, less) }
        if (main.isEmpty()) return groups to emptyList()
        return main to groups.filter { isLess(it, less) }
    }

    /** The kinds of transport leaving from a stop, in the usual order. */
    fun kinds(g: StopGroup): List<ModeGroup> {
        val present = g.departures.map { ModeGroup.of(it.mode) }.toSet()
        return ModeGroup.entries.filter { it in present }
    }

    /**
     * The stops where something leaves within [minutes], by live time where known; cancelled departures do not count.
     * Any value that is no choice means off. A stop with no known departure ahead (none loaded, or an old board
     * whose departures have all left) stays: nothing known is not "nothing leaves".
     */
    fun within(groups: List<StopGroup>, minutes: Int, now: java.time.Instant): List<StopGroup> {
        if (minutes !in WITHIN_CHOICES) return groups
        val limit = now.plusSeconds(minutes * 60L)
        return groups.filter { g ->
            val ahead = StopTime.upcoming(g.departures, now)
            ahead.isEmpty() || ahead.any { !it.isCancelled && !it.departureTime.isAfter(limit) }
        }
    }

    /** The first departure of the stop you can still walk to: no earlier than the walk from here takes (iOS `NearbyPrefs.nextCatchable`). */
    fun nextCatchable(g: StopGroup, now: java.time.Instant): java.time.Instant? {
        val d = g.distance
        val walkSeconds = if (d != null && d > AT_STOP_METERS) Reach.walkMinutes(d) * 60L else 0L
        val earliest = now.plusSeconds(walkSeconds)
        return g.departures.map { it.departureTime }.filter { !it.isBefore(earliest) }.minOrNull()
    }

    /**
     * Late at night or in the countryside: the stops where something still leaves soonest come first (#430).
     * Equal minutes go by distance; stops with nothing to catch keep their order at the end.
     */
    fun bySoonest(groups: List<StopGroup>, now: java.time.Instant): List<StopGroup> {
        val keyed = groups.mapIndexed { i, g -> Triple(i, g, nextCatchable(g, now)?.epochSecond?.div(60)) }
        return keyed.sortedWith(compareBy<Triple<Int, StopGroup, Long?>>({ it.third == null }, { it.third ?: 0L },
            { it.second.distance ?: Double.MAX_VALUE }, { it.first })).map { it.second }
    }

    /** Within this distance you are at the stop: no walk (iOS `Reach.atStopMeters`). */
    const val AT_STOP_METERS = 50.0
}

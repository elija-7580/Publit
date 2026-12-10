// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import kotlinx.serialization.Serializable
import java.time.DayOfWeek
import java.time.Instant
import java.time.ZoneId

/**
 * A saved bike or scooter dock (the dock kind of a favourite, iOS `SavedDock`). It lives in [FavoritesStore] beside the
 * saved stops, under its own key, so a dock never shows as a stop with departures or as a place to route to. [key] is the
 * map's durable dock key (`dock:{agencyGlobalId}:{stationId}`), which outlives a database reset that changes the dock's
 * number. Stored on this phone only: the account sync carries stops, not docks (10.12.2026).
 */
@Serializable
data class SavedDock(
    val key: String,
    val name: String,
    val lat: Double,
    val lon: Double,
    /** What the dock holds when it was saved (GBFS `form_factor`); the live answer's own wins once it is in. */
    val formFactor: String? = null,
) {
    val coordinate: LatLon get() = LatLon(lat, lon)
}

/** One dock's live count (`GET mobility/stations/live`, the map's `MobilityDockLiveResponse`). A `Gone` answer carries nulls. */
@Serializable
data class DockLiveDto(
    val key: String = "",
    val id: Int? = null,
    val name: String? = null,
    val formFactor: String? = null,
    val availableVehicles: Int? = null,
    val capacity: Int? = null,
    /** An ISO UTC time ending in `Z`, or null when no poll has confirmed the counts. */
    val lastUpdatedUtc: String? = null,
    /** `Ok` or `Gone`. */
    val status: String = "",
    val lat: Double? = null,
    val lon: Double? = null,
)

/** A dock's recorded history (`GET mobility/stations/{id}/history`, the map's `MobilityStationHistoryResponse`). */
@Serializable
data class DockHistoryDto(
    val stationId: Int = 0,
    val name: String = "",
    val formFactor: String = "bicycle",
    /** The zone the local hours are in; null when the dock has none (status `NoTimeZone`). */
    val timeZone: String? = null,
    val lookbackDays: Int = 0,
    val daysRecorded: Int = 0,
    /** `Ok`, `NotEnoughHistory`, `NoTimeZone` or `NotRecorded`. */
    val status: String = "",
    val hours: List<DockHourDto> = emptyList(),
    val emptyRuns: List<DockEmptyRunDto> = emptyList(),
    val hourFacts: List<DockHourFactDto> = emptyList(),
    val lowStreaks: List<DockLowStreakDto> = emptyList(),
)

/** The usual count at one local hour on one kind of day (`Weekday` or `Weekend`). */
@Serializable
data class DockHourDto(
    val dayKind: String = "",
    val localHour: Int = 0,
    val usualLow: Int = 0,
    val usualHigh: Int = 0,
    val emptyDays: Int = 0,
    val days: Int = 0,
)

/** A stretch of whole hours in which the dock was empty on every reading (read, not shown yet). */
@Serializable
data class DockEmptyRunDto(val startLocalDate: String = "", val startLocalHour: Int = 0, val hours: Int = 0)

/** The counted hours at one local hour and kind of day that were low (under two vehicles) or full. */
@Serializable
data class DockHourFactDto(
    val dayKind: String = "",
    val localHour: Int = 0,
    val lowDays: Int = 0,
    val fullDays: Int = 0,
    val days: Int = 0,
)

/** A current run of days on which the dock averaged under two vehicles at [localHour]. */
@Serializable
data class DockLowStreakDto(val localHour: Int = 0, val days: Int = 0, val lastLocalDate: String = "")

/** `GET mobility/stations?format=geojson`: the docks of an area, each with its durable key. Only what the app reads. */
@Serializable
internal data class DocksGeoJsonDto(val features: List<DockFeatureDto> = emptyList(), val truncated: Boolean = false)

@Serializable
internal data class DockFeatureDto(val properties: DockPropertiesDto? = null)

@Serializable
internal data class DockPropertiesDto(
    val id: Int = 0,
    val stationId: String = "",
    val dockKey: String? = null,
    val name: String = "",
)

/** The usual day of a dock as bars: one per local hour, the hour the dock is in now, and the kind of day they are for. */
data class DockDayBars(
    /** `Weekday` or `Weekend`, by the dock's own date now. */
    val dayKind: String,
    /** The local hour now, in the dock's zone. */
    val nowHour: Int,
    /** 24 heights from 0 to 1; null for an hour with no counted history. */
    val fractions: List<Float?>,
)

/**
 * The rules of a saved dock's card on Home (pure, unit-tested; iOS `DockCards`). Facts from the recorded data only: the
 * live count, the usual count by hour in the dock's own zone, and one fact line with its counts, never a level word or
 * advice (owner, 2026-11-22, the MAUI app's `DockFacts`).
 */
object DockCards {
    /** The server calls an hour "low" when it averaged under this many vehicles. */
    const val LOW_BELOW = 2

    /** The key named no dock (`Gone`), or the answer did not name it at all. */
    fun isGone(live: DockLiveDto?): Boolean = live == null || live.status == "Gone"

    /** The answer for [key] in a live read (keys come back in the order asked, but are matched by name). */
    fun liveFor(answers: List<DockLiveDto>, key: String): DockLiveDto? = answers.firstOrNull { it.key == key }

    /** "12 bikes", "1 scooter": the count with the word of its form factor. */
    fun count(formFactor: String?, n: Int): String = L10n.f(countKey(formFactor), n)

    /** The plural text key of a form factor's count. */
    fun countKey(formFactor: String?): String = when (formFactor?.trim()?.lowercase()) {
        "bicycle" -> "%lld bikes"
        "cargo_bicycle" -> "%lld cargo bikes"
        "scooter_standing", "scooter_seated" -> "%lld scooters"
        "moped" -> "%lld mopeds"
        "car" -> "%lld cars"
        else -> "%lld vehicles"
    }

    /** A scooter dock (for its symbol). */
    fun isScooter(formFactor: String?): Boolean = formFactor?.trim()?.lowercase()?.startsWith("scooter") == true

    /** The live count line: "12 bikes", or "No count yet" when the live feed gave none. */
    fun liveLine(live: DockLiveDto, savedFormFactor: String?): String =
        live.availableVehicles?.let { count(live.formFactor ?: savedFormFactor, it) } ?: L10n.t("No count yet")

    /** "Updated 08:41": when the counts were confirmed, an event time in the viewer's zone. Null without a time. */
    fun updatedLine(live: DockLiveDto, viewer: ZoneId = ZoneId.systemDefault()): String? {
        val at = live.lastUpdatedUtc?.let { runCatching { Instant.parse(it) }.getOrNull() } ?: return null
        return L10n.f("Updated %@", io.github.elija7580.publit.core.Fmt.time(at, viewer.id))
    }

    /** The dock's zone, or null when the answer names none or one this phone does not know (never guessed). */
    fun zone(history: DockHistoryDto): ZoneId? = history.timeZone?.let { runCatching { ZoneId.of(it) }.getOrNull() }

    /**
     * The bars of the dock's usual day for the kind of day it is now in the dock's zone: each hour's bar is the middle of its
     * usual range, scaled to the larger of the capacity and the tallest bar. Null when the history is not `Ok`, its zone is
     * unknown, or no hour of today's kind of day is counted.
     */
    fun bars(history: DockHistoryDto, capacity: Int?, now: Instant): DockDayBars? {
        if (history.status != "Ok") return null
        val zone = zone(history) ?: return null
        val local = now.atZone(zone)
        val dayKind = if (local.dayOfWeek == DayOfWeek.SATURDAY || local.dayOfWeek == DayOfWeek.SUNDAY) "Weekend" else "Weekday"
        val mids = arrayOfNulls<Double>(24)
        for (row in history.hours) {
            if (row.localHour !in 0..23 || !row.dayKind.equals(dayKind, ignoreCase = true)) continue
            mids[row.localHour] = (row.usualLow + row.usualHigh) / 2.0
        }
        if (mids.all { it == null }) return null
        val top = maxOf((capacity ?: 0).toDouble(), mids.filterNotNull().maxOrNull() ?: 0.0).takeIf { it > 0 } ?: 1.0
        return DockDayBars(dayKind, local.hour, mids.map { m -> m?.let { (it / top).toFloat().coerceIn(0f, 1f) } })
    }

    /** "Usual on weekdays, last 28 days": what the bars are, with the days they are counted over. */
    fun barsTitle(bars: DockDayBars, history: DockHistoryDto): String =
        L10n.f(if (bars.dayKind == "Weekend") "Usual on weekends, last %lld days" else "Usual on weekdays, last %lld days", history.lookbackDays)

    /**
     * Why there are no bars, said as it is: not enough history, none recorded, or the zone unknown. Null when there are bars,
     * or for a status this build does not know (nothing is made up for it).
     */
    fun note(history: DockHistoryDto, capacity: Int?, now: Instant): String? = when (history.status) {
        "Ok" -> when {
            zone(history) == null -> L10n.t("No history: this dock's time zone is unknown.")
            bars(history, capacity, now) == null -> L10n.t("Not enough history yet")
            else -> null
        }
        "NotEnoughHistory" -> L10n.t("Not enough history yet")
        "NotRecorded" -> L10n.t("No history is recorded for this dock.")
        "NoTimeZone" -> L10n.t("No history: this dock's time zone is unknown.")
        else -> null
    }

    /**
     * The one fact line under the bars (the MAUI app's `DockFacts`): the longest current run of low hours first
     * ("Under 2 bikes at 8h on the last 5 days"); otherwise the hour that was full on the most counted days
     * ("Full at 17h on 6 of 9 weekdays"). Counts only. Null when the history is not `Ok` or holds no such fact; a dock whose
     * capacity is unknown has no full days, so it shows only a low run, if any.
     */
    fun fact(history: DockHistoryDto): String? {
        if (history.status != "Ok") return null
        val streak = history.lowStreaks.filter { it.days > 0 }.maxByOrNull { it.days }
        if (streak != null) {
            return L10n.f("Under %@ at %lldh on the last %lld days", count(history.formFactor, LOW_BELOW), streak.localHour, streak.days)
        }
        val full = history.hourFacts.filter { it.fullDays > 0 && it.days > 0 }
            .sortedWith(compareByDescending<DockHourFactDto> { it.fullDays }.thenBy { it.localHour })
            .firstOrNull() ?: return null
        return L10n.f(if (full.dayKind.equals("Weekend", ignoreCase = true)) "Full at %lldh on %lld of %lld weekend days" else "Full at %lldh on %lld of %lld weekdays",
            full.localHour, full.fullDays, full.days)
    }
}

/** Finding a dock's durable key and saving it (pure, unit-tested). */
object DockKeys {
    /** The GBFS station id a key ends with (`dock:{agency}:{stationId}`), or null for a key of another shape. */
    fun stationIdOf(key: String): String? {
        if (!key.startsWith("dock:")) return null
        val rest = key.removePrefix("dock:")
        val colon = rest.indexOf(':')
        if (colon <= 0 || colon == rest.length - 1) return null
        return rest.substring(colon + 1)
    }

    /**
     * The dock of an area answer that is the tapped one: its GBFS [stationId], and when two operators share that id, also its
     * [name]. Null when none, or still more than one, fits: then nothing is saved rather than the wrong dock.
     */
    internal fun match(features: List<DockFeatureDto>, stationId: String, name: String): DockPropertiesDto? {
        val same = features.mapNotNull { it.properties }.filter { it.stationId == stationId && !it.dockKey.isNullOrBlank() }
        if (same.size <= 1) return same.singleOrNull()
        return same.filter { it.name.trim().equals(name.trim(), ignoreCase = true) }.singleOrNull()
    }

    /** The saved dock that is this map dock: the same GBFS station id within 150 m (the map's dock has no key of its own). */
    fun savedFor(docks: List<SavedDock>, stationId: String, at: LatLon): SavedDock? =
        docks.firstOrNull { stationIdOf(it.key) == stationId && it.coordinate.distanceTo(at) < 150.0 }
}

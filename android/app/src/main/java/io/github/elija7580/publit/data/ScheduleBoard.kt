// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId

/**
 * The offline timetable of a country pack (`schedule.sqlite`, schema 1, built by TransitGraph's schedule pack builder):
 * its facts and the departures of one stop, as pure functions over rows the reader loaded. Every time is a place time in the
 * pack's own zone (`pack_meta.time_zone`); a pack without a zone cannot be read and says it needs an update. Offline rows
 * are timetable times, never live.
 */
data class SchedulePackMeta(
    val schemaVersion: String?,
    val countryIso: String?,
    val built: Instant?,
    val windowStart: LocalDate?,
    val windowEnd: LocalDate?,
    val timeZone: String?,
) {
    companion object {
        fun of(values: Map<String, String>): SchedulePackMeta = SchedulePackMeta(
            schemaVersion = values["schema_version"],
            countryIso = values["country_iso"],
            built = MapPacks.instant(values["built_utc"]),
            windowStart = values["window_start"]?.let { runCatching { LocalDate.parse(it) }.getOrNull() },
            windowEnd = values["window_end"]?.let { runCatching { LocalDate.parse(it) }.getOrNull() },
            timeZone = values["time_zone"]?.trim()?.takeIf { it.isNotEmpty() },
        )
    }
}

/** A calendar row: weekdays as bits (bit 0 Monday … bit 6 Sunday) between two dates written yyyymmdd. */
data class ScheduleService(val id: Long, val mask: Int, val startDate: Int, val endDate: Int)

/** One stop of one trip where a rider can board: its trip, its line and its pattern's ends. */
data class ScheduleBoarding(
    val tripId: Long,
    val serviceId: Long,
    /** Seconds after the service day's start ("noon minus 12 h") at the trip's first stop. */
    val startTime: Int,
    /** Seconds from the trip's start to its departure here. */
    val depOffset: Int,
    val seq: Int,
    val firstSeq: Int,
    val lastSeq: Int,
    val routeShortName: String?,
    val routeLongName: String?,
    val routeType: Int,
    val headsign: String?,
    val firstName: String?,
    val lastName: String?,
    /** The first and last stop are the same place (a loop). */
    val loop: Boolean,
    /** False when the timetable marks this stop's time as approximate (`timepoint = 0`). */
    val exactTime: Boolean = true,
    /** The trip's running is not confirmed by its source. */
    val unconfirmed: Boolean = false,
)

data class ScheduleDeparture(
    val tripId: Long,
    val at: Instant,
    val routeName: String,
    val routeType: Int,
    val direction: String,
    val approximate: Boolean,
    val unconfirmed: Boolean,
)

enum class ScheduleState { OK, NEEDS_UPDATE, UNREADABLE, EXPIRED }

object ScheduleBoard {
    /** The schema this build reads. */
    const val SCHEMA_VERSION = "1"

    /** Whether the pack can answer for [today] (the place's date): readable, with a zone, and not past its window. */
    fun state(meta: SchedulePackMeta?, today: LocalDate?): ScheduleState {
        if (meta == null || meta.schemaVersion != SCHEMA_VERSION) return ScheduleState.UNREADABLE
        if (meta.timeZone?.let { runCatching { ZoneId.of(it) }.getOrNull() } == null) return ScheduleState.NEEDS_UPDATE
        val day = today ?: return ScheduleState.OK
        val end = meta.windowEnd ?: return ScheduleState.OK
        // After-midnight trips of the last day run into the next morning: the pack is old only after that.
        return if (day.isAfter(end.plusDays(1))) ScheduleState.EXPIRED else ScheduleState.OK
    }

    fun ymd(date: LocalDate): Int = date.year * 10_000 + date.monthValue * 100 + date.dayOfMonth

    /** Whether a service runs on [date]: an exception decides (added or removed), else the date range and the weekday bit. */
    fun runsOn(service: ScheduleService, date: LocalDate, exceptions: Map<Pair<Long, Int>, Boolean>): Boolean {
        val d = ymd(date)
        exceptions[service.id to d]?.let { return it }
        if (d < service.startDate || d > service.endDate) return false
        val bit = date.dayOfWeek.value - DayOfWeek.MONDAY.value
        return (service.mask shr bit) and 1 == 1
    }

    /**
     * The start of a service day, as GTFS counts it: noon of that date in the zone, less twelve hours. On the days the clocks
     * change it is not midnight, which keeps every time of the day at its wall-clock reading.
     */
    fun serviceDayStart(date: LocalDate, zone: ZoneId): Instant =
        date.atTime(LocalTime.NOON).atZone(zone).toInstant().minusSeconds(12 * 3600)

    /** The service days a departure from [from] onwards may belong to: yesterday's late trips, today's, tomorrow's if begun. */
    fun serviceDays(from: Instant, zone: ZoneId): List<LocalDate> {
        val today = from.atZone(zone).toLocalDate()
        val days = mutableListOf(today.minusDays(1), today)
        if (!serviceDayStart(today.plusDays(1), zone).isAfter(from)) days += today.plusDays(1)
        return days
    }

    /** The direction shown: "first → last", a loop as "first ↻", a single-stop pattern its headsign. */
    fun direction(b: ScheduleBoarding): String {
        val first = b.firstName?.takeIf { it.isNotBlank() }
        val last = b.lastName?.takeIf { it.isNotBlank() }
        return when {
            b.firstSeq == b.lastSeq -> b.headsign.orEmpty()
            b.loop && first != null -> "$first ↻"
            first != null && last != null -> "$first → $last"
            else -> b.headsign.orEmpty()
        }
    }

    /** A boarding a rider can use: not the last stop of its pattern, unless the pattern has only that stop. */
    fun boardable(b: ScheduleBoarding): Boolean = b.seq != b.lastSeq || b.firstSeq == b.lastSeq

    /** The line's name: its short name, else its long name. */
    fun routeName(b: ScheduleBoarding): String =
        b.routeShortName?.takeIf { it.isNotBlank() } ?: b.routeLongName?.takeIf { it.isNotBlank() } ?: ""

    /**
     * The departures between [from] and [until], earliest first, at most [limit]. Each boarding is placed on every service
     * day its service runs, and kept when its time falls in the window. The same trip at the same time is listed once.
     */
    fun departures(
        boardings: List<ScheduleBoarding>,
        services: Map<Long, ScheduleService>,
        exceptions: Map<Pair<Long, Int>, Boolean>,
        zone: ZoneId,
        from: Instant,
        until: Instant,
        limit: Int,
    ): List<ScheduleDeparture> {
        val days = serviceDays(from, zone).map { it to serviceDayStart(it, zone) }
        val out = LinkedHashMap<Pair<Long, Long>, ScheduleDeparture>()
        for (b in boardings) {
            if (!boardable(b)) continue
            val service = services[b.serviceId] ?: continue
            for ((day, start) in days) {
                if (!runsOn(service, day, exceptions)) continue
                val at = start.plusSeconds(b.startTime.toLong() + b.depOffset.toLong())
                if (at.isBefore(from) || at.isAfter(until)) continue
                out.putIfAbsent(b.tripId to at.epochSecond, ScheduleDeparture(
                    tripId = b.tripId, at = at, routeName = routeName(b), routeType = b.routeType,
                    direction = direction(b), approximate = !b.exactTime, unconfirmed = b.unconfirmed,
                ))
            }
        }
        return out.values.sortedWith(compareBy({ it.at }, { it.routeName })).take(limit.coerceAtLeast(0))
    }

    /** TransitGraph's route type numbers (GTFS route_type and its own 100+, 200) as the names the map's boards send. */
    fun routeTypeName(type: Int): String = when (type) {
        0 -> "Tram"; 1 -> "Subway"; 2 -> "Train"; 3 -> "Bus"; 4 -> "Ferry"; 5 -> "CableTram"; 6 -> "CableCar"
        7 -> "Funicular"; 11 -> "Trolleybus"; 12 -> "Monorail"; 100 -> "Bicycle"; 101 -> "Scooter"; 200 -> "Airplane"
        else -> "Other"
    }
}

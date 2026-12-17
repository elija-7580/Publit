// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.core.Polyline
import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.ZoneId
import java.time.ZonedDateTime

/**
 * "Your statistics" (Dec 2026, port of iOS `TravelLog`): every saved trip that is over leaves a small entry (when,
 * the rides with line, mode, distance and country). Kept when the trip is deleted, computed and stored on the
 * device only; nothing of it is sent anywhere.
 */
object TravelLog {
    const val FILE_NAME = "travel-log.json"
    const val MAX_ENTRIES = 4000

    @Serializable
    data class Ride(val line: LostTime.Ride, val meters: Double, val seconds: Double, val country: String? = null) {
        val group: ModeGroup get() = ModeGroup.of(line.mode)
    }

    @Serializable
    data class Entry(val id: String, val start: ApiInstant, val end: ApiInstant, val rides: List<Ride>, val walkMeters: Double = 0.0,
                     /** Where the trip began and ended (Smart Commute #444 learns from them; older entries have none). */
                     val from: End? = null, val to: End? = null) {
        val meters: Double get() = rides.sumOf { it.meters }
        val rideSeconds: Double get() = rides.sumOf { it.seconds }
    }

    /** One end of a trip: its name as planned and where it is. */
    @Serializable
    data class End(val name: String, val lat: Double, val lon: Double, val stopId: String? = null) {
        val coordinate: LatLon get() = LatLon(lat, lon)
    }

    /** The ends of a trip; a start at "Current location" is named after the stop where the first ride begins (iOS the same). */
    fun ends(trip: SavedTrip): Pair<End, End>? {
        val it = trip.itinerary
        val first = it.legs.firstOrNull() ?: return null
        val last = it.legs.last()
        val here = io.github.elija7580.publit.core.L10n.t("Current location")
        val fromName = if (trip.fromName == here) it.transitLegs.firstOrNull()?.from?.name ?: first.from.name else trip.fromName
        val toName = if (trip.toName == here) it.transitLegs.lastOrNull()?.to?.name ?: last.to.name else trip.toName
        return End(fromName, first.from.lat, first.from.lon, if (first.isTransit) first.from.stopId else null) to
            End(toName, last.to.lat, last.to.lon, if (last.isTransit) last.to.stopId else null)
    }

    fun meters(leg: Leg): Double {
        leg.distance?.takeIf { it > 0 }?.let { return it }
        val path = leg.legGeometry?.let { Polyline.decode(it.points, it.precision) }.orEmpty()
        if (path.size >= 2) return path.zipWithNext().sumOf { (a, b) -> a.distanceTo(b) }
        return LatLon(leg.from.lat, leg.from.lon).distanceTo(LatLon(leg.to.lat, leg.to.lon))
    }

    fun country(leg: Leg): String? =
        DelayHistory.country(leg.from.stopId ?: leg.tripId)?.takeIf { it.length == 2 && it != "eu" }

    /** The entry for a trip that is over, or null: not arrived yet, a walk only, or its last ride cancelled. */
    fun entry(trip: SavedTrip, now: Instant = Instant.now()): Entry? {
        val it = trip.itinerary
        val rides = it.transitLegs.filter { l -> l.cancelled != true }
        if (it.endTime >= now || rides.isEmpty() || it.transitLegs.lastOrNull()?.cancelled == true) return null
        val walks = it.legs.filter { l -> !l.isTransit }.sumOf(::meters)
        return Entry(trip.id, it.startTime, it.endTime,
            rides.map { l -> Ride(LostTime.Ride.of(l), meters(l), maxOf(0L, l.endTime.epochSecond - l.startTime.epochSecond).toDouble(), country(l)) },
            walks, ends(trip)?.first, ends(trip)?.second)
    }

    fun merged(entries: List<Entry>, trips: List<SavedTrip>, now: Instant = Instant.now()): List<Entry>? {
        val result = entries.toMutableList()
        val index = HashMap<String, Int>()
        result.forEachIndexed { i, e -> index.putIfAbsent(e.id, i) }
        var changed = false
        for (trip in trips) {
            val e = entry(trip, now) ?: continue
            val i = index[e.id]
            if (i != null) {
                if (result[i] != e) { result[i] = e; changed = true }
            } else {
                index[e.id] = result.size
                result.add(e)
                changed = true
            }
        }
        if (!changed) return null
        result.sortBy { it.start }
        return if (result.size > MAX_ENTRIES) result.takeLast(MAX_ENTRIES) else result
    }
}

/** The numbers and charts of "Your statistics" for one period (iOS `TravelStats`). */
object TravelStats {
    enum class Period { MONTH, YEAR, ALL }

    /** Umweltbundesamt (TREMOD 6.16, 2019), g CO₂e per passenger km, average occupancy. See iOS for the table. */
    const val CAR_GRAMS_PER_KM = 154.0
    fun gramsPerKm(mode: String): Double? = when (mode) {
        "HIGHSPEED_RAIL", "LONG_DISTANCE", "NIGHT_RAIL", "COACH" -> 29.0
        "BUS", "FLEX" -> 83.0
        "FERRY", "AIRPLANE", "ODM", "RIDE_SHARING", "OTHER" -> null
        else -> 54.0
    }

    fun savedGrams(ride: TravelLog.Ride): Double {
        val g = gramsPerKm(ride.line.mode) ?: return 0.0
        return maxOf(0.0, CAR_GRAMS_PER_KM - g) * ride.meters / 1000
    }

    data class Bar(val index: Int, val trips: Int, val isCurrent: Boolean)
    data class ModeShare(val group: ModeGroup, val meters: Double)
    data class LineCount(val key: String, val ride: LostTime.Ride, val rides: Int, val measured: Int, val onTime: Int) {
        val punctuality: Double? get() = if (measured >= 3) onTime.toDouble() / measured else null
    }
    data class CountryCount(val code: String, val trips: Int)
    data class Punctuality(val onTime: Int = 0, val slightlyLate: Int = 0, val late: Int = 0) {
        val measured get() = onTime + slightlyLate + late
        val share: Double? get() = if (measured == 0) null else onTime.toDouble() / measured
    }

    data class Summary(
        val trips: Int = 0, val meters: Double = 0.0, val rideSeconds: Double = 0.0, val savedGrams: Double = 0.0,
        val lostSeconds: Long = 0, val punctuality: Punctuality = Punctuality(), val bars: List<Bar> = emptyList(),
        val modes: List<ModeShare> = emptyList(), val lines: List<LineCount> = emptyList(),
        val countries: List<CountryCount> = emptyList(),
        /** Trips by part of day (0 6–9, 1 9–16, 2 16–19, 3 evening and night) and weekday (0 Monday … 6 Sunday). */
        val heat: List<List<Int>> = List(4) { List(7) { 0 } },
    ) {
        val isEmpty get() = trips == 0
        val heatMax get() = heat.flatten().maxOrNull() ?: 0
    }

    fun partOfDay(hour: Int) = when (hour) { in 6..8 -> 0; in 9..15 -> 1; in 16..18 -> 2; else -> 3 }

    private fun includes(d: ZonedDateTime, period: Period, now: ZonedDateTime) = when (period) {
        Period.MONTH -> d.year == now.year && d.monthValue == now.monthValue
        Period.YEAR -> d.year == now.year
        Period.ALL -> true
    }

    fun summary(log: List<TravelLog.Entry>, lost: List<LostTime.Entry>, period: Period,
                now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): Summary {
        val today = now.atZone(zone)
        val measured = lost.associateBy { it.id }
        var trips = 0; var meters = 0.0; var seconds = 0.0; var saved = 0.0; var lostSeconds = 0L
        var p = Punctuality()
        val modes = LinkedHashMap<ModeGroup, Double>()
        val lines = LinkedHashMap<String, LineCount>()
        val countries = HashMap<String, Int>()
        val bars = HashMap<Int, Int>()
        val heat = List(4) { IntArray(7) }
        for (e in log) {
            val start = e.start.atZone(zone)
            if (!includes(start, period, today)) continue
            trips++; meters += e.meters; seconds += e.rideSeconds
            for (r in e.rides) {
                saved += savedGrams(r)
                modes[r.group] = (modes[r.group] ?: 0.0) + r.meters
                val key = "${r.line.mode}|${r.line.lineName}"
                val l = lines[key] ?: LineCount(key, r.line, 0, 0, 0)
                lines[key] = l.copy(rides = l.rides + 1)
            }
            e.rides.mapNotNull { it.country }.toSet().forEach { countries[it] = (countries[it] ?: 0) + 1 }
            measured[e.id]?.let { m ->
                val s = m.lostSeconds
                lostSeconds += s
                p = when { s == 0L -> p.copy(onTime = p.onTime + 1); s <= 600 -> p.copy(slightlyLate = p.slightlyLate + 1); else -> p.copy(late = p.late + 1) }
                e.rides.lastOrNull()?.let { last ->
                    val key = "${last.line.mode}|${last.line.lineName}"
                    lines[key]?.let { l -> lines[key] = l.copy(measured = l.measured + 1, onTime = l.onTime + if (s == 0L) 1 else 0) }
                }
            }
            heat[partOfDay(start.hour)][start.dayOfWeek.value - 1]++
            val bar = when (period) { Period.MONTH -> start.dayOfMonth; Period.YEAR -> start.monthValue; Period.ALL -> start.year }
            bars[bar] = (bars[bar] ?: 0) + 1
        }
        return Summary(trips, meters, seconds, saved, lostSeconds, p, bars(bars, period, today),
            ModeGroup.entries.mapNotNull { g -> modes[g]?.takeIf { it > 0 }?.let { ModeShare(g, it) } },
            lines.values.sortedWith(compareByDescending<LineCount> { it.rides }.thenBy { it.ride.lineName }),
            countries.map { CountryCount(it.key, it.value) }.sortedWith(compareByDescending<CountryCount> { it.trips }.thenBy { it.code }),
            heat.map { it.toList() })
    }

    fun bars(counts: Map<Int, Int>, period: Period, now: ZonedDateTime): List<Bar> {
        val (current, range) = when (period) {
            Period.MONTH -> now.dayOfMonth to (1..now.toLocalDate().lengthOfMonth())
            Period.YEAR -> now.monthValue to (1..12)
            Period.ALL -> now.year to (minOf(counts.keys.minOrNull() ?: now.year, now.year)..maxOf(counts.keys.maxOrNull() ?: now.year, now.year))
        }
        return range.map { Bar(it, counts[it] ?: 0, it == current) }
    }

    /** "🇦🇹" from "at". */
    fun flag(code: String): String = code.uppercase().map { Character.toChars(127_397 + it.code).concatToString() }.joinToString("")
}

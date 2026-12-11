// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit

/**
 * "Your year in review" (Dec 2026, iOS `YearReview`): the year of "Your statistics" told as a story, page by page,
 * with a picture to share at the end. Built from the same travel log, on the device only.
 */
data class YearReview(
    val year: Int,
    val summary: TravelStats.Summary,
    /** Trips on each day of the year (0 is 1 January). */
    val days: List<Int>,
    /** Weekday of 1 January, 0 Monday … 6 Sunday (where the calendar grid starts). */
    val firstWeekday: Int,
    /** The longest trip of the year, metres by public transport. */
    val longestMeters: Double,
) {
    enum class Page { INTRO, DISTANCE, TIME, MONTHS, LINES, MODES, WHEN, COUNTRIES, PUNCTUALITY, CO2, SHARE }

    val daysWithTrips: Int get() = days.count { it > 0 }
    /** 0.08 is 8 % of the way around the Earth, 1.3 is once around and a third more. */
    val earthShare: Double get() = summary.meters / EARTH_METERS

    /** The month with the most trips (the earlier one on a tie). */
    val busiestMonth: TravelStats.Bar? get() = summary.bars.filter { it.trips > 0 }.let { bars ->
        bars.firstOrNull { b -> b.trips == bars.maxOf { it.trips } }
    }

    /** The mode with the most kilometres and its share of all of them. */
    val topMode: Pair<TravelStats.ModeShare, Double>? get() {
        val total = summary.modes.sumOf { it.meters }
        val top = summary.modes.maxByOrNull { it.meters } ?: return null
        return if (total > 0) top to top.meters / total else null
    }

    /** The weekday (0 Monday … 6 Sunday) with the most trips, the earlier one on a tie. */
    val favouriteWeekday: Int get() = firstMax((0 until 7).map { d -> summary.heat.sumOf { it[d] } })
    /** The part of the day with the most trips (0 6–9, 1 9–16, 2 16–19, 3 evening and night). */
    val favouritePart: Int get() = firstMax(summary.heat.map { it.sum() })

    /** The pages worth showing: lines, modes, countries, punctuality and CO₂ only when there is something to say. */
    val pages: List<Page> get() = buildList {
        addAll(listOf(Page.INTRO, Page.DISTANCE, Page.TIME, Page.MONTHS))
        if (summary.lines.isNotEmpty()) add(Page.LINES)
        if (topMode != null) add(Page.MODES)
        add(Page.WHEN)
        if (summary.countries.isNotEmpty()) add(Page.COUNTRIES)
        if (summary.punctuality.measured >= 3) add(Page.PUNCTUALITY)
        if (summary.savedGrams >= 1000) add(Page.CO2)
        add(Page.SHARE)
    }

    companion object {
        /** Fewer trips make no story. */
        const val MIN_TRIPS = 3
        /** Around the Earth at the equator. */
        const val EARTH_METERS = 40_075_000.0

        fun firstMax(values: List<Int>): Int {
            var best = 0
            values.forEachIndexed { i, v -> if (v > values[best]) best = i }
            return best
        }

        /**
         * The year to look back on: in January the year that just ended (when it has enough trips), otherwise this
         * year so far. Null when that year has fewer than [MIN_TRIPS] trips.
         */
        fun year(log: List<TravelLog.Entry>, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): Int? {
            val today = now.atZone(zone)
            fun trips(y: Int) = log.count { it.start.atZone(zone).year == y }
            if (today.monthValue == 1 && trips(today.year - 1) >= MIN_TRIPS) return today.year - 1
            return if (trips(today.year) >= MIN_TRIPS) today.year else null
        }

        fun make(log: List<TravelLog.Entry>, lost: List<LostTime.Entry>, year: Int,
                 now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): YearReview {
            val jan1 = LocalDate.of(year, 1, 1)
            // A moment inside that year, so "Year" of the statistics means the year looked back on.
            val inside = if (now.atZone(zone).year == year) now else jan1.plusYears(1).atStartOfDay(zone).toInstant().minusSeconds(3600)
            val summary = TravelStats.summary(log, lost, TravelStats.Period.YEAR, inside, zone)
            val days = IntArray(jan1.lengthOfYear())
            var longest = 0.0
            for (e in log) {
                val d = e.start.atZone(zone).toLocalDate()
                if (d.year != year) continue
                val i = ChronoUnit.DAYS.between(jan1, d).toInt()
                if (i in days.indices) days[i]++
                longest = maxOf(longest, e.meters)
            }
            return YearReview(year, summary, days.toList(), jan1.dayOfWeek.value - 1, longest)
        }
    }
}

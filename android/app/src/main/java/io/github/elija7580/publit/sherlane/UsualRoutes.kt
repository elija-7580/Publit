// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import java.time.DayOfWeek
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit

/** A usual route's schedule as the phone checks it: days, leave time and lead, all in [zone] (the first transit leg's zone). */
data class UsualTiming(val days: Int, val leaveAt: LocalTime, val leadMinutes: Int, val duration: Duration, val zone: ZoneId)

enum class UsualCheckKind { MORNING, EVENING }

/** One check: when the phone runs it ([at]) and the window of the trip it reads. */
data class UsualCheck(val kind: UsualCheckKind, val at: Instant, val windowStart: Instant, val windowEnd: Instant)

/** A price as the fares answer gives it, for the price-change rule. */
data class UsualPriceFact(val productId: Int, val name: String, val state: String, val amount: Double?, val currency: String)

/** A ticket whose price changed since the save. */
data class UsualPriceChange(val productId: Int, val name: String, val was: Double, val now: Double, val currency: String)

/**
 * The pure rules of a usual route: when its checks run (the morning check is the leave time less the lead; the evening
 * check is 20:00 the day before, kept only when it comes earlier), the window a check reads, when a card is stale, the
 * price-change rule and the departure a price is asked for. Port of the MAUI `UsualRouteSchedule` and `UsualRouteRules`.
 * Wall times go to instants with [wallToUtc], which moves a spring-forward gap forward and takes the earlier instant of an
 * autumn overlap (java.time does the same). No Android types.
 */
object UsualRouteRules {
    val LEAD_MINUTES: IntArray = intArrayOf(30, 60, 120)
    const val DEFAULT_LEAD_MINUTES = 60
    /** Monday to Friday, as the weekday bitmask. */
    const val WEEKDAYS = 31
    /** All seven days. */
    const val EVERY_DAY = 127
    val EVENING_CHECK_AT: LocalTime = LocalTime.of(20, 0)
    val FALLBACK_WINDOW: Duration = Duration.ofHours(1)
    val STALE_AFTER: Duration = Duration.ofMinutes(3)
    private val HH_MM: DateTimeFormatter = DateTimeFormatter.ofPattern("HH:mm")

    fun dayBit(day: DayOfWeek): Int = 1 shl (day.value - 1)

    fun runsOn(days: Int, day: DayOfWeek): Boolean = (days and dayBit(day)) != 0

    fun isValidDays(days: Int): Boolean = days in 1..EVERY_DAY

    fun isValidLead(minutes: Int): Boolean = LEAD_MINUTES.contains(minutes)

    /** "HH:mm", two digits each, 24 hours. Null for anything else. */
    fun parseLeaveAt(text: String?): LocalTime? =
        if (text == null) null else runCatching { LocalTime.parse(text, HH_MM) }.getOrNull()

    fun formatLeaveAt(time: LocalTime): String = time.format(HH_MM)

    fun isValidSchedule(days: Int, leaveAt: String?, leadMinutes: Int): Boolean =
        isValidDays(days) && parseLeaveAt(leaveAt) != null && isValidLead(leadMinutes)

    /** The timing of the checks, or null when there are none: no schedule, notify off, or no zone (nothing is guessed). */
    fun timingOf(days: Int, leaveAt: String?, leadMinutes: Int, notify: Boolean, zone: ZoneId?, duration: Duration): UsualTiming? {
        if (!notify || zone == null) return null
        if (!isValidDays(days) || !isValidLead(leadMinutes)) return null
        val time = parseLeaveAt(leaveAt) ?: return null
        val planned = if (duration.isNegative) Duration.ZERO else duration
        return UsualTiming(days, time, leadMinutes, planned, zone)
    }

    /** The checks from yesterday to nine days on, in time order. */
    fun plans(timing: UsualTiming, now: Instant): List<UsualCheck> {
        val localToday = localDateOf(now, timing.zone)
        val checks = ArrayList<UsualCheck>()
        for (offset in -1L..9L) {
            val day = localToday.plusDays(offset)
            if (!runsOn(timing.days, day.dayOfWeek)) continue
            val leaveWall = day.atTime(timing.leaveAt)
            val windowStart = wallToUtc(leaveWall, timing.zone)
            val windowEnd = windowStart.plus(timing.duration)
            val morning = wallToUtc(leaveWall.minusMinutes(timing.leadMinutes.toLong()), timing.zone)
            checks.add(UsualCheck(UsualCheckKind.MORNING, morning, windowStart, windowEnd))
            val evening = wallToUtc(day.minusDays(1).atTime(EVENING_CHECK_AT), timing.zone)
            if (evening.isBefore(morning)) checks.add(UsualCheck(UsualCheckKind.EVENING, evening, windowStart, windowEnd))
        }
        return checks.sortedBy { it.at }
    }

    /** The first check after [now], or null when the schedule has none. */
    fun next(timing: UsualTiming, now: Instant): UsualCheck? = plans(timing, now).firstOrNull { it.at.isAfter(now) }

    /** The check an alarm was armed for: the one whose instant is [armed] to the second. */
    fun planAt(timing: UsualTiming, armed: Instant): UsualCheck? =
        plans(timing, armed).firstOrNull { Duration.between(it.at, armed).abs() < Duration.ofSeconds(1) }

    /**
     * The window a check reads from [now]: from the start of the trip's window (or now, once that has begun) to its end. A
     * window already over reads to the end of the operator's day instead.
     */
    fun windowFor(check: UsualCheck, now: Instant, zone: ZoneId): Pair<Instant, Instant> {
        val from = if (check.windowStart.isAfter(now)) check.windowStart else now
        var end = if (check.windowEnd.isAfter(from)) check.windowEnd else endOfLocalDay(now, zone)
        if (!end.isAfter(from)) end = from.plus(FALLBACK_WINDOW)
        return Pair(from, end)
    }

    /** The next midnight in the operator's zone, as an instant: the end of "today" for a status check. */
    fun endOfLocalDay(now: Instant, zone: ZoneId): Instant =
        localDateOf(now, zone).plusDays(1).atStartOfDay(zone).toInstant()

    /** True when a card was never checked, or its check is older than [STALE_AFTER]. */
    fun isStale(checkedAt: Instant?, now: Instant): Boolean =
        checkedAt == null || Duration.between(checkedAt, now) > STALE_AFTER

    /**
     * The departure a price check asks for: today at the leave time while that is still ahead, else the next scheduled
     * day at that time. A route with no schedule is priced from now.
     */
    fun pricingDeparture(now: Instant, zone: ZoneId, leaveAt: LocalTime?, days: Int): Instant {
        if (leaveAt == null || !isValidDays(days)) return now
        val localToday = localDateOf(now, zone)
        val today = wallToUtc(localToday.atTime(leaveAt), zone)
        if (today.isAfter(now)) return today
        for (offset in 1L..7L) {
            val day = localToday.plusDays(offset)
            if (runsOn(days, day.dayOfWeek)) return wallToUtc(day.atTime(leaveAt), zone)
        }
        return now
    }

    /**
     * The tickets whose price changed since the save. Only a ticket priced in both answers, in the same currency and at a
     * different amount counts. An unknown, failed or missing price is never a change.
     */
    fun priceChanges(saved: List<UsualPriceFact>, current: List<UsualPriceFact>): List<UsualPriceChange> {
        val now = HashMap<Int, UsualPriceFact>()
        for (fact in current) now.putIfAbsent(fact.productId, fact)
        val changes = ArrayList<UsualPriceChange>()
        for (before in saved) {
            if (!isPriced(before)) continue
            val after = now[before.productId] ?: continue
            if (!isPriced(after)) continue
            if (!before.currency.equals(after.currency, ignoreCase = true)) continue
            if (before.amount == after.amount) continue
            changes.add(UsualPriceChange(after.productId, after.name, before.amount!!, after.amount!!, after.currency))
        }
        return changes
    }

    private fun isPriced(fact: UsualPriceFact): Boolean = fact.state == TicketPriceState.PRICED && fact.amount != null

    /** The calendar day of an instant in [zone]. */
    fun localDateOf(instant: Instant, zone: ZoneId): LocalDate = ZonedDateTime.ofInstant(instant, zone).toLocalDate()

    /** Wall time in [zone] to an instant (a gap moves forward an hour; an overlap takes the earlier instant). */
    fun wallToUtc(wall: java.time.LocalDateTime, zone: ZoneId): Instant = wall.atZone(zone).toInstant()
}

/** The once-per-change rule: an item is announced once; seen again within 14 days it is not announced; older, it may be. */
object UsualNotifiedRules {
    const val EXPIRY_DAYS = 14

    fun key(routeId: Int, itemKey: String): String = "$routeId|$itemKey"

    /** True when an item first seen at [seen] is forgotten by [now]. */
    fun isExpired(seen: Instant, now: Instant): Boolean = Duration.between(seen, now) > Duration.ofDays(EXPIRY_DAYS.toLong())

    /** The item keys of one route not yet announced, in order, each once. */
    fun unseen(seen: Map<String, Instant>, routeId: Int, itemKeys: List<String>, now: Instant): List<String> {
        val fresh = ArrayList<String>()
        val listed = HashSet<String>()
        for (itemKey in itemKeys) {
            val key = key(routeId, itemKey)
            if (!listed.add(key)) continue
            val firstSeen = seen[key]
            if (firstSeen != null && Duration.between(firstSeen, now) <= Duration.ofDays(EXPIRY_DAYS.toLong())) continue
            fresh.add(itemKey)
        }
        return fresh
    }
}

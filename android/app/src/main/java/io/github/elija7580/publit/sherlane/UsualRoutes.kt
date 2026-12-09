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

/** A usual route's schedule as the phone checks it: days, leave time and lead, all in [zone] (the first transit leg's zone). */
data class UsualTiming(val days: Int, val leaveAt: LocalTime, val leadMinutes: Int, val duration: Duration, val zone: ZoneId)

enum class UsualCheckKind { MORNING, EVENING }

/** One check: when the phone runs it ([at]) and the window of the trip it reads. */
data class UsualCheck(val kind: UsualCheckKind, val at: Instant, val windowStart: Instant, val windowEnd: Instant)

/** A price as the fares answer gives it, for the price-change rule. */
data class UsualPriceFact(val productId: Int, val name: String, val state: String, val amount: Double?, val currency: String)

/** A ticket whose price changed since the save. */
data class UsualPriceChange(val productId: Int, val name: String, val was: Double, val now: Double, val currency: String)

/** Whether a usual route's line is still in the timetable, as the map's usual-status answer says. */
enum class UsualLineState { FOUND, NOT_FOUND, NOT_ASKED }

/** What a usual route's stop is now (the map's reading), with NOT_ASKED for a leg saved without one. */
enum class UsualStationKind { ACTIVE, REPLACED, RETIRED, GONE, UNKNOWN, NOT_ASKED }

/** One stop of a leg. [successorName] is set for a replaced stop only. */
data class UsualStationFact(val kind: UsualStationKind, val name: String, val successorName: String? = null)

/**
 * The recorded cancellations of a leg's line today, up to now. [source] is the agency's name, so the card can say where the count
 * came from. A leg with no observable live data has no cancellation fact at all (null), never zero.
 */
data class UsualCancellationFact(val cancelled: Int, val scheduled: Int, val observable: Int, val source: String)

/** One leg of a usual route as the status check read it, in the app's own words (the rules never see the wire types). */
data class UsualLegFact(
    val lineLabel: String,
    val agencyName: String,
    val zoneKnown: Boolean,
    val lineState: UsualLineState,
    val from: UsualStationFact?,
    val to: UsualStationFact?,
    val alertsChecked: Boolean,
    val warnings: List<String>,
    val cancellations: UsualCancellationFact?,
)

/** One line of a card's status. [warning] lines get the warning colour. */
data class UsualLine(val text: String, val warning: Boolean)

/** One thing a check found, keyed for the once-per-change rule ([UsualNotifiedRules]). [text] is its line. */
data class UsualCheckItem(val key: String, val text: String)

/**
 * The pure rules of a usual route, ported from the MAUI app (`UsualRouteSchedule`, `UsualRouteRules`): when its checks run (the morning
 * check is the leave time less the lead; the evening check is 20:00 the day before, kept only when it comes earlier), the window a check
 * reads, when a card is stale, the status text, the price-change rule and the departure a price is asked for. Wall times go to instants
 * with [wallToUtc], which moves a spring-forward gap forward and takes the earlier instant of an autumn overlap. No Android types; text
 * comes in through `t` (an L10n lookup by English key; the tests pass the key itself).
 */
object UsualRouteRules {
    val LEAD_MINUTES: IntArray = intArrayOf(30, 60, 120)
    const val DEFAULT_LEAD_MINUTES = 60
    /** Monday to Friday, as the weekday bitmask. */
    const val WEEKDAYS = 31
    /** All seven days. */
    const val EVERY_DAY = 127
    /** The most usual routes a phone (and an account) keeps. */
    const val MAX_ROUTES = 10
    val EVENING_CHECK_AT: LocalTime = LocalTime.of(20, 0)
    val FALLBACK_WINDOW: Duration = Duration.ofHours(1)
    val STALE_AFTER: Duration = Duration.ofMinutes(3)
    private val HH_MM: DateTimeFormatter = DateTimeFormatter.ofPattern("HH:mm")

    /** The weekdays from Monday, as the schedule lists them. */
    val WEEK_ORDER: List<DayOfWeek> = DayOfWeek.entries.toList()

    // Schedule

    fun dayBit(day: DayOfWeek): Int = 1 shl (day.value - 1)

    fun runsOn(days: Int, day: DayOfWeek): Boolean = (days and dayBit(day)) != 0

    fun isValidDays(days: Int): Boolean = days in 1..EVERY_DAY

    fun isValidLead(minutes: Int): Boolean = LEAD_MINUTES.contains(minutes)

    /** "HH:mm", two digits each, 24 hours. Null for anything else. */
    fun parseLeaveAt(text: String?): LocalTime? =
        if (text == null || text.length != 5) null else runCatching { LocalTime.parse(text, HH_MM) }.getOrNull()

    fun formatLeaveAt(time: LocalTime): String = time.format(HH_MM)

    fun isValidSchedule(days: Int, leaveAt: String?, leadMinutes: Int): Boolean =
        isValidDays(days) && parseLeaveAt(leaveAt) != null && isValidLead(leadMinutes)

    /**
     * "Weekdays at 07:30, warns 1 h before" (or the days named by [dayName]). A route with no valid schedule is "No schedule".
     */
    fun scheduleSummary(days: Int, leaveAt: String?, leadMinutes: Int, t: (String) -> String, dayName: (DayOfWeek) -> String): String {
        if (!isValidSchedule(days, leaveAt, leadMinutes)) return t("No schedule")
        val daysText = when (days) {
            WEEKDAYS -> t("Weekdays")
            EVERY_DAY -> t("Every day")
            else -> WEEK_ORDER.filter { runsOn(days, it) }.joinToString(", ") { dayName(it) }
        }
        val leadText = when (leadMinutes) {
            30 -> t("30 min before")
            60 -> t("1 h before")
            else -> t("2 h before")
        }
        return fmt(t("%@ at %@, warns %@"), daysText, leaveAt.orEmpty(), leadText)
    }

    // Checks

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
     * The window a check reads from [now]: from the start of the trip's window (or now, once that has begun) to its end. A window
     * already over reads to the end of the agency's day instead.
     */
    fun windowFor(check: UsualCheck, now: Instant, zone: ZoneId): Pair<Instant, Instant> {
        val from = if (check.windowStart.isAfter(now)) check.windowStart else now
        var end = if (check.windowEnd.isAfter(from)) check.windowEnd else endOfLocalDay(now, zone)
        if (!end.isAfter(from)) end = from.plus(FALLBACK_WINDOW)
        return Pair(from, end)
    }

    /** The next midnight in the agency's zone, as an instant: the end of "today" for a status check. */
    fun endOfLocalDay(now: Instant, zone: ZoneId): Instant =
        localDateOf(now, zone).plusDays(1).atStartOfDay(zone).toInstant()

    /** True when a card was never checked, or its check is older than [STALE_AFTER]. */
    fun isStale(checkedAt: Instant?, now: Instant): Boolean =
        checkedAt == null || Duration.between(checkedAt, now) > STALE_AFTER

    // Status text

    /**
     * The lines of one leg's status. A line the map did not check is never "no changes": when the alerts were not read, the line says
     * so. A line that is not in the timetable says so and stops there. "No changes" is said only when every fact of the leg is clean; a
     * missing live count adds "(timetable only, no live data)" to it.
     */
    fun legLines(leg: UsualLegFact, t: (String) -> String): List<UsualLine> {
        val label = leg.lineLabel.trim()
        if (leg.lineState == UsualLineState.NOT_FOUND) {
            return listOf(UsualLine(fmt(t("%@ is no longer in the timetable. Plan the trip again and save a new usual route."), capitalise(label)), true))
        }
        val lines = ArrayList<UsualLine>()
        if (!leg.alertsChecked) lines += UsualLine(fmt(t("Alerts for %@ couldn't be read just now"), lineOrStop(label, t)), true)
        leg.warnings.filter { it.isNotBlank() }.forEach { lines += UsualLine(it, true) }
        listOfNotNull(leg.from, leg.to).forEach { stop -> stationText(stop, t)?.let { lines += UsualLine(it, true) } }
        leg.cancellations?.takeIf { it.cancelled > 0 }?.let { lines += UsualLine(cancellationText(label, it, t), true) }
        if (lines.isEmpty() && leg.alertsChecked) {
            // The agency is named only when the map or the saved price gave one; it is never invented.
            val agency = leg.agencyName.trim()
            var noChanges = when {
                label.isNotEmpty() && agency.isNotEmpty() -> fmt(t("No changes reported for %@ today (%@)"), label, agency)
                label.isNotEmpty() -> fmt(t("No changes reported for %@ today"), label)
                agency.isNotEmpty() -> fmt(t("No changes reported today (%@)"), agency)
                else -> t("No changes reported today")
            }
            if (leg.cancellations == null) noChanges = noChanges + " " + t("(timetable only, no live data)")
            lines += UsualLine(noChanges, false)
        }
        return lines
    }

    /** The status of every leg, in the route's order, one block of lines each. */
    fun statusLines(legs: List<UsualLegFact>, t: (String) -> String): List<UsualLine> = legs.flatMap { legLines(it, t) }

    /** The status line of a check that failed: never a "no changes" line. */
    fun failedStatus(lineLabel: String, t: (String) -> String): UsualLine =
        UsualLine(fmt(t("Couldn't check %@ just now"), lineOrStop(lineLabel.trim(), t)), true)

    /**
     * What a check found that a rider should hear about, once: a line not in the timetable, each warning, a stop that is closed, gone
     * or moved, and the day's cancellations (keyed by [localDates], the leg's local date, so a new day counts again). Nothing else.
     */
    fun items(legs: List<UsualLegFact>, localDates: List<LocalDate>, t: (String) -> String): List<UsualCheckItem> {
        val items = ArrayList<UsualCheckItem>()
        legs.forEachIndexed { i, fact ->
            if (fact.lineState == UsualLineState.NOT_FOUND) {
                items += UsualCheckItem("line|" + fact.lineLabel, legLines(fact, t)[0].text)
                return@forEachIndexed
            }
            fact.warnings.filter { it.isNotBlank() }.forEach { items += UsualCheckItem("warn|$it", it) }
            listOfNotNull(fact.from, fact.to).forEach { stop ->
                stationText(stop, t)?.let { items += UsualCheckItem("stop|${stop.name}|${stop.kind.name}", it) }
            }
            fact.cancellations?.takeIf { it.cancelled > 0 }?.let { c ->
                val day = localDates.getOrNull(i) ?: localDates.firstOrNull()
                items += UsualCheckItem("cancel|${fact.lineLabel}|$day", cancellationText(fact.lineLabel, c, t))
            }
        }
        return items
    }

    /** "3 of 12 runs of tram 2 cancelled today (ZET's live data)": the count's own source is named. */
    fun cancellationText(label: String, c: UsualCancellationFact, t: (String) -> String): String =
        fmt(t("%lld of %lld runs of %@ cancelled today (%@'s live data)"), c.cancelled, c.scheduled, label, c.source)

    /** The warning about a stop that is closed, gone or moved, or null when the stop is fine (or its state is not known). */
    fun stationText(stop: UsualStationFact, t: (String) -> String): String? {
        val name = stop.name.trim()
        return when (stop.kind) {
            UsualStationKind.RETIRED -> fmt(t("%@ is closed"), name)
            UsualStationKind.GONE -> fmt(t("%@ is no longer in the timetable"), name)
            UsualStationKind.REPLACED -> stop.successorName?.trim()?.takeIf { it.isNotEmpty() }?.let { fmt(t("%@: now %@"), name, it) }
            else -> null
        }
    }

    /** The line of a leg as the card names it: "tram 2", or the mode alone when no line is known. */
    fun lineLabel(leg: RouteLeg): String {
        val mode = leg.mode.trim().lowercase()
        val line = (leg.routeShortName ?: leg.tripShortName ?: "").trim()
        return listOf(mode, line).filter { it.isNotEmpty() }.joinToString(" ")
    }

    /**
     * The card's route line: each transit line, capitalised, then the first boarding and the last alighting stop. A route with no stop
     * names shows its lines alone, and one with no lines shows its stops alone.
     */
    fun summary(lineLabels: List<String>, fromStop: String?, toStop: String?): String {
        val lines = lineLabels.map { capitalise(it.trim()) }.filter { it.isNotEmpty() }.joinToString(" → ")
        val stops = listOf(fromStop.orEmpty(), toStop.orEmpty()).map { it.trim() }.filter { it.isNotEmpty() }.joinToString(" → ")
        return if (lines.isEmpty()) stops else if (stops.isEmpty()) lines else "$lines · $stops"
    }

    /** A leg the map can check: transit, with an agency, and with a line, a trip number or a station. */
    fun isCheckable(leg: RouteLeg): Boolean =
        leg.isTransit && !leg.operatorGlobalId.isNullOrBlank() &&
            (!leg.routeShortName.isNullOrBlank() || !leg.tripShortName.isNullOrBlank() ||
                !leg.fromStationGlobalId.isNullOrBlank() || !leg.toStationGlobalId.isNullOrBlank())

    // Prices

    /**
     * The departure a price check asks for: today at the leave time while that is still ahead, else the next scheduled day at that
     * time. A route with no schedule is priced from now.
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

    /** Re-times legs for pricing: every leg moves by the same amount, so each keeps its offset from the first departure. */
    fun retime(legs: List<Pair<Instant, Instant>>, targetFirstStart: Instant): List<Pair<Instant, Instant>> {
        if (legs.isEmpty()) return emptyList()
        val shift = Duration.between(legs[0].first, targetFirstStart)
        return legs.map { (start, end) -> start.plus(shift) to end.plus(shift) }
    }

    /**
     * The tickets whose price changed since the save. Only a ticket priced in both answers, in the same currency and at a different
     * amount counts. An unknown, failed or missing price is never a change.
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

    /** "Price changed: €1.59 → €1.99 (ZET 60-minute ticket)", each amount shown by [money]. */
    fun priceLine(change: UsualPriceChange, money: (Double, String) -> String, t: (String) -> String): String =
        fmt(t("Price changed: %@ → %@ (%@)"), money(change.was, change.currency), money(change.now, change.currency), change.name)

    /** The item of a price change, keyed by ticket and new amount. */
    fun priceItem(change: UsualPriceChange, text: String): UsualCheckItem = UsualCheckItem("price|${change.productId}|${change.now}", text)

    private fun isPriced(fact: UsualPriceFact): Boolean = fact.state == TicketPriceState.PRICED && fact.amount != null

    // Helpers

    /** The calendar day of an instant in [zone]. */
    fun localDateOf(instant: Instant, zone: ZoneId): LocalDate = ZonedDateTime.ofInstant(instant, zone).toLocalDate()

    /** Wall time in [zone] to an instant (a gap moves forward an hour; an overlap takes the earlier instant). */
    fun wallToUtc(wall: java.time.LocalDateTime, zone: ZoneId): Instant = wall.atZone(zone).toInstant()

    private fun lineOrStop(label: String, t: (String) -> String): String = label.ifEmpty { t("This route") }

    private fun capitalise(text: String): String = if (text.isEmpty()) text else text[0].uppercaseChar() + text.substring(1)

    private fun fmt(template: String, vararg args: Any): String =
        try { String.format(java.util.Locale.ROOT, template, *args) } catch (e: java.util.IllegalFormatException) { template }
}

/**
 * The once-per-change rule: an item is announced once, keyed by its route and item. Seen within 14 days it is not announced again;
 * older, it is forgotten and may be announced again. Pure: [UsualRouteNotified] only reads and writes the map.
 */
object UsualNotifiedRules {
    const val EXPIRY_DAYS = 14L

    fun key(routeId: String, itemKey: String): String = "$routeId|$itemKey"

    /** True when an item first seen at [seen] is forgotten by [now]. */
    fun isExpired(seen: Instant, now: Instant): Boolean = Duration.between(seen, now) > Duration.ofDays(EXPIRY_DAYS)

    /** The item keys of one route not yet announced, in order, each once. */
    fun unseen(seen: Map<String, Instant>, routeId: String, itemKeys: List<String>, now: Instant): List<String> {
        val fresh = ArrayList<String>()
        val listed = HashSet<String>()
        for (itemKey in itemKeys) {
            val key = key(routeId, itemKey)
            if (!listed.add(key)) continue
            val firstSeen = seen[key]
            if (firstSeen != null && !isExpired(firstSeen, now)) continue
            fresh.add(itemKey)
        }
        return fresh
    }

    /**
     * Records the item keys of one route as seen. An item keeps the day it was first seen, so it is forgotten 14 days after that; one
     * that was forgotten is seen again from now. Then the forgotten ones are dropped. Returns the new map.
     */
    fun remember(seen: Map<String, Instant>, routeId: String, itemKeys: List<String>, now: Instant): Map<String, Instant> {
        val out = HashMap(seen)
        for (itemKey in itemKeys) {
            val key = key(routeId, itemKey)
            val firstSeen = out[key]
            if (firstSeen != null && !isExpired(firstSeen, now)) continue
            out[key] = now
        }
        return out.filterValues { !isExpired(it, now) }
    }
}

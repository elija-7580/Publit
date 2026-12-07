// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import java.time.DayOfWeek
import java.time.Duration
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class UsualRoutesTest {
    private val zagreb: ZoneId = ZoneId.of("Europe/Zagreb")

    private fun weekdays(leave: String = "07:30", lead: Int = 60) =
        UsualRouteRules.timingOf(UsualRouteRules.WEEKDAYS, leave, lead, notify = true, zone = zagreb, duration = Duration.ofMinutes(20))

    @Test
    fun dayBitsFollowMondayOne() {
        assertEquals(1, UsualRouteRules.dayBit(DayOfWeek.MONDAY))
        assertEquals(64, UsualRouteRules.dayBit(DayOfWeek.SUNDAY))
        assertTrue(UsualRouteRules.runsOn(UsualRouteRules.WEEKDAYS, DayOfWeek.FRIDAY))
        assertFalse(UsualRouteRules.runsOn(UsualRouteRules.WEEKDAYS, DayOfWeek.SATURDAY))
    }

    @Test
    fun timingNeedsNotifyZoneAndValidSchedule() {
        assertNull(UsualRouteRules.timingOf(UsualRouteRules.WEEKDAYS, "07:30", 60, notify = false, zone = zagreb, duration = Duration.ZERO))
        assertNull(UsualRouteRules.timingOf(UsualRouteRules.WEEKDAYS, "07:30", 60, notify = true, zone = null, duration = Duration.ZERO))
        assertNull(UsualRouteRules.timingOf(UsualRouteRules.WEEKDAYS, "7:30", 60, notify = true, zone = zagreb, duration = Duration.ZERO))
        assertNull(UsualRouteRules.timingOf(UsualRouteRules.WEEKDAYS, "07:30", 45, notify = true, zone = zagreb, duration = Duration.ZERO))
        assertNull(UsualRouteRules.timingOf(0, "07:30", 60, notify = true, zone = zagreb, duration = Duration.ZERO))
        assertNotNull(weekdays())
    }

    @Test
    fun morningCheckIsLeaveTimeLessLeadAndEveningIsKeptOnlyWhenEarlier() {
        val timing = weekdays(leave = "07:30", lead = 60)!!
        // Monday 2026-12-07 at 06:00 Zagreb time (CET, UTC+1): the Monday morning check is 06:30 Zagreb.
        val now = Instant.parse("2026-12-07T05:00:00Z")
        val checks = UsualRouteRules.plans(timing, now)
        val monday = checks.first { it.kind == UsualCheckKind.MORNING && UsualRouteRules.localDateOf(it.at, zagreb).dayOfWeek == DayOfWeek.MONDAY }
        assertEquals(Instant.parse("2026-12-07T05:30:00Z"), monday.at)
        // The evening check for Monday is Sunday 20:00 Zagreb, which is before Monday's morning check: kept.
        assertTrue(checks.any { it.kind == UsualCheckKind.EVENING && it.at == Instant.parse("2026-12-06T19:00:00Z") })
    }

    @Test
    fun nextCheckIsAfterNow() {
        val timing = weekdays(leave = "07:30", lead = 30)!!
        val now = Instant.parse("2026-12-07T06:00:00Z")
        val next = UsualRouteRules.next(timing, now)!!
        assertTrue(next.at.isAfter(now))
    }

    @Test
    fun windowIsTheTripWindowOrItsEndOfDayWhenOver() {
        val timing = weekdays(leave = "07:30", lead = 60)!!
        val check = UsualRouteRules.plans(timing, Instant.parse("2026-12-07T05:00:00Z")).first { it.kind == UsualCheckKind.MORNING }
        // Before the window starts, the window reads from its start.
        val before = UsualRouteRules.windowFor(check, Instant.parse("2026-12-07T05:40:00Z"), zagreb)
        assertEquals(check.windowStart, before.first)
        assertEquals(check.windowEnd, before.second)
        // A check that ran late reads to the end of the operator's day.
        val late = UsualRouteRules.windowFor(check, Instant.parse("2026-12-07T10:00:00Z"), zagreb)
        assertEquals(UsualRouteRules.endOfLocalDay(Instant.parse("2026-12-07T10:00:00Z"), zagreb), late.second)
    }

    @Test
    fun staleAfterThreeMinutesOrNever() {
        val now = Instant.parse("2026-12-07T10:00:00Z")
        assertTrue(UsualRouteRules.isStale(null, now))
        assertFalse(UsualRouteRules.isStale(now.minusSeconds(120), now))
        assertTrue(UsualRouteRules.isStale(now.minusSeconds(240), now))
    }

    @Test
    fun pricingDepartureIsTodayThenNextScheduledDay() {
        val leave = LocalTime.of(7, 30)
        // Monday 10:00 Zagreb: the leave time has passed, so Tuesday 07:30 Zagreb (a weekday) is priced.
        val now = Instant.parse("2026-12-07T09:00:00Z")
        assertEquals(Instant.parse("2026-12-08T06:30:00Z"), UsualRouteRules.pricingDeparture(now, zagreb, leave, UsualRouteRules.WEEKDAYS))
        // Before the leave time, today's departure is used.
        assertEquals(Instant.parse("2026-12-07T06:30:00Z"), UsualRouteRules.pricingDeparture(Instant.parse("2026-12-07T05:00:00Z"), zagreb, leave, UsualRouteRules.WEEKDAYS))
        // No schedule: priced from now.
        assertEquals(now, UsualRouteRules.pricingDeparture(now, zagreb, null, UsualRouteRules.WEEKDAYS))
    }

    @Test
    fun priceChangeNeedsTheSameCurrencyAndBothPriced() {
        val saved = listOf(UsualPriceFact(1, "60 min", TicketPriceState.PRICED, 1.59, "EUR"), UsualPriceFact(2, "Day", TicketPriceState.PRICED, 4.0, "EUR"))
        val now = listOf(UsualPriceFact(1, "60 min", TicketPriceState.PRICED, 1.99, "EUR"), UsualPriceFact(2, "Day", TicketPriceState.LOOKUP_FAILED, null, "EUR"))
        val changes = UsualRouteRules.priceChanges(saved, now)
        assertEquals(1, changes.size)
        assertEquals(1.59, changes[0].was, 0.0001)
        assertEquals(1.99, changes[0].now, 0.0001)
        val otherCurrency = UsualRouteRules.priceChanges(saved, listOf(UsualPriceFact(1, "60 min", TicketPriceState.PRICED, 1.99, "HRK")))
        assertTrue(otherCurrency.isEmpty())
    }

    @Test
    fun notifiedItemsAreAnnouncedOnceForFourteenDays() {
        val now = Instant.parse("2026-12-07T10:00:00Z")
        val seen = mapOf(UsualNotifiedRules.key(5, "a") to now.minus(Duration.ofDays(3)), UsualNotifiedRules.key(5, "b") to now.minus(Duration.ofDays(20)))
        val fresh = UsualNotifiedRules.unseen(seen, 5, listOf("a", "b", "b", "c"), now)
        assertEquals(listOf("b", "c"), fresh)
    }

    @Test
    fun scheduleParsesStrictHhMm() {
        assertEquals(LocalTime.of(7, 5), UsualRouteRules.parseLeaveAt("07:05"))
        assertNull(UsualRouteRules.parseLeaveAt("7:05"))
        assertNull(UsualRouteRules.parseLeaveAt("25:00"))
        assertEquals("07:05", UsualRouteRules.formatLeaveAt(LocalTime.of(7, 5)))
    }
}

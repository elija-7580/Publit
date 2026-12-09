// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.DayOfWeek
import java.time.Duration
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId

/** The usual routes' pure rules (ported from the MAUI app's UsualRoute rules): schedule, checks, windows, prices and the card's lines. */
class UsualRouteRulesTest {
    private val zagreb = ZoneId.of("Europe/Zagreb")
    /** The keys as the code writes them, read as Java formats (as L10n does when a key has no translation). */
    private val t: (String) -> String = { it.replace("%@", "%s").replace("%lld", "%d") }

    private fun weekdays0730() = UsualTiming(UsualRouteRules.WEEKDAYS, LocalTime.of(7, 30), 60, Duration.ofMinutes(30), zagreb)

    @Test fun dayBitsFollowTheServer() {
        assertEquals(1, UsualRouteRules.dayBit(DayOfWeek.MONDAY))
        assertEquals(64, UsualRouteRules.dayBit(DayOfWeek.SUNDAY))
        assertTrue(UsualRouteRules.runsOn(UsualRouteRules.WEEKDAYS, DayOfWeek.FRIDAY))
        assertFalse(UsualRouteRules.runsOn(UsualRouteRules.WEEKDAYS, DayOfWeek.SATURDAY))
    }

    @Test fun scheduleIsValidatedAsTheServerDoes() {
        assertTrue(UsualRouteRules.isValidSchedule(UsualRouteRules.WEEKDAYS, "07:30", 60))
        assertFalse(UsualRouteRules.isValidSchedule(0, "07:30", 60))
        assertFalse(UsualRouteRules.isValidSchedule(UsualRouteRules.WEEKDAYS, "7:30pm", 60))
        assertFalse(UsualRouteRules.isValidSchedule(UsualRouteRules.WEEKDAYS, "07:30", 45))
    }

    @Test fun noTimingWithoutNotificationsOrZone() {
        assertNull(UsualRouteRules.timingOf(UsualRouteRules.WEEKDAYS, "07:30", 60, false, zagreb, Duration.ZERO))
        assertNull(UsualRouteRules.timingOf(UsualRouteRules.WEEKDAYS, "07:30", 60, true, null, Duration.ZERO))
        assertNotNull(UsualRouteRules.timingOf(UsualRouteRules.WEEKDAYS, "07:30", 60, true, zagreb, Duration.ZERO))
    }

    @Test fun afterTheMorningCheckTheNextIsTheEveningBeforeTomorrow() {
        // Monday 7 December 2026, 10:00 in Zagreb (09:00 UTC).
        val now = Instant.parse("2026-12-07T09:00:00Z")
        val next = UsualRouteRules.next(weekdays0730(), now)!!
        assertEquals(UsualCheckKind.EVENING, next.kind)
        assertEquals(Instant.parse("2026-12-07T19:00:00Z"), next.at)
        // Its window is Tuesday's trip: 07:30 to 08:00 in Zagreb.
        assertEquals(Instant.parse("2026-12-08T06:30:00Z"), next.windowStart)
        assertEquals(Instant.parse("2026-12-08T07:00:00Z"), next.windowEnd)
    }

    @Test fun theMorningCheckComesLeadMinutesBeforeLeaving() {
        // Monday 21:00 in Zagreb: the evening check is gone, Tuesday 06:30 is next.
        val now = Instant.parse("2026-12-07T20:00:00Z")
        val next = UsualRouteRules.next(weekdays0730(), now)!!
        assertEquals(UsualCheckKind.MORNING, next.kind)
        assertEquals(Instant.parse("2026-12-08T05:30:00Z"), next.at)
    }

    @Test fun aWeekendIsSkippedToSundayEvening() {
        // Friday 11 December 2026, 21:00 in Zagreb: no weekend trips, so Sunday 20:00 (for Monday) is next.
        val now = Instant.parse("2026-12-11T20:00:00Z")
        val next = UsualRouteRules.next(weekdays0730(), now)!!
        assertEquals(UsualCheckKind.EVENING, next.kind)
        assertEquals(Instant.parse("2026-12-13T19:00:00Z"), next.at)
    }

    @Test fun theEveningCheckKeepsTheZoneOverTheSpringSwitch() {
        // Sunday 28 March 2027 is the switch to summer time in Zagreb: 20:00 that evening is 18:00 UTC.
        val now = Instant.parse("2027-03-28T12:00:00Z")
        val next = UsualRouteRules.next(weekdays0730(), now)!!
        assertEquals(UsualCheckKind.EVENING, next.kind)
        assertEquals(Instant.parse("2027-03-28T18:00:00Z"), next.at)
        assertEquals(Instant.parse("2027-03-29T05:30:00Z"), next.windowStart)
    }

    @Test fun anAlarmFindsTheCheckItWasArmedFor() {
        val timing = weekdays0730()
        val armed = Instant.parse("2026-12-08T05:30:00Z")
        assertEquals(UsualCheckKind.MORNING, UsualRouteRules.planAt(timing, armed)?.kind)
        assertNull(UsualRouteRules.planAt(timing, armed.plusSeconds(600)))
    }

    @Test fun theWindowStartsNowOnceTheTripHasBegun() {
        val check = UsualCheck(UsualCheckKind.MORNING, Instant.parse("2026-12-08T05:30:00Z"),
            Instant.parse("2026-12-08T06:30:00Z"), Instant.parse("2026-12-08T07:00:00Z"))
        val before = UsualRouteRules.windowFor(check, Instant.parse("2026-12-08T05:30:00Z"), zagreb)
        assertEquals(check.windowStart to check.windowEnd, before)
        val during = UsualRouteRules.windowFor(check, Instant.parse("2026-12-08T06:45:00Z"), zagreb)
        assertEquals(Instant.parse("2026-12-08T06:45:00Z"), during.first)
        // Over: to the end of the day in Zagreb.
        val after = UsualRouteRules.windowFor(check, Instant.parse("2026-12-08T08:00:00Z"), zagreb)
        assertEquals(Instant.parse("2026-12-08T23:00:00Z"), after.second)
    }

    @Test fun pricesAreAskedAtTheNextUsualDeparture() {
        // Monday 10:00 in Zagreb, after 07:30: Tuesday 07:30.
        val at = UsualRouteRules.pricingDeparture(Instant.parse("2026-12-07T09:00:00Z"), zagreb, LocalTime.of(7, 30), UsualRouteRules.WEEKDAYS)
        assertEquals(Instant.parse("2026-12-08T06:30:00Z"), at)
        // Friday 10:00: Monday 07:30.
        val friday = UsualRouteRules.pricingDeparture(Instant.parse("2026-12-11T09:00:00Z"), zagreb, LocalTime.of(7, 30), UsualRouteRules.WEEKDAYS)
        assertEquals(Instant.parse("2026-12-14T06:30:00Z"), friday)
    }

    @Test fun retimeKeepsEachLegsOffset() {
        val legs = listOf(Instant.parse("2026-12-01T07:00:00Z") to Instant.parse("2026-12-01T07:10:00Z"),
            Instant.parse("2026-12-01T07:15:00Z") to Instant.parse("2026-12-01T07:40:00Z"))
        val moved = UsualRouteRules.retime(legs, Instant.parse("2026-12-08T06:30:00Z"))
        assertEquals(Instant.parse("2026-12-08T06:45:00Z"), moved[1].first)
        assertEquals(Instant.parse("2026-12-08T07:10:00Z"), moved[1].second)
    }

    @Test fun onlyAKnownPriceInTheSameCurrencyIsAChange() {
        fun fact(id: Int, state: String, amount: Double?, currency: String = "EUR") = UsualPriceFact(id, "Ticket $id", state, amount, currency)
        val saved = listOf(fact(1, TicketPriceState.PRICED, 1.59), fact(2, TicketPriceState.PRICED, 2.0), fact(3, TicketPriceState.PRICE_UNKNOWN, null),
            fact(4, TicketPriceState.PRICED, 3.0))
        val now = listOf(fact(1, TicketPriceState.PRICED, 1.99), fact(2, TicketPriceState.LOOKUP_FAILED, null), fact(3, TicketPriceState.PRICED, 1.0),
            fact(4, TicketPriceState.PRICED, 3.0, "HRK"))
        val changes = UsualRouteRules.priceChanges(saved, now)
        assertEquals(1, changes.size)
        assertEquals(1.59, changes[0].was, 0.0)
        assertEquals(1.99, changes[0].now, 0.0)
    }

    private fun leg(alerts: Boolean = true, state: UsualLineState = UsualLineState.FOUND, cancellations: UsualCancellationFact? = null,
                    warnings: List<String> = emptyList()) =
        UsualLegFact("tram 2", "ZET", true, state, null, null, alerts, warnings, cancellations)

    @Test fun aLineNotInTheTimetableIsSaidAndNothingElse() {
        val lines = UsualRouteRules.legLines(leg(state = UsualLineState.NOT_FOUND), t)
        assertEquals(1, lines.size)
        assertTrue(lines[0].warning)
        assertTrue(lines[0].text.startsWith("Tram 2 is no longer in the timetable"))
    }

    @Test fun unreadAlertsAreNeverNoChanges() {
        val lines = UsualRouteRules.legLines(leg(alerts = false), t)
        assertTrue(lines.none { it.text.startsWith("No changes") })
        assertTrue(lines.any { it.text.contains("couldn't be read") })
    }

    @Test fun noChangesWithoutLiveDataSaysSo() {
        val lines = UsualRouteRules.legLines(leg(), t)
        assertEquals(1, lines.size)
        assertFalse(lines[0].warning)
        assertEquals("No changes reported for tram 2 today (ZET) (timetable only, no live data)", lines[0].text)
    }

    @Test fun cancellationsNameTheirSource() {
        val lines = UsualRouteRules.legLines(leg(cancellations = UsualCancellationFact(3, 12, 12, "ZET")), t)
        assertEquals("3 of 12 runs of tram 2 cancelled today (ZET's live data)", lines.single().text)
    }

    @Test fun aFailedCheckIsNeverClear() {
        val line = UsualRouteRules.failedStatus("tram 2", t)
        assertTrue(line.warning)
        assertEquals("Couldn't check tram 2 just now", line.text)
    }

    @Test fun itemsAreTheFactsWorthANotification() {
        val facts = listOf(leg(warnings = listOf("Detour via Savska")), leg())
        val items = UsualRouteRules.items(facts, emptyList(), t)
        assertEquals(listOf("warn|Detour via Savska"), items.map { it.key })
    }

    @Test fun staleAfterThreeMinutes() {
        val now = Instant.parse("2026-12-07T09:00:00Z")
        assertTrue(UsualRouteRules.isStale(null, now))
        assertFalse(UsualRouteRules.isStale(now.minusSeconds(120), now))
        assertTrue(UsualRouteRules.isStale(now.minusSeconds(240), now))
    }
}

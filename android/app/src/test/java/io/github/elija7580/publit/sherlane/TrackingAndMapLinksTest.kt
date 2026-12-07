// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import java.time.Duration
import java.time.Instant
import java.util.Base64
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TrackingRulesTest {
    private val due = Instant.parse("2026-12-07T09:00:00Z")

    @Test
    fun fixedRidesAreNeverReplacedOnTheRidersBehalf() {
        val now = Instant.parse("2026-12-07T08:00:00Z")
        assertTrue(TrackingRules.isFixed("RAIL", due, now))
        assertTrue(TrackingRules.isFixed("BUS", due, now)) // a bus 60 minutes away is fixed
        assertFalse(TrackingRules.isFixed("BUS", due, due.minus(Duration.ofMinutes(5))))
        assertFalse(TrackingRules.mayReplaceAutomatically(fixed = true))
        assertTrue(TrackingRules.mayReplaceAutomatically(fixed = false))
    }

    @Test
    fun trackingStopsTwoHoursAfterPlannedArrival() {
        val arrival = Instant.parse("2026-12-07T10:00:00Z")
        assertEquals(Instant.parse("2026-12-07T12:00:00Z"), TrackingRules.trackingStopsAt(arrival))
        assertFalse(TrackingRules.isTrackingOver(Instant.parse("2026-12-07T11:59:00Z"), arrival))
        assertTrue(TrackingRules.isTrackingOver(Instant.parse("2026-12-07T12:00:00Z"), arrival))
    }

    @Test
    fun missedOnlyAfterFifteenMinutesWithoutLiveDataOrWhenWalkedAway() {
        val beforeDue = due.minus(Duration.ofMinutes(1))
        assertEquals(DueState.UPCOMING, TrackingRules.dueState(due, beforeDue, hasLiveData = false, walkedAway = false))
        assertEquals(DueState.OVERDUE, TrackingRules.dueState(due, due.plus(Duration.ofMinutes(5)), hasLiveData = false, walkedAway = false))
        assertEquals(DueState.MISSED, TrackingRules.dueState(due, due.plus(Duration.ofMinutes(15)), hasLiveData = false, walkedAway = false))
        assertEquals(DueState.MISSED, TrackingRules.dueState(due, due.plus(Duration.ofMinutes(2)), hasLiveData = false, walkedAway = true))
        assertEquals(DueState.UPCOMING, TrackingRules.dueState(due, due.plus(Duration.ofMinutes(30)), hasLiveData = true, walkedAway = true))
    }

    @Test
    fun getOffReminderIsOnePerRideWhenNextAndEnabled() {
        assertTrue(TrackingRules.shouldSendGetOff(alightingIsNextStop = true, alreadySent = false, enabled = true))
        assertFalse(TrackingRules.shouldSendGetOff(alightingIsNextStop = true, alreadySent = true, enabled = true))
        assertFalse(TrackingRules.shouldSendGetOff(alightingIsNextStop = false, alreadySent = false, enabled = true))
        assertFalse(TrackingRules.shouldSendGetOff(alightingIsNextStop = true, alreadySent = false, enabled = false))
    }
}

class MapLinksTest {
    @Test
    fun planQueryNamesEachInputWithDotCoordinates() {
        val query = MapLinks.planQuery(
            PlanRequest(
                from = PlanPoint(45.8, 15.9, "Trg bana"),
                to = PlanPoint(45.9, 16.0, "Savski most"),
                at = "2026-12-07T09:00",
                picks = listOf("trip-a", "trip-b"),
            ),
        )
        assertTrue(query.contains("planfrom=45.800000,15.900000"))
        assertTrue(query.contains("planfromlabel=Trg%20bana"))
        assertTrue(query.contains("planto=45.900000,16.000000"))
        assertTrue(query.contains("planat=2026-12-07T09%3A00"))
        assertTrue(query.contains("planpick=trip-a,trip-b"))
    }

    @Test
    fun flaggedIsCommaSeparatedAndEmptyWhenNone() {
        assertEquals("flagged=s-a,s-b", MapLinks.flaggedQuery(listOf("s-a", "s-b")))
        assertEquals("", MapLinks.flaggedQuery(emptyList()))
    }

    @Test
    fun fragmentDecodesBackToTheLegs() {
        val leg = RouteLeg(mode = "BUS", isTransit = true, startTime = "2026-12-07T09:00:00Z", endTime = "2026-12-07T09:30:00Z",
            fromName = "A", fromLat = 45.8, fromLon = 15.9, toName = "B", toLat = 45.9, toLon = 16.0)
        val fragment = SavedTripFragment.build(listOf(leg))!!
        assertTrue(fragment.startsWith("#gttrip="))
        val json = String(Base64.getUrlDecoder().decode(fragment.removePrefix("#gttrip=")), Charsets.UTF_8)
        assertTrue(json.contains("\"legs\""))
        assertTrue(json.contains("\"start\":\"2026-12-07T09:00:00Z\""))
        assertNull(SavedTripFragment.build(emptyList()))
    }

    @Test
    fun entryUrlKeepsTheFragmentAfterTheSessionRoute() {
        val url = mapEntryUrl("ticket", "https://api.example.test/", "en", listOf("s-a"), null, "#gttrip=abc")
        assertTrue(url.startsWith("https://api.example.test/app/session/web?ticket=ticket&next="))
        assertTrue(url.endsWith("#gttrip=abc"))
        assertTrue(url.contains("flagged%3Ds-a") || url.contains("flagged=s-a"))
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.Reach
import io.github.elija7580.publit.data.SmartRouting
import io.github.elija7580.publit.data.TripStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.Instant

/**
 * Calmer route cards (iOS build 114, Publit#213; port of Publit-Android#67): a much later look-alike route goes
 * (cases from iOS SmartRoutingTests), and the leave line says "Departs in …" / "Board here" when the route
 * starts with the ride, the clock time beyond the hour (iOS Reach.leaveText) and nothing then on the card.
 */
class RouteListTest {
    private val t0 = Instant.ofEpochSecond(1_791_360_000)
    private fun time(m: Int) = t0.plusSeconds(m * 60L)
    private fun place(n: String) = Place(name = n, stopId = n, lat = 48.0, lon = 16.0)
    private fun leg(mode: String, from: String, to: String, start: Int, end: Int) =
        Leg(mode = mode, from = place(from), to = place(to), duration = (end - start) * 60, startTime = time(start), endTime = time(end),
            scheduledStartTime = time(start), scheduledEndTime = time(end), realTime = false,
            tripId = if (mode == "WALK") null else "$mode-$from-$start")
    private fun route(id: String, legs: List<Leg>) =
        Itinerary(id = id, duration = (legs.last().endTime.epochSecond - legs.first().startTime.epochSecond).toInt(),
            startTime = legs.first().startTime, endTime = legs.last().endTime, legs = legs,
            transfers = maxOf(0, legs.count { it.mode != "WALK" } - 1))
    private val head = listOf(leg("WALK", "Home", "A", 0, 6), leg("BUS", "A", "B", 6, 53), leg("BUS", "B", "C", 70, 121))

    @Test fun aMuchLaterLookAlikeGoes() {
        val walkOn = route("walk", head + leg("WALK", "C", "D", 122, 145))
        val rideOn = route("ride", head + listOf(leg("BUS", "C", "D", 165, 169), leg("WALK", "D", "D", 169, 171)))
        assertEquals(listOf("walk"), SmartRouting.pruned(listOf(walkOn, rideOn)).map { it.id })
        // Only 5 min earlier for 20 min more walking: both stay.
        val close = route("close", head + listOf(leg("BUS", "C", "D", 140, 148), leg("WALK", "D", "D", 148, 150)))
        assertEquals(2, SmartRouting.pruned(listOf(walkOn, close)).size)
    }

    private val walkFirst = route("w", listOf(leg("WALK", "Home", "A", 0, 6), leg("BUS", "A", "B", 6, 30)))
    private val boardFirst = route("b", listOf(leg("BUS", "A", "B", 0, 24)))

    /** SavedTripRow: the two AtStopTests departures, then the day outside the countdown. */
    @Test fun savedTripCountsDownUntilDepartureOnly() {
        val bus = leg("BUS", "A", "B", 4, 20)
        val out = route("x", listOf(bus))
        val across = route("x", listOf(leg("WALK", "Home", "A", 0, 1), bus))
        assertEquals(L10n.f("Departs in %lld min", 3), Reach.savedLeaveText(out, time(1)))
        assertEquals(L10n.t("Board here"), Reach.savedLeaveText(out, time(4)))
        assertEquals(L10n.f("Leave in %lld min", 3), Reach.savedLeaveText(across, time(-3)))
        assertEquals(L10n.f("Leave in %lld min", 60), Reach.savedLeaveText(across, time(-60)))
        assertNull(Reach.savedLeaveText(across, time(-61)))
        assertNull(Reach.savedLeaveText(out, time(5)))
    }

    @Test fun leaveTextCountsDownWithinTheHour() {
        assertEquals(L10n.f("Leave in %lld min", 6), Reach.leaveText(walkFirst, 6))
        assertEquals(L10n.t("Leave now"), Reach.leaveText(walkFirst, 0))
        assertEquals(L10n.f("Departs in %lld min", 4), Reach.leaveText(boardFirst, 4))
        assertEquals(L10n.t("Board here"), Reach.leaveText(boardFirst, 0))
    }

    @Test fun leaveTextShowsTheClockBeyondTheHour() {
        assertEquals(L10n.f("Leave at %@", Fmt.time(walkFirst.startTime, null)), Reach.leaveText(walkFirst, 320))
        assertEquals(L10n.f("Departs at %@", Fmt.time(boardFirst.startTime, null)), Reach.leaveText(boardFirst, 61))
        assertEquals(L10n.f("Leave in %lld min", 60), Reach.leaveText(walkFirst, 60))
    }

    @Test fun theCardSaysNothingBeyondTheHour() {
        assertNull(Reach.cardLeaveText(walkFirst, 61))
        assertEquals(L10n.t("Board here"), Reach.cardLeaveText(boardFirst, -2))
        assertEquals(L10n.t("Walk all the way"), Reach.cardLeaveText(route("d", listOf(leg("WALK", "Home", "Office", 0, 20))), 300))
    }

    /** The live notification before leaving, standing at the stop: "Departs in 4 min", not "Leave in 4 min". */
    @Test fun theTripStatusSaysDepartsWhenTheRouteStartsWithTheRide() {
        assertEquals(L10n.f("Departs in %lld min", 4), TripStatus.at(time(-4), boardFirst).headline)
        assertEquals(L10n.f("Leave in %lld min", 4), TripStatus.at(time(-4), walkFirst).headline)
    }
}

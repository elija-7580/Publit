// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.PlanVia
import io.github.elija7580.publit.ui.Endpoint
import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.ui.PlanState
import io.github.elija7580.publit.ui.Recent
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.Instant

class PlanResetTest {
    private val stop = Endpoint.At("Stop", LatLon(48.1, 11.5))
    private val other = Endpoint.At("Other", LatLon(48.2, 11.6))

    @Test fun routeFromStopKeepsOtherDestinationButNeverBothEnds() {
        val plan = PlanState(to = other).withEndpoint(stop, destination = false)
        assertEquals(stop, plan.from)
        assertEquals(other, plan.to)
        val same = PlanState(to = stop).withEndpoint(stop, destination = false)
        assertEquals(stop, same.from)
        assertEquals(null, same.to)
        assertEquals(Endpoint.Here, same.withEndpoint(stop, destination = true).from)
    }

    @Test fun routeFromStationKeepsItsIdAndTheOtherEnd() {
        val station = stop.copy(stopId = "stop")
        val plan = PlanState(to = other).withEndpoint(station, destination = false)
        assertEquals("stop", plan.from.stopId)
        assertEquals(other, plan.to)
        assertEquals(false, plan.searched)
        val same = plan.withEndpoint(station.copy(name = "Stop 1"), destination = true)
        assertEquals(Endpoint.Here, same.from)
        assertEquals("stop", same.to?.stopId)
    }

    @Test fun clearingDestinationNeedsSearchAgain() {
        val form = PlanState().withEndpoint(stop, destination = true)
        assertEquals(false, form.searched)
        val edited = form.copy(searched = true).withEndpoint(other, destination = true)
        assertEquals(true, edited.searched)
        assertEquals(false, edited.withEndpoint(other, destination = false).searched)
    }

    @Test fun savedConnectionAndSharedPlaceLeaveNowAfterAnAreaOrLastConnectionSearch() {
        val old = PlanState(time = Instant.EPOCH, arriveBy = true, lastConnection = true, fromRadiusKm = 2,
            toRadiusKm = 5, previousCursor = "stale", error = "old")
        val connection = old.forRoute(stop, other)
        assertEquals(PlanState(from = stop, to = other), connection)
        assertEquals(PlanState(to = stop), old.forRoute(Endpoint.Here, stop))
    }

    @Test fun sharedDepartureAndAppointmentUseDistinctMinimumTimes() {
        val now = Instant.ofEpochSecond(1_800_000_000)
        val old = PlanState(toRadiusKm = 5, lastConnection = true)
        val stale = now.minusSeconds(1)
        val future = now.plusSeconds(600)
        assertEquals(now, old.timedRoute(stop, other, stale, true, now).time)
        assertEquals(future, old.timedRoute(stop, other, future, true, now).time)
        val appointment = old.timedRoute(Endpoint.Here, other, stale, false, now)
        assertEquals(PlanState(to = other, time = now.plusSeconds(60), arriveBy = true), appointment)
        assertEquals(future, old.timedRoute(Endpoint.Here, other, future, false, now).time)
    }

    /** TransitEnhancementTests.testReplayingAnOldSearchGetsFreshDepartures. */
    @Test fun oldSearchUsesNowButFutureArrivalAndLastConnectionKeepTheirMode() {
        val now = Instant.ofEpochSecond(1_800_000_000)
        val old = Recent(Endpoint.Here, stop, now.minusSeconds(86400), arriveBy = true)
        val form = PlanState(from = other, lastConnection = true)
        assertEquals(PlanState(to = stop), old.applyTo(form, now))
        assertEquals(PlanState(to = stop, lastConnection = true), old.copy(lastConnection = true).applyTo(form, now))
        val future = now.plusSeconds(86400)
        assertEquals(PlanState(to = stop, time = future, arriveBy = true), old.copy(time = future).applyTo(form, now))
        assertEquals(PlanState(to = stop), Recent(Endpoint.Here, stop).applyTo(form, now))
        assertEquals(false, old.key == old.copy(to = stop.copy(point = other.point)).key)
    }

    @Test fun swapNeedsDestinationAndReversesStopsWithTheirStay() {
        val form = PlanState(from = stop, vias = listOf(PlanVia("c","c",15), PlanVia("a","a")))
        assertEquals(form, form.swapped())
        val swapped = form.copy(to = other).swapped()
        assertEquals(other, swapped.from)
        assertEquals(stop, swapped.to)
        assertEquals(listOf("a", "c"), swapped.vias.map { it.stopId })
        assertEquals(15, swapped.vias.last().stayMinutes)
    }

    @Test fun routeFromHereClearsPreviousResultsAndCursors() {
        val stale = Itinerary("a", 60, Instant.EPOCH, Instant.EPOCH.plusSeconds(60), legs = emptyList())
        val state = PlanState(to = null, loadingMore = true, loading = true, opened = stale, walkOnly = stale,
            routes = listOf(stale), searched = true, error = "old", note = "old", nextCursor = "b", previousCursor = "c")
        assertEquals(PlanState(), state.withoutResults())
    }
}

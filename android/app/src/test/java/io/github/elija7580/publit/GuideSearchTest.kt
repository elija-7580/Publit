// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.*
import java.time.Instant
import org.junit.Assert.*
import org.junit.Test

class GuideSearchTest {
    private fun at(m: Int) = Instant.ofEpochSecond(1_791_360_000L + m * 60L)
    private fun bus(id: String, start: Int, end: Int, line: String, cancelled: Boolean = false): Itinerary {
        val leg = Leg("BUS", Place("A", lat = 48.2, lon = 16.37), Place("B", lat = 48.21, lon = 16.38),
            (end - start) * 60, at(start), at(end), routeShortName = line, cancelled = cancelled)
        return Itinerary(id, leg.duration, leg.startTime, leg.endTime, legs = listOf(leg))
    }

    @Test fun planPlaceFromStationQuery() {
        val vienna = io.github.elija7580.publit.core.LatLon(48.185, 16.376)
        val salzburg = io.github.elija7580.publit.core.LatLon(47.813, 13.045)
        val from = "at-Railway-Current-Reference-Data-2026_at:49:1349:0:28"
        val to = "at-Railway-Current-Reference-Data-2026_at:45:50002:0:8"
        assertEquals(from, TransitousClient.planPlace(vienna, from))
        assertEquals(to, TransitousClient.planPlace(salzburg, to))
        assertEquals(salzburg.apiValue, TransitousClient.planPlace(salzburg, null))
        assertEquals(salzburg.apiValue, TransitousClient.planPlace(salzburg, ""))
    }

    @Test fun aDroppedExtraFinishesTheLoadingState() = kotlinx.coroutines.runBlocking {
        var clock = 0L
        val budget = PlanBudget { clock.also { clock += 21_000 } }
        repeat(2) { budget.enter(false) }
        try {
            GuideSearch.request {
                assertTrue(PlanBudget.isExtra())
                budget.enter(true)
                emptyList()
            }
            fail("Expected the extra to be dropped")
        } catch (_: java.io.IOException) {
            assertFalse(PlanBudget.isExtra())
            assertEquals(2, budget.inFlight())
        }
    }

    @Test fun transferUsesArrivalEvenWithoutGps() {
        val incoming = bus("a",0,30,"1").legs.single()
        val point = GuideSearch.start(null, incoming)!!
        assertEquals(at(30), point.time)
        assertEquals(incoming.to.coordinate, point.from)
        assertEquals("B", point.name)
        assertNull(GuideSearch.start(null, null))
        assertNull(GuideSearch.start(incoming.from.coordinate, null)!!.time)
    }

    @Test fun choicesFromBuild48Tests() {
        val found = listOf(bus("a",0,30,"1"), bus("b",10,50,"2"), bus("c",12,40,"3"), bus("d",15,35,"4",true))
        assertEquals(listOf("c","b"), TripAlternative.choices(found, at(5)).map { it.id })
        assertEquals("c", TripAlternative.choices(found, at(5), 1).single().id)
        val trip = found.first()
        assertEquals(8, TripAlternative.minutesLater(bus("b",10,38,"2"), trip))
        assertEquals(-5, TripAlternative.minutesLater(bus("c",5,25,"3"), trip))
        assertEquals(0, TripAlternative.minutesLater(trip, trip))
    }
}

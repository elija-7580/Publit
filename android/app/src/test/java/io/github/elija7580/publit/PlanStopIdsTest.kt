// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.FirstMile
import io.github.elija7580.publit.data.GeocodeMatch
import io.github.elija7580.publit.data.PlanVia
import io.github.elija7580.publit.data.SavedPlace
import io.github.elija7580.publit.data.TransitousClient
import io.github.elija7580.publit.ui.Endpoint
import io.github.elija7580.publit.ui.PlanState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PlanStopIdsTest {
    private val from = LatLon(48.40908, 15.60499)
    private val to = LatLon(48.20820, 15.62404)
    private val stop = GeocodeMatch("STOP", "Krems", "at-PTA-Eastern-Region-Flex-2026_Pat:43:3993", from.lat, from.lon)

    /** TransitEnhancementTests.testStopsAreRoutedByTheirIdNotTheirCoordinates. */
    @Test fun stopsAreRoutedByTheirIdNotTheirCoordinates() {
        val state = PlanState(from = Endpoint.At.of(stop), to = Endpoint.At("Address", to))
        val page = state.page(FirstMile.WALK)
        assertEquals("at-PTA-Eastern-Region-Flex-2026_Pat:43:3993", TransitousClient.planPlace(from, page.fromStop))
        assertEquals("48.2082,15.62404", TransitousClient.planPlace(to, page.toStop))
        val saved = SavedPlace("s", "Krems", lat = 48.4, lon = 15.6, stopId = "x")
        assertEquals("x", Endpoint.At.of(saved).stopId)
        assertNull(Endpoint.Here.stopId)
    }

    @Test fun selectionKeepsOnlyRealStopsAndRecognisesTheSameStopUnderAnotherName() {
        assertNull(Endpoint.At.of(stop.copy(type = "ADDRESS", id = "osm:123")).stopId)
        assertNull(Endpoint.At.of(stop.copy(id = "  ")).stopId)
        val home = Endpoint.At.of(stop, "Home")
        assertEquals("Home", home.name)
        assertEquals(stop.id, home.stopId)
        val state = PlanState(to = home).withEndpoint(Endpoint.At.of(stop), destination = false)
        assertNull(state.to)
        assertEquals(Endpoint.Here, state.withEndpoint(home, destination = true).from)
    }

    /** SectionPlanTests.testStopsInBetweenGoToTheServerInOrderWithTheirStays, also on later pages. */
    @Test fun eachPageUsesTheActualFirstMileAndKeepsDestinationAndVias() {
        val vias = listOf(PlanVia("A", "a", 10), PlanVia("B", "b", 0))
        val state = PlanState(from = Endpoint.At("Start", from, "a"), to = Endpoint.At("End", to, "b"), vias = vias)
        for (cursor in listOf(null, "earlier", "later")) {
            for (mode in FirstMile.entries) {
                val page = state.page(mode, cursor)
                assertEquals(cursor, page.cursor)
                assertEquals(if (mode == FirstMile.WALK) "a" else null, page.fromStop)
                assertEquals("b", page.toStop)
                val query = PlanVia.query(page.vias).toMap()
                assertEquals("a,b", query["via"])
                assertEquals("10,0", query["viaMinimumStay"])
            }
        }
        val back = state.swapped().page(FirstMile.WALK)
        assertEquals("b", back.fromStop)
        assertEquals("a", back.toStop)
        assertEquals(vias.reversed(), back.vias)
    }
}

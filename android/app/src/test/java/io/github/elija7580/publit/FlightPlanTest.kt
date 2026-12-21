// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.FlightInfo
import io.github.elija7580.publit.data.FlightPlan
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import java.time.ZoneOffset

/** "To my flight" (#381), same cases as iOS FlightPlanTests. */
class FlightPlanTest {
    @Test fun findsTheAirportOfADestination() {
        assertEquals("VIE", FlightPlan.airportAt(LatLon(48.1203, 16.5631))?.iata)
        assertEquals("FRA", FlightPlan.airportAt(LatLon(50.0510, 8.5706))?.iata)
        assertNull(FlightPlan.airportAt(LatLon(48.2085, 16.3721)))
        assertEquals("VIE", FlightPlan.airportAt(LatLon(48.1300, 16.6200), "Flughafen Wien Ost")?.iata)
        assertNull(FlightPlan.airportAt(LatLon(48.1300, 16.6200), "Fischamend"))
        assertTrue(FlightPlan.all.size > 400)
    }

    @Test fun arriveEarlierOutsideSchengenAndLaterWithHandLuggage() {
        val vie = FlightPlan.airport("VIE")!!; val muc = FlightPlan.airport("MUC")!!; val lhr = FlightPlan.airport("LHR")!!
        val dep = Instant.ofEpochSecond(1_800_000_000)
        assertEquals(dep.minusSeconds(120 * 60), FlightInfo(dep, vie, muc, false).arriveBy)
        assertEquals(dep.minusSeconds(180 * 60), FlightInfo(dep, vie, lhr, false).arriveBy)
        assertEquals(dep.minusSeconds(90 * 60), FlightInfo(dep, vie, null, true).arriveBy)
        assertFalse(FlightPlan.withinSchengen(lhr, vie))
    }

    @Test fun searchAndTrainComparison() {
        assertEquals("MUC", FlightPlan.search("muc").first().iata)
        assertEquals("ZRH", FlightPlan.search("Zurich").first().iata)
        assertTrue(FlightPlan.search("x").isEmpty())
        val vie = FlightPlan.airport("VIE")!!
        assertTrue(FlightPlan.compareTrain(vie, FlightPlan.airport("MUC")!!))
        assertFalse(FlightPlan.compareTrain(vie, FlightPlan.airport("LIS")!!))
        val url = FlightPlan.searchUrl(vie, FlightPlan.airport("MUC"), Instant.ofEpochSecond(1_800_000_000), ZoneOffset.UTC)
        assertEquals("https://duckduckgo.com/?q=flights+VIE+to+MUC+2027-01-15", url)
    }
}

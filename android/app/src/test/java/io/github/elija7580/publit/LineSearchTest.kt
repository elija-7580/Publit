// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.LineSearch
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.StopTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** #428: lines around you by name in the stop search of Nearby (iOS `LineCatalog.byName`). */
class LineSearchTest {
    private val t0 = Instant.parse("2026-12-17T08:00:00Z")

    private fun st(line: String, mode: String, stop: String, lat: Double, headsign: String) =
        StopTime(place = Place(name = stop, stopId = stop, lat = lat, lon = 16.0, departure = t0), mode = mode,
            headsign = headsign, routeShortName = line, tripId = "$line-$stop-$headsign")

    private val board = listOf(
        st("U6", "SUBWAY", "Far", 48.01, "Floridsdorf"),
        st("U6", "SUBWAY", "Near", 48.0, "Floridsdorf"),
        st("U6", "SUBWAY", "Near", 48.0, "Siebenhirten"),
        st("U6", "SUBWAY", "Near", 48.0, "Floridsdorf"),
        st("13A", "BUS", "Near", 48.0, "Hauptbahnhof"),
        st("1", "TRAM", "Near", 48.0, "Prater"),
        st("10", "TRAM", "Near", 48.0, "Dornbach"),
    )

    @Test fun linesByNameAtTheirClosestStop() {
        val lines = LineSearch.lines(board, LatLon(48.0, 16.0))
        val u6 = LineSearch.byName("Linie u 6", lines)
        assertEquals(listOf("U6"), u6.map { it.line.lineName })
        assertEquals("Near", u6.first().line.stopName)
        assertEquals("Floridsdorf", u6.first().towards)
        val ones = LineSearch.byName("1", lines).map { it.line.lineName }
        assertEquals("1", ones.first())
        assertEquals(setOf("1", "10", "13A"), ones.toSet())
        assertEquals(listOf("13A"), LineSearch.byName("13", lines).map { it.line.lineName })
        assertTrue("a destination is for the stop search", LineSearch.byName("Prater", lines).isEmpty())
        assertTrue(LineSearch.byName(" ", lines).isEmpty())
    }
}

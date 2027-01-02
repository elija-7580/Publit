// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.StopGrouping
import io.github.elija7580.publit.data.StopTime
import io.github.elija7580.publit.data.StopTimesResponse
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** "Departures" on a stop of a trip (iOS Publit#130, TripView): which board the stop opens. */
class TripStopDeparturesTest {
    private fun place(stopId: String? = null, parentId: String? = null) =
        Place(name = "Karlsplatz", stopId = stopId, parentId = parentId, lat = 48.2, lon = 16.37)

    @Test fun aPlatformOpensItsStation() {
        assertEquals("at:49:1000", place(stopId = "at:49:1000:0:1", parentId = "at:49:1000").boardId)
    }

    @Test fun aStopWithoutStationOpensItself() {
        assertEquals("at:49:1000:0:1", place(stopId = "at:49:1000:0:1").boardId)
    }

    @Test fun aBarePointHasNoBoard() {
        assertNull(place().boardId)
        assertNull(place(stopId = " ").boardId)
    }

    @Test fun anEmptyStationFallsBackToTheStop() {
        assertEquals("at:49:1000:0:1", place(stopId = "at:49:1000:0:1", parentId = "").boardId)
    }

    @Test fun marienplatzIncludesTheOtherFeedsButNotViktualienmarkt() {
        // CoreTests.testMergesPlatformsOfOneStationWithDifferentParentIds, on the station board.
        val json = Json { ignoreUnknownKeys = true; explicitNulls = false; coerceInputValues = true }
        val raw = java.io.File("../../Tests/Fixtures/stoptimes_marienplatz.json").readText()
        val list = json.decodeFromString(StopTimesResponse.serializer(), raw).stopTimes
        val board = StopGrouping.sameStation(list, "de-DELFI_de:09162:2", "Marienplatz")
        assertEquals(35, board.size)
        assertEquals(list.filter { it.place.name == "Marienplatz" }, board)
        assertEquals(true, board.map { it.place.stationId }.distinct().size > 1)
    }

    @Test fun idsAndWholeWordsInEitherDirectionWithFallback() {
        fun row(id: String, name: String, parent: String? = null) =
            StopTime(place(id, parent).copy(name = name), mode = "TRAM", tripId = id)
        val matching = listOf(row("1", "Anders"), row("2", "Anders", "1"), row("3", "Kärlsplatz U1"), row("4", "Karlsplatz"))
        val other = listOf(row("5", "Karlsplatzstraße"))
        assertEquals(matching, StopGrouping.sameStation(matching + other, "1", "KARLSPLATZ"))
        assertEquals(matching, StopGrouping.sameStation(matching + other, "1", "Karlsplatz U1"))
        assertEquals(other, StopGrouping.sameStation(other, "1", "Karlsplatz"))
    }
}

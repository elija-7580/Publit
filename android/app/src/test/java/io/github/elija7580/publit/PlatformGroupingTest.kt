// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.LineGrouping
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.PlatformChoice
import io.github.elija7580.publit.data.PlatformGrouping
import io.github.elija7580.publit.data.StopTime
import io.github.elija7580.publit.data.StopTimesResponse
import io.github.elija7580.publit.data.UpcomingStopsSerializer
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** Wish #57 (Publit#348): one platform or bay of a station at a time. Data shaped like Wien Karlsplatz on Transitous. */
class PlatformGroupingTest {
    private fun st(trip: String, line: String, name: String, stopId: String, track: String?, minute: Long, mode: String = "BUS") =
        StopTime(Place(name, stopId, lat = 48.2 + minute / 1e4, lon = 16.37, departure = Instant.ofEpochSecond(1_800_000_000 + minute * 60),
            track = track), mode, tripId = trip, routeShortName = line)

    private val board = listOf(
        st("t1", "4A", "Wien Karlsplatz", "k:10", "2", 1),
        st("t2", "U1", "Wien Karlsplatz", "k:14", "1", 2, "SUBWAY"),
        st("t3", "59A", "Wien Oper/Karlsplatz", "o:2", "B", 3),
        st("t4", "4A", "Wien Karlsplatz", "k:9", "2", 4),
        st("t5", "2", "Wien Karlsplatz", "k:2", null, 5, "TRAM"),
        st("t6", "U1", "Wien Karlsplatz", "k:15", "1", 6, "SUBWAY"),
    )

    private val json = Json { ignoreUnknownKeys = true; explicitNulls = false; coerceInputValues = true }

    private fun fixture(name: String) = json.decodeFromString(StopTimesResponse.serializer(),
        java.io.File("../../Tests/Fixtures/$name.json").readText()).stopTimes

    /** StationViewsTests: Staroměstská, the same tram in opposite directions. */
    @Test fun praguePlatformHeadersAndSelection() {
        val list = fixture("stoptimes_prague_next_stops")
        val groups = PlatformGrouping.groups(list)
        val a = groups.first { it.label == "A" && it.name == "Staroměstská" }
        val b = groups.first { it.label == "B" && it.name == "Staroměstská" }
        assertEquals(setOf("17", "18"), a.lines.map { it.lineName }.toSet())
        assertEquals(listOf("17"), b.lines.map { it.lineName })
        assertEquals("Karlovy lázně", a.ways.first().first())
        assertEquals("Právnická fakulta", b.ways.first().first())
        assertTrue(a.ways.size <= 2)
        assertEquals("Platform A", a.title)
        assertEquals(list.size, groups.sumOf { it.departures.size })
        val labels = groups.mapNotNull { it.label }
        assertEquals(labels.sortedWith(LineGrouping::naturalCompare), labels)
        assertEquals(listOf(a), PlatformGrouping.visible(groups, a.id))
        assertEquals(groups, PlatformGrouping.visible(groups, "gone|track|Z"))
        assertEquals(groups, PlatformGrouping.visible(groups, null))
        assertEquals(PlatformGrouping.Mode.PLATFORMS, PlatformGrouping.initial(byPlatform = true, exact = false))
        assertEquals(PlatformGrouping.Mode.DEPARTURES, PlatformGrouping.initial(byPlatform = true, exact = true))
        assertEquals(PlatformGrouping.Mode.DEPARTURES, PlatformGrouping.initial(byPlatform = false, exact = false))
    }

    /** NextStopTests: the first three stops survive a round trip, older boards still open. */
    @Test fun nextStopsAreShortAndDistinctFromTheDestination() {
        val list = fixture("stoptimes_prague_next_stops")
        val south = list.first { it.routeShortName == "17" && it.headsign == "Libuš" }
        val north = list.first { it.routeShortName == "17" && it.headsign == "Vozovna Kobylisy" }
        assertEquals("Karlovy lázně", south.nextStopName)
        assertEquals("Právnická fakulta", north.nextStopName)
        assertEquals("A", south.place.track)
        assertEquals("B", north.place.track)
        assertTrue(list.all { it.nextStops.size <= 3 && it.nextStopName != null })
        val first = list.first()
        assertNull(first.copy(nextStops = listOf(first.place.name, first.headsign)).nextStopName)
        assertEquals("Somewhere", first.copy(nextStops = listOf(first.place.name, "Somewhere", first.headsign)).nextStopName)
        val encoded = json.encodeToString(UpcomingStopsSerializer, listOf("A", "B", "C", "D"))
        assertEquals(listOf("A", "B", "C"), json.decodeFromString(UpcomingStopsSerializer, encoded))
        val old = fixture("stoptimes")
        assertTrue(old.isNotEmpty() && old.all { it.nextStopName == null })
        assertTrue(PlatformGrouping.groups(old).all { it.ways.isEmpty() })
    }

    @Test fun boardRequestsAskForStops() {
        val source = java.io.File("src/main/java/io/github/elija7580/publit/data/TransitousClient.kt").readText()
        assertEquals(3, source.split("\"fetchStops\"").size)
    }

    @Test fun platformsByNameAndTrack() {
        val groups = PlatformGrouping.groups(board)
        // Track "2" on two stop IDs is one platform; the stop without a track is its own.
        assertEquals(listOf("1", "2", "B", null), groups.map { it.label })
        assertEquals(board.size, groups.sumOf { it.departures.size })
        assertEquals("2", groups.last().pinText)
        assertEquals(listOf("4A"), groups[1].lines.map { it.lineName })
    }

    @Test fun boardNarrowsToOnePlatform() {
        val two = PlatformGrouping.groups(board).first { it.label == "2" }
        val only = PlatformGrouping.departures(board, two.id)
        assertEquals(listOf("t1", "t4"), only.map { it.tripId })
        // No choice, or a platform with nothing leaving now: the whole board.
        assertEquals(board, PlatformGrouping.departures(board, null))
        assertEquals(board, PlatformGrouping.departures(board, "gone|track|Z"))
        assertTrue(PlatformGrouping.departures(emptyList(), two.id).isEmpty())
    }

    @Test fun sharedBoardUsesTheVisiblePlatformUnlessViewingAllLines() {
        val two = PlatformGrouping.groups(board).first { it.label == "2" }
        for (tab in listOf(PlatformGrouping.Mode.DEPARTURES, PlatformGrouping.Mode.PLATFORMS)) {
            assertEquals(listOf("t1", "t4"), PlatformGrouping.forBoard(board, two.id, tab).map { it.tripId })
            assertEquals(board, PlatformGrouping.forBoard(board, "gone|track|Z", tab))
        }
        assertEquals(board, PlatformGrouping.forBoard(board, two.id, PlatformGrouping.Mode.LINES))
    }

    @Test fun noTracksStillGroupsByStop() {
        val plain = board.map { it.copy(place = it.place.copy(track = null)) }
        assertTrue(PlatformGrouping.groups(plain).all { it.label == null })
    }

    @Test fun choiceIsKeptPerStopAndBounded() {
        var entries = PlatformChoice.update(emptyList(), "s1", "x|track|B")
        entries = PlatformChoice.update(entries, "s2", "x|track|2")
        val decoded = PlatformChoice.decode(PlatformChoice.encode(entries)).toMap()
        assertEquals("x|track|B", decoded["s1"])
        assertEquals("x|track|2", decoded["s2"])
        entries = PlatformChoice.update(entries, "s1", null)
        assertNull(entries.toMap()["s1"])
        for (i in 0..PlatformChoice.LIMIT) entries = PlatformChoice.update(entries, "n$i", "p")
        assertEquals(PlatformChoice.LIMIT, entries.size)
        assertNull(entries.toMap()["s2"])
        assertEquals("p", entries.toMap()["n${PlatformChoice.LIMIT}"])
        assertTrue(PlatformChoice.decode(null).isEmpty())
    }
}

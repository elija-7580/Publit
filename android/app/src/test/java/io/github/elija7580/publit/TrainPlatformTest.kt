// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.PlatformChange
import io.github.elija7580.publit.data.StopTime
import io.github.elija7580.publit.data.TransitLabels
import io.github.elija7580.publit.data.platformChange
import io.github.elija7580.publit.live.EFASource
import io.github.elija7580.publit.live.LiveFix
import io.github.elija7580.publit.live.LiveMatch
import io.github.elija7580.publit.live.LiveMerge
import io.github.elija7580.publit.live.LiveOverlay
import io.github.elija7580.publit.live.LiveRide
import io.github.elija7580.publit.live.LiveSource
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** Platforms and platform changes of trains in all of Germany (wish #436, iOS TrainPlatformTests). */
class TrainPlatformTest {
    private val t0 = Instant.parse("2027-01-02T12:00:00Z")

    private fun ride(stop: String, mode: String = "REGIONAL_RAIL", live: Boolean = false, track: String? = null) =
        LiveRide(LatLon(50.0, 9.0), stop, "", listOf("RE10"), null, t0.plusSeconds(600), mode, "Europe/Berlin", live,
            noTrack = LiveRide.needsTrack(mode, track))

    private fun place(track: String? = null, planned: String? = null) = Place(name = "A", lat = 50.0, lon = 9.0, track = track, scheduledTrack = planned)

    private class Fake(override val name: String, private val answer: LiveFix?, override val fillsTracks: Boolean = true) : LiveSource {
        override val horizon = 7200L
        override fun covers(ride: LiveRide) = true
        override suspend fun fix(ride: LiveRide, now: Instant) = answer
    }

    @Test fun trainsInAllGermanyHaveASource() {
        fun names(r: LiveRide) = LiveOverlay.sources.filter { it.asks(r, t0) }.map { it.name }
        assertEquals(listOf("VRR", "NVBW"), names(ride("de-DELFI_de:05315:11201", live = true)))
        assertEquals(listOf("Bahnland Bayern", "NVBW"), names(ride("de-DELFI_de:09162:100", live = true)))
        assertEquals(listOf("NVBW"), names(ride("de-DELFI_de:08111:6115", live = true)))
        assertEquals(listOf("VRR", "NVBW"), names(ride("de-DELFI_de:14612:28", live = true)))
        assertEquals("nothing to add", emptyList<String>(), names(ride("de-DELFI_de:14612:28", live = true, track = "3")))
    }

    @Test fun serversOutsideTheirAreaAreAskedForTrainsOnly() {
        for (mode in listOf("BUS", "TRAM", "SUBWAY", "FERRY")) for (source in listOf(EFASource.bayern, EFASource.vrrTrains, EFASource.bw))
            assertFalse("${source.name} $mode", source.covers(ride("de-DELFI_de:14612:28", mode)))
        assertTrue(EFASource.bw.covers(ride("de-DELFI_de:14612:28", "SUBURBAN")))
        assertFalse(EFASource.bw.covers(ride("at-Railway_at:42:3654")))
    }

    @Test fun eachSourceIsCreditedOnce() {
        assertEquals(LiveOverlay.sourceNames.size, LiveOverlay.sourceNames.toSet().size)
        assertTrue("NVBW" in LiveOverlay.sourceNames && "Bahnland Bayern" in LiveOverlay.sourceNames)
    }

    @Test fun sectionsAreNotAnotherPlatform() {
        assertTrue(TransitLabels.samePlatform("9", "9 D-G"))
        assertTrue(TransitLabels.samePlatform("9 D-G", "9 d-g"))
        assertFalse(TransitLabels.samePlatform("9 A-C", "9 D-G"))
        assertFalse(TransitLabels.samePlatform("9", "7 D-G"))
        assertFalse(TransitLabels.samePlatform("1", "1a"))
        assertFalse(TransitLabels.samePlatform("1", "1 Süd"))
    }

    @Test fun fillingAPlatformShowsOnlyRealChanges() {
        val filled = LiveMerge.withPlatform(place(planned = "9"), "9 D-G", "9 D-G", replacing = false)
        assertEquals("9 D-G", filled.track)
        assertNull(filled.platformChange)
        assertEquals(PlatformChange("9", "7"), LiveMerge.withPlatform(place(planned = "9"), "7", "9 D-G", replacing = false).platformChange)
        val same = LiveMerge.withPlatform(place("9", "9"), "9 D-G", null, replacing = true)
        assertEquals("9", same.track)
        assertNull(same.platformChange)
    }

    @Test fun movedPlatformCountsWithoutALiveTime() {
        assertTrue(LiveFix(track = "7", plannedTrack = "9", source = "x").trackMoved)
        assertFalse(LiveFix(track = "9", plannedTrack = "9 D-G", source = "x").trackMoved)
        assertFalse(LiveFix(track = "9", source = "x").trackMoved)
        val st = StopTime(place = place("9", "9"), mode = "REGIONAL_RAIL", tripId = "t")
        assertEquals("7", LiveMerge.merge(st, LiveFix(track = "7", plannedTrack = "9", source = "x")).place.track)
    }

    @Test fun platformComesFromALaterSource() = runBlocking {
        val time = LiveFix(departure = t0.plusSeconds(660), source = "first")
        val early = ArrayList<LiveFix>()
        val found = LiveOverlay.fix(ride("de:14612:28"), t0, listOf(Fake("first", time), Fake("none", null),
            Fake("unasked", LiveFix(track = "1", source = "unasked"), fillsTracks = false),
            Fake("second", LiveFix(departure = t0, track = "7", plannedTrack = "9", source = "second")))) { early += it }
        assertEquals("the first source's time stays", time.copy(track = "7", plannedTrack = "9"), found)
        assertEquals("the time does not wait for the platform", listOf(time), early)
    }

    @Test fun cancelledTrainAndKnownPlatformNeedNoSecondSource() = runBlocking {
        val second = Fake("second", LiveFix(track = "7", source = "second"))
        assertNull(LiveOverlay.fix(ride("de:14612:28"), t0, listOf(Fake("first", LiveFix(cancelled = true, source = "first")), second))?.track)
        assertNull(LiveOverlay.fix(ride("de:14612:28", track = "3"), t0, listOf(Fake("first", LiveFix(departure = t0, source = "first")), second))?.track)
    }

    @Test fun boardAsksAgainForAMissingPlatform() = runBlocking {
        val leaves = t0.plusSeconds(600)
        val row = StopTime(place = Place(name = "A", stopId = "de-DELFI_de:14612:28", lat = 51.04, lon = 13.73, tz = "Europe/Berlin",
            departure = leaves, scheduledDeparture = leaves), mode = "REGIONAL_RAIL", tripId = "t", routeShortName = "RE10")
        var calls = 0
        val shown = ArrayList<List<StopTime>>()
        LiveOverlay.applyStopTimesInStages(listOf(row), now = t0, lookup = { rides, _, _ ->
            calls++
            val fix = LiveFix(departure = leaves.plusSeconds(120), track = if (calls == 1) null else "7", source = "x")
            rides.associateWith { fix } to (calls > 1)
        }) { shown += it }
        assertEquals(2, calls)
        assertNull(shown.first().first().place.track)
        assertEquals("7", shown.last().first().place.track)
        assertTrue(shown.last().first().realTime)
    }

    @Test fun trainNumberFindsTheTrain() {
        assertEquals(listOf("RE", "38524"), LiveRide.lines(listOf("RE", null, ""), "RE 038524", "REGIONAL_RAIL"))
        assertEquals("could be a line", listOf("S1"), LiveRide.lines(listOf("S1"), "101", "SUBURBAN"))
        assertEquals(listOf("U1"), LiveRide.lines(listOf("U1"), "12345", "SUBWAY"))
        assertTrue(LiveMatch.sameLine(listOf("RE", "38524"), listOf("R-Bahn RE10", "RE10", "38524")))
        assertFalse(LiveMatch.sameLine(listOf("RE", "38524"), listOf("R-Bahn RE10", "RE10", "38526")))
    }
}

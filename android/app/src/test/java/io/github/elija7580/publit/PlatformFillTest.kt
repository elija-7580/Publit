// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.StopTime
import io.github.elija7580.publit.live.EFASource
import io.github.elija7580.publit.live.HafasSource
import io.github.elija7580.publit.live.LiveFix
import io.github.elija7580.publit.live.LiveMerge
import io.github.elija7580.publit.live.LiveRide
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** Köln Hbf 12.12.2026: 3 of 30 trains reached Transitous with a platform, VRR's monitor had all (iOS LiveSourcesTests). */
class PlatformFillTest {
    private val t0 = Instant.parse("2026-12-12T11:00:00Z")
    private fun ride(mode: String, live: Boolean, track: String?) = LiveRide(LatLon(50.94, 6.96), "de-DELFI_de:05315:11201", "Köln Hbf",
        listOf("RE7"), null, t0.plusSeconds(600), mode, "Europe/Berlin", live, noTrack = LiveRide.needsTrack(mode, track))

    @Test fun liveTrainWithoutPlatformAsksVrr() {
        assertTrue(EFASource.vrr.asks(ride("REGIONAL_RAIL", true, null), t0))
        assertFalse("nothing to add", EFASource.vrr.asks(ride("REGIONAL_RAIL", true, "9"), t0))
        assertFalse("bus stops have no posted platform", EFASource.vrr.asks(ride("BUS", true, null), t0))
        assertTrue("as before: no live time", EFASource.vrr.asks(ride("BUS", false, null), t0))
        assertFalse("sources that do not fill platforms are asked as before",
            HafasSource.vbb.asks(LiveRide(LatLon(52.5, 13.4), null, "", listOf("S1"), null, t0.plusSeconds(600), "SUBURBAN", live = true, noTrack = true), t0))
    }

    @Test fun timeAndPlatformChangeArriveTogether() {
        val a = Place(name = "A", lat = 50.94, lon = 6.96)
        val train = Leg(mode = "REGIONAL_RAIL", from = a, to = a.copy(name = "B"), duration = 600,
            startTime = t0, endTime = t0.plusSeconds(600), realTime = false)
        val stop = StopTime(place = a, mode = train.mode, tripId = "t")
        val fix = LiveFix(departure = t0.plusSeconds(60), track = "7", plannedTrack = "9", source = "VRR")
        val leg = LiveMerge.merge(train, fix)
        val row = LiveMerge.merge(stop, fix)
        assertEquals("7", leg.from.track)
        assertEquals("9", leg.from.scheduledTrack)
        assertEquals("7", row.place.track)
        assertEquals("9", row.place.scheduledTrack)
        assertEquals("3", LiveMerge.merge(stop.copy(place = a.copy(scheduledTrack = "3")), fix).place.scheduledTrack)
    }

    @Test fun platformFillsTheGapAndLeavesTheLiveTimeAlone() {
        val a = Place(name = "A", lat = 50.94, lon = 6.96)
        val leg = Leg(mode = "REGIONAL_RAIL", from = a, to = a.copy(name = "B"), duration = 600, startTime = t0.plusSeconds(720),
            endTime = t0.plusSeconds(1320), realTime = true)
        val filled = LiveMerge.merge(leg, LiveFix(departure = t0.plusSeconds(900), track = "9 D-G", source = "VRR"))
        assertEquals("9 D-G", filled.from.track)
        assertEquals(leg.startTime, filled.startTime)
        assertNull(filled.liveSource)
        val own = LiveMerge.merge(leg.copy(from = a.copy(track = "7")), LiveFix(track = "9", source = "VRR"))
        assertEquals("Transitous' own platform stays", "7", own.from.track)
        // VRR tells today's platform from the planned one: the change shows as one.
        val moved = LiveMerge.merge(leg, LiveFix(track = "7 D-G", source = "VRR", plannedTrack = "9 D-G"))
        assertEquals("7 D-G", moved.from.track)
        assertEquals("9 D-G", moved.from.scheduledTrack)
    }

    /** In German a train leaves from a "Gleis", a bus from a "Steig": only the rail word is swapped in. */
    @Test fun railWordForTrains() {
        val w = io.github.elija7580.publit.data.PlatformWord
        assertEquals("Gleis 5", w.swap("Steig 5", "Steig", "Gleis"))
        assertEquals("Gleiswechsel: RE7 fährt jetzt von Gleis 5.", w.swap("Steigwechsel: RE7 fährt jetzt von Steig 5.", "Steig", "Gleis"))
        assertEquals("Binario 5", w.swap("Binario 5", "Binario", "Binario"))
        assertTrue(w.isRail("SUBWAY") && w.isRail("REGIONAL_FAST_RAIL"))
        assertFalse(w.isRail("BUS") || w.isRail("TRAM") || w.isRail(null))
    }

    /** Tester feedback 12.12.2026: a section by car showed 1 min for a drive of 15 min. */
    @Test fun streetRouteFasterThanAnyCarIsNotShown() {
        val client = io.github.elija7580.publit.data.TransitousClient()
        val from = LatLon(51.9607, 7.6261); val to = LatLon(51.906, 7.659)
        assertFalse(client.plausibleStreetRoute(60, from, to, "CAR"))
        assertTrue(client.plausibleStreetRoute(683, from, to, "CAR"))
        assertFalse(client.plausibleStreetRoute(300, from, to, "BIKE"))
        assertTrue("a short hop may take half a minute", client.plausibleStreetRoute(30, from, LatLon(51.9612, 7.63), "CAR"))
    }

    /** Tester feedback 12.12.2026: dark blues, reds and greens were nearly gone on a dark map or card. */
    @Test fun darkLineColoursStandOutInDarkMode() {
        val c = io.github.elija7580.publit.data.LineColors
        for (hex in listOf("00458A", "004B9B", "A9001E", "006400", "003399")) {
            val drawn = io.github.elija7580.publit.data.LineColors.RGB.parse(c.strokeHex(hex, true))!!
            assertTrue(hex, c.contrast(drawn, c.darkSurface) >= c.MINIMUM_DARK_STROKE_CONTRAST)
            assertEquals(hex, c.strokeHex(hex, false))
        }
        assertEquals("0065AE", c.strokeHex("0065AE", true))
    }
}

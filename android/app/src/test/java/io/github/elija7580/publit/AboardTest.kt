// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.core.Polyline
import io.github.elija7580.publit.data.Aboard
import io.github.elija7580.publit.data.LiveMap
import io.github.elija7580.publit.data.ModeFilter
import io.github.elija7580.publit.data.SegmentStop
import io.github.elija7580.publit.data.TripSegment
import io.github.elija7580.publit.live.LiveFix
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import io.github.elija7580.publit.data.PolylineRuler
import io.github.elija7580.publit.data.VehicleTrack
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** "I'm already on board": the vehicles around you, nearest first (AboardTests.swift on iOS). */
class AboardTest {
    private val t0 = Instant.ofEpochSecond(1_800_000_000)
    private val here = LatLon(48.1500, 11.5800)

    /** A vehicle driving north through [lon], passing here's latitude halfway at t0. */
    private fun track(id: String, lon: Double) = VehicleTrack(id, id, "TRAM", "000000", true, listOf(
        VehicleTrack.Piece(t0.minusSeconds(60), t0.plusSeconds(60), PolylineRuler(listOf(LatLon(48.1450, lon), LatLon(48.1550, lon))), "Stop $id", 0)))

    @Test fun nearestFirstAndFarOnesLeftOut() {
        val list = Aboard.candidates(listOf(track("far", 11.6000), track("near", 11.5820), track("mine", 11.5800)), here, t0)
        assertEquals(listOf("mine", "near"), list.map { it.id })
        assertTrue(list[0].meters < 20)
        assertEquals(150.0, list[1].meters, 20.0)
        assertEquals("Stop mine", list[0].vehicle.nextStop)
    }

    @Test fun goneVehiclesAreNotOffered() {
        assertTrue(Aboard.candidates(listOf(track("mine", 11.5800)), here, t0.plusSeconds(600)).isEmpty())
    }

    @Test fun atMostEight() {
        val tracks = (0 until 12).map { track("v$it", 11.5800 + it * 0.0001) }
        assertEquals(Aboard.MAX_SHOWN, Aboard.candidates(tracks, here, t0).size)
    }

    @Test fun boxIsWiderInLongitude() {
        val (_, hi) = Aboard.box(here, 600.0)
        assertEquals(600 / 111_000.0, hi.lat - here.lat, 1e-9)
        assertTrue(hi.lon - here.lon > hi.lat - here.lat)
    }

    // Late vehicles without live times (feedback 09.12.2026: a late train near Vienna was not offered).

    /** A segment going north through [lon] from 48.14 to 48.16, by the timetable [dep] to [arr] minutes after t0. */
    private fun segment(trip: String, dep: Long, arr: Long, lon: Double = 11.5800, realTime: Boolean = false) = TripSegment(
        trips = listOf(TripSegment.TripInfo(trip, displayName = "S 50", routeShortName = "S50")), mode = "SUBURBAN",
        from = SegmentStop("Before", "at:before", 48.14, lon), to = SegmentStop("After", lat = 48.16, lon = lon),
        departure = t0.plusSeconds(dep * 60), arrival = t0.plusSeconds(arr * 60), scheduledDeparture = t0.plusSeconds(dep * 60),
        scheduledArrival = t0.plusSeconds(arr * 60), realTime = realTime,
        polyline = Polyline.encode(listOf(LatLon(48.1400, lon), LatLon(48.1600, lon)), 5))

    @Test fun lateVehicleWithoutLiveTimesIsLookedUp() {
        val list = Aboard.lateSuspects(listOf(segment("late", -10, -8)), here, t0)
        assertEquals(listOf("late"), list.map { it.tripId })
        assertEquals("Before", list[0].ride.stopName)
        assertEquals("at:before", list[0].ride.stopId)
        assertEquals(t0.minusSeconds(600), list[0].ride.scheduled)
        assertEquals(listOf("S50", "S 50"), list[0].ride.lines)
        assertEquals(-540.0, (list[0].due.epochSecond - t0.epochSecond).toDouble(), 15.0)
    }

    @Test fun onlyRecentVehiclesWithoutLiveTimesNearbyAreLookedUp() {
        val segments = listOf(segment("due-now", -1, 1), segment("long-gone", -50, -48), segment("live", -10, -8, realTime = true),
            segment("elsewhere", -10, -8, lon = 11.6100), segment("found", -10, -8), segment("excluded", -10, -8))
        assertEquals(listOf("found"), Aboard.lateSuspects(segments, here, t0, excluding = setOf("excluded")).map { it.tripId })
    }

    @Test fun leastLateFirstAndCapped() {
        val list = Aboard.lateSuspects((0 until 12).map { segment("v$it", -it - 4L, -it - 2L) }, here, t0)
        assertEquals(Aboard.MAX_LOOKUPS, list.size)
        assertEquals("v0", list.first().tripId)
    }

    @Test fun foundDelayPutsTheVehicleWhereYouAre() {
        val seg = segment("late", -10, -8)
        assertTrue(Aboard.candidates(LiveMap.build(listOf(seg), ModeFilter(), precision = 5, tolerance = 2.0).tracks, here, t0).isEmpty())
        val suspect = Aboard.lateSuspects(listOf(seg), here, t0).first()
        val known = Aboard.known(suspect, LiveFix(departure = t0.minusSeconds(60), source = "ÖBB"))
        assertNotNull(known)
        assertEquals("ÖBB", known!!.source)
        val list = Aboard.candidates(LiveMap.build(listOf(seg), ModeFilter(), precision = 5, tolerance = 2.0, known = mapOf("late" to known)).tracks, here, t0)
        assertEquals(listOf("late"), list.map { it.id })
        assertTrue(list[0].meters < 50)
        assertEquals(9, list[0].vehicle.delayMinutes)
        assertNull(Aboard.known(suspect, LiveFix(cancelled = true, source = "ÖBB")))
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.core.Polyline
import io.github.elija7580.publit.data.Aboard
import io.github.elija7580.publit.data.SegmentStop
import io.github.elija7580.publit.data.TripSegment
import io.github.elija7580.publit.live.LiveFix
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/**
 * "I'm already on board": the runs passing where you are, likeliest first (AboardTests.swift on iOS). Before 15.12.2026
 * only vehicles whose timetable spot was within 400 m counted, so a train a minute late (no live times) was never offered.
 */
class AboardTest {
    private val t0 = Instant.ofEpochSecond(1_800_000_000)
    private val here = LatLon(48.1500, 11.5800)

    /** A segment going north through [lon] from [from] to [until] (here halfway), by the timetable [dep] to [arr] minutes after t0. */
    private fun segment(trip: String, dep: Double, arr: Double, lon: Double = 11.5800, realTime: Boolean = false,
                        line: String = "S50", to: String = "After", mode: String = "SUBURBAN",
                        from: Double = 48.14, until: Double = 48.16, shape: Boolean = true) = TripSegment(
        trips = listOf(TripSegment.TripInfo(trip, displayName = line, routeShortName = line)), mode = mode,
        from = SegmentStop("Before", "at:before", from, lon), to = SegmentStop(to, lat = until, lon = lon),
        departure = t0.plusMillis((dep * 60_000).toLong()), arrival = t0.plusMillis((arr * 60_000).toLong()),
        scheduledDeparture = t0.plusMillis((dep * 60_000).toLong()), scheduledArrival = t0.plusMillis((arr * 60_000).toLong()),
        realTime = realTime, polyline = if (shape) Polyline.encode(listOf(LatLon(from, lon), LatLon(until, lon)), 5) else "")

    @Test fun lateTrainIsStillOffered() {
        val list = Aboard.candidates(listOf(segment("late", -3.0, -1.0)), here, t0)
        assertEquals(listOf("late"), list.map { it.id })
        assertEquals(120.0, list[0].lateSeconds.toDouble(), 5.0)
        assertEquals(-120.0, (list[0].scheduledHere.epochSecond - t0.epochSecond).toDouble(), 5.0)
        assertEquals("After", list[0].vehicle.nextStop)
        assertEquals("S50", list[0].vehicle.name)
        assertEquals("Before", list[0].ride.stopName)
        assertEquals("at:before", list[0].ride.stopId)
        assertEquals(t0.minusSeconds(180), list[0].ride.scheduled)
    }

    @Test fun dueNowFirstThenSlightlyEarlyThenLate() {
        val segments = listOf(segment("late", -10.0, -8.0), segment("due-now", -1.0, 1.0), segment("not-yet", 2.5, 4.5))
        assertEquals(listOf("due-now", "not-yet", "late"), Aboard.candidates(segments, here, t0).map { it.id })
    }

    @Test fun runsThatCannotBeYoursAreLeftOut() {
        val segments = listOf(
            segment("long-gone", -50.0, -48.0), segment("far-off", 8.0, 10.0), segment("elsewhere", -1.0, 1.0, lon = 11.6100),
            segment("plane", -1.0, 1.0, mode = "AIRPLANE"), segment("live-gone", -20.0, -18.0, realTime = true),
            segment("straight", -1.0, 1.0, from = 48.10, until = 48.20, shape = false), segment("mine", -1.0, 1.0))
        assertEquals(listOf("mine"), Aboard.candidates(segments, here, t0).map { it.id })
    }

    @Test fun courseLeavesOutTheOtherDirection() {
        val north = listOf(segment("north", -1.0, 1.0))
        assertEquals(listOf("north"), Aboard.candidates(north, here, t0, course = 10.0).map { it.id })
        assertTrue(Aboard.candidates(north, here, t0, course = 185.0).isEmpty())
        assertEquals(20.0, Aboard.angle(350.0, 10.0), 1e-9)
    }

    @Test fun reachGrowsWithPoorGps() {
        assertEquals(150.0, Aboard.reach(10.0), 1e-9)
        assertEquals(300.0, Aboard.reach(200.0), 1e-9)
        assertEquals(400.0, Aboard.reach(2000.0), 1e-9)
        val off = listOf(segment("mine", -1.0, 1.0, lon = 11.5834))
        assertTrue(Aboard.candidates(off, here, t0, reach = Aboard.reach(10.0)).isEmpty())
        assertEquals(1, Aboard.candidates(off, here, t0, reach = Aboard.reach(200.0)).size)
    }

    @Test fun atMostTwoRunsOfALineAndTenRows() {
        val same = (0 until 4).map { segment("s$it", -it - 1.0, -it + 1.0) }
        assertEquals(listOf("s0", "s1"), Aboard.shown(Aboard.candidates(same, here, t0)).map { it.id })
        val lines = (0 until 14).map { segment("l$it", -1.0, 1.0, line = "L$it") }
        assertEquals(Aboard.MAX_SHOWN, Aboard.shown(Aboard.candidates(lines, here, t0)).size)
    }

    @Test fun foundDelayMakesTheLateRunTheLikeliest() {
        val segments = listOf(segment("late", -10.0, -8.0), segment("other", -1.5, 0.5, line = "S60"))
        val late = Aboard.candidates(segments, here, t0).first { it.id == "late" }
        val known = Aboard.known(late, LiveFix(departure = t0.minusSeconds(60), source = "ÖBB"))
        assertNotNull(known)
        assertEquals("ÖBB", known!!.source)
        val list = Aboard.candidates(segments, here, t0, known = mapOf("late" to known))
        assertEquals(listOf("late", "other"), list.map { it.id })
        assertEquals(9, list[0].vehicle.delayMinutes)
        assertTrue(list[0].vehicle.realTime)
        assertNull(Aboard.estimated(list[0]))
        assertNull(Aboard.known(late, LiveFix(cancelled = true, source = "ÖBB")))
    }

    @Test fun boardingLookupKeepsPlatformChangeAndCancellation() {
        val runs = Aboard.candidates(listOf(segment("late", -3.0, -1.0)), here, t0)
        val fix = LiveFix(departure = t0, cancelled = true, track = "4", plannedTrack = "11", source = "ÖBB")
        val known = requireNotNull(Aboard.known(runs.first(), fix))
        assertEquals("4", known.track)
        assertEquals("11", known.scheduledTrack)
        assertTrue(known.cancelled)
    }

    @Test fun pickingALateRunEstimatesItsDelay() {
        val list = Aboard.candidates(listOf(segment("late", -10.0, -8.0), segment("now", -1.0, 1.0, line = "S60")), here, t0)
        val k = Aboard.estimated(list.first { it.id == "late" })
        assertNotNull(k)
        assertEquals("Before", k!!.stopName)
        assertEquals(t0.minusSeconds(600), k.scheduled)
        assertEquals(t0.minusSeconds(60), k.expected)
        assertNull(Aboard.estimated(list.first { it.id == "now" }))
    }

    @Test fun boxIsWiderInLongitude() {
        val (_, hi) = Aboard.box(here, 600.0)
        assertEquals(600 / 111_000.0, hi.lat - here.lat, 1e-9)
        assertTrue(hi.lon - here.lon > hi.lat - here.lat)
    }
}

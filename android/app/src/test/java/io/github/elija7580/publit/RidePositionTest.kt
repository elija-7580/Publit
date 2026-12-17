package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.TripGuide
import io.github.elija7580.publit.data.TripProgress
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** Your place on a ride from your own fix (iOS TripProgress.located / TripGuide.ridePosition, 7104c05). */
class RidePositionTest {
    private val t0 = Instant.parse("2026-11-16T08:00:00Z")
    // Four stops due east, about 1.1 km apart, two minutes each.
    private val stops = (0..3).map { i ->
        Place(name = "S$i", lat = 48.0, lon = 16.0 + i * 0.015, arrival = t0.plusSeconds(120L * i), departure = t0.plusSeconds(120L * i + 20))
    }
    private val leg = Leg(mode = "BUS", from = stops.first(), to = stops.last(), duration = 360, startTime = t0.plusSeconds(20),
        endTime = t0.plusSeconds(360), intermediateStops = stops.subList(1, 3))

    @Test fun fixOnTheLineBetweenStops() {
        val p = TripProgress.located(LatLon(48.0, 16.0225), stops, emptyList())
        assertTrue(p is TripProgress.Between && p.index == 1 && p.fraction in 0.4..0.6)
    }

    @Test fun fixNearAStopIsAtThatStop() = assertEquals(TripProgress.AtStop(2), TripProgress.located(LatLon(48.0, 16.0302), stops, emptyList()))

    @Test fun fixFarFromTheLineIsNotOnBoard() = assertNull(TripProgress.located(LatLon(48.01, 16.02), stops, emptyList()))

    @Test fun onBoardUsesTheFix() {
        val r = TripGuide.ridePosition(leg, t0.plusSeconds(150), LatLon(48.0, 16.0225))
        assertTrue(r.fromGps)
        assertTrue(r.progress is TripProgress.Between)
    }

    @Test fun withoutFixOrOutsideTheRideByTheClock() {
        assertFalse(TripGuide.ridePosition(leg, t0.plusSeconds(150), null).fromGps)
        assertFalse(TripGuide.ridePosition(leg, t0.plusSeconds(3600), LatLon(48.0, 16.0225)).fromGps)
    }

    /** A train held outside the station without live times: the clock is past the arrival, the fix is not (12.12.2026). */
    @Test fun stillOnBoardAfterTheArrivalTime() {
        val late = t0.plusSeconds(420)
        assertTrue(TripGuide.stillAboard(leg, late, LatLon(48.0, 16.0225)))
        assertTrue(TripGuide.ridePosition(leg, late, LatLon(48.0, 16.0225)).fromGps)
        assertFalse("at the stop to get off at", TripGuide.stillAboard(leg, late, LatLon(48.0, 16.045)))
        assertFalse("away from the line", TripGuide.stillAboard(leg, late, LatLon(48.01, 16.0225)))
        assertFalse("during the ride the clock is right", TripGuide.stillAboard(leg, t0.plusSeconds(150), LatLon(48.0, 16.0225)))
        assertFalse("half an hour later", TripGuide.stillAboard(leg, t0.plusSeconds(360 + 1900), LatLon(48.0, 16.0225)))
    }

    /** 16.12.2026: a trip started an hour and a half before its first bus said "You seem to be off the route". */
    @Test fun notOffTheRouteBeforeTheWalkIsDue() {
        val home = Place(name = "Home", lat = 48.0, lon = 15.996, departure = t0.minusSeconds(300))
        val walk = Leg(mode = "WALK", from = home, to = stops.first(), duration = 300, startTime = t0.minusSeconds(300), endTime = t0)
        val trip = io.github.elija7580.publit.data.Itinerary(duration = 660, startTime = walk.startTime, endTime = leg.endTime, legs = listOf(walk, leg))
        val step = TripGuide.steps(trip).first()
        assertEquals(io.github.elija7580.publit.data.GuideStep.Kind.WALK, step.kind)
        val elsewhere = LatLon(48.01, 15.998)
        assertEquals(TripGuide.Check.FINE, TripGuide.check(step, trip, walk.startTime.minusSeconds(5400), elsewhere, 10.0))
        assertEquals(TripGuide.Check.OFF_ROUTE, TripGuide.check(step, trip, walk.startTime.plusSeconds(60), elsewhere, 10.0))
        assertEquals(TripGuide.Check.FINE, TripGuide.check(step, trip, walk.startTime.plusSeconds(60), LatLon(48.0, 15.998), 10.0))
    }

    /** #431: no fix (tunnel, location off) and the clock has moved on: "Still on board" keeps the ride by hand. */
    @Test fun stillOnBoardByHandKeepsTheRideUntilYouGetOffOrItRunsOut() {
        val dest = Place(name = "Office", lat = 48.0, lon = 16.05, arrival = leg.endTime.plusSeconds(300))
        val walk = Leg(mode = "WALK", from = stops.last(), to = dest, duration = 300, startTime = leg.endTime, endTime = leg.endTime.plusSeconds(300))
        val trip = io.github.elija7580.publit.data.Itinerary(duration = 660, startTime = leg.startTime, endTime = walk.endTime, legs = listOf(leg, walk))
        val steps = TripGuide.steps(trip)
        val ride = steps.indexOfFirst { it.kind == io.github.elija7580.publit.data.GuideStep.Kind.RIDE }
        assertNull("during the ride", TripGuide.holdable(steps, trip, ride, t0.plusSeconds(150)))
        val late = t0.plusSeconds(420)
        val after = TripGuide.current(steps, trip, late, null)
        assertEquals(ride + 1, after)
        assertEquals(ride, TripGuide.holdable(steps, trip, after, late))
        assertEquals(ride, TripGuide.current(steps, trip, late, null, 0))
        assertEquals("at the stop to get off at", after, TripGuide.current(steps, trip, late, LatLon(48.0, 16.045), 0))
        assertTrue("past the held ride: the screen drops the hold", TripGuide.holdOver(steps, after, 0))
        assertFalse("still on the held ride", TripGuide.holdOver(steps, ride, 0))
        assertFalse(TripGuide.holdOver(steps, after, null))
        val muchLater = t0.plusSeconds(360 + 1900)
        assertEquals("runs out", TripGuide.current(steps, trip, muchLater, null), TripGuide.current(steps, trip, muchLater, null, 0))
        assertEquals("never jumps ahead", TripGuide.current(steps, trip, t0, null), TripGuide.current(steps, trip, t0, null, 0))
    }
}

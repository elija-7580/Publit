// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.GetOffWatch
import io.github.elija7580.publit.data.GuideCue
import io.github.elija7580.publit.data.GuideStep
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.PathGeometry
import io.github.elija7580.publit.data.PlanResponse
import io.github.elija7580.publit.data.TransitousClient
import io.github.elija7580.publit.data.WalkManeuver
import io.github.elija7580.publit.data.WalkRoute
import io.github.elija7580.publit.data.TripGuide
import io.github.elija7580.publit.data.TripProgress
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** Publit#300 (iOS `testDelayAndGetOffNowAreSaid`, `testAlertTitleStartsWithWhatToDoAndTheStop`). */
class GuideCueDelayTest {
    private val t0 = Instant.ofEpochSecond(1_791_360_000)
    private fun time(m: Int) = t0.plusSeconds(m * 60L)
    private fun place(n: Int) = Place(name = "S$n", stopId = "s$n", lat = 48 + n * 0.01, lon = 16.0)
    private fun trip(late: Int): Itinerary {
        val ride = Leg(mode = "SUBWAY", from = place(1), to = place(2), duration = 600, startTime = time(10 + late), endTime = time(20 + late),
            scheduledStartTime = time(10), tripId = "U6-1", routeShortName = "U6")
        return Itinerary(id = "A", duration = 1200, startTime = ride.startTime, endTime = ride.endTime, legs = listOf(ride))
    }

    @Test fun aLateRideIsSaidAgainForEachNewDelay() {
        val wait = GuideStep(GuideStep.Kind.WAIT, 0)
        val five = TripGuide.cue(wait, trip(5), time(8), null)!!
        assertEquals(GuideCue.Kind.DELAY, five.kind)
        assertTrue(five.text, five.text.startsWith("U6 is 5 min late."))
        val seven = TripGuide.cue(wait, trip(7), time(8), null)!!
        assertNotEquals(five.key, seven.key)
        assertEquals(GuideCue.Kind.STAGE, TripGuide.cue(wait, trip(1), time(8), null)!!.kind)
    }

    @Test fun getOffNowAtTheStop() {
        val ride = GuideStep(GuideStep.Kind.RIDE, 0)
        val cue = TripGuide.cue(ride, trip(0), time(20), TripProgress.AtStop(1))!!
        assertEquals(GuideCue.Kind.GET_OFF, cue.kind)
        assertEquals("Get off here: S2", cue.text)
        assertEquals("Get off at S2", GetOffWatch.title("S2"))
    }

    /** CityGuideTests.testCuesComeInOrderOfImportance, including the U4 to U6 platform change. */
    @Test fun platformFirstThenTheTurnWithinThirtyMetres() {
        val trip = TransitousClient().json.decodeFromString(PlanResponse.serializer(),
            java.io.File("../../Tests/Fixtures/plan_walk_steps.json").readText()).itineraries.first()
        val steps = TripGuide.steps(trip)
        val wait = steps.first { it.kind == GuideStep.Kind.WAIT && it.legIndex == 3 }
        val at = trip.legs[3].startTime.minusSeconds(90)
        val plain = TripGuide.cue(wait, trip, at, null)!!
        assertEquals(GuideCue.Kind.STAGE, plain.kind)
        assertTrue(plain.text.contains("U6"))
        val moved = trip.copy(legs = trip.legs.mapIndexed { i, leg ->
            if (i == 3) leg.copy(from = leg.from.copy(track = "52")) else leg
        })
        val platform = TripGuide.cue(wait, moved, at, null)!!
        assertEquals(GuideCue.Kind.PLATFORM, platform.kind)
        assertEquals("Platform change: U6 now leaves from platform 52.", platform.text)
        val ride = steps.first { it.kind == GuideStep.Kind.RIDE && it.legIndex == 1 }
        assertEquals(GuideCue.Kind.PLATFORM, TripGuide.cue(ride, moved, trip.legs[1].startTime, TripProgress.NotStarted)?.kind)

        val walk = steps.first { it.kind == GuideStep.Kind.WALK && it.legIndex == 4 }
        val leg = trip.legs[4]
        val route = WalkRoute(leg)
        val turn = route.maneuvers.drop(1).first { it.kind != WalkManeuver.Kind.ARRIVE }
        val p = PathGeometry.point(maxOf(0.0, turn.along - 15), route.path)!!
        val pos = route.position(p)!!
        fun cue(here: WalkRoute.Position) = TripGuide.cue(walk, trip, leg.startTime, null, route, here)!!
        assertEquals(GuideCue.Kind.TURN, cue(pos).kind)
        assertEquals("turn|4|1", cue(pos).key)
        assertEquals(cue(pos).key, cue(pos.copy(toNext = 30.0)).key)
        assertEquals(GuideCue.Kind.STAGE, cue(pos.copy(toNext = 30.1)).kind)
        assertEquals(GuideCue.Kind.STAGE, cue(pos.copy(index = route.maneuvers.lastIndex - 1, toNext = 10.0)).kind)
    }
}

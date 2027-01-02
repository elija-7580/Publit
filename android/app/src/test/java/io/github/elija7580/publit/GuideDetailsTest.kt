// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.GuideDetails
import io.github.elija7580.publit.data.PlanResponse
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class GuideDetailsTest {
    private val trip by lazy {
        val json = Json { ignoreUnknownKeys = true; explicitNulls = false; coerceInputValues = true }
        json.decodeFromString(PlanResponse.serializer(),
            java.io.File("../../Tests/Fixtures/plan_walk_steps.json").readText()).itineraries.first()
    }

    /** AtStopTests.testRadius and the live guide guards. */
    @Test fun boardHereRequiresARideAndAPosition() {
        assertTrue(GuideDetails.atStop(true, true, 0.0))
        assertTrue(GuideDetails.atStop(true, true, 50.0))
        assertFalse(GuideDetails.atStop(true, true, 51.0))
        assertFalse(GuideDetails.atStop(true, true, Double.NaN))
        assertFalse(GuideDetails.atStop(true, false, 40.0))
        assertFalse(GuideDetails.atStop(false, true, 40.0))
    }

    /** StationExitsTests.testOnlyWalksOutOfAnUndergroundStation. */
    @Test fun waitCardOffersStationExitOnlyForTheWayOut() {
        val legs = trip.legs
        assertNull(GuideDetails.exitWalk(legs, -1))
        assertNull(GuideDetails.exitWalk(legs, 1))
        assertEquals(legs[4], GuideDetails.exitWalk(legs, 3))
    }

    @Test fun getOffReminderRespectsBoardingDeliveryAndTheFiveSecondLimit() {
        val short = trip.legs[1]
        val ride = trip.legs[3]
        val fire = ride.endTime.minusSeconds(120)
        assertEquals(short.startTime, GuideDetails.reminderTime(short, trip.startTime, false))
        assertEquals(fire, GuideDetails.reminderTime(ride, fire.minusSeconds(6), false))
        assertNull(GuideDetails.reminderTime(ride, fire.minusSeconds(5), false))
        assertNull(GuideDetails.reminderTime(ride, trip.startTime, true))
        assertTrue(GuideDetails.summary(ride, null).endsWith("Get off at Nordfriedhof"))
    }

    @Test fun wholeTripOpensWithTheSameLiveCorrectionAndMarksTheExitAfterBoarding() {
        val leg = trip.legs[3].copy(liveSource = "VRR")
        val row = GuideDetails.departure(leg)!!
        assertEquals("U6", row.lineName)
        assertEquals("VRR", row.liveSource)
        assertEquals(leg.tripId, row.tripId)
        assertEquals(leg.from, row.place)
        assertNull(GuideDetails.departure(leg.copy(tripId = null)))
        assertNull(GuideDetails.departure(trip.legs[0]))
        val previous = leg.to.copy(scheduledArrival = leg.endTime.minusSeconds(300))
        assertEquals(3, GuideDetails.exitIndex(listOf(previous, leg.from, previous, leg.to), 1, leg.to))
        assertNull(GuideDetails.exitIndex(listOf(previous, leg.from), 1, leg.to))
    }
}

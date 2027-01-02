// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.PlanResponse
import io.github.elija7580.publit.data.PlatformChange
import io.github.elija7580.publit.data.TripChanges
import io.github.elija7580.publit.data.TripStatus
import io.github.elija7580.publit.data.platformChange
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** CityGuideTests: the U6 leaving Odeonsplatz from a new platform, or cancelled. */
class TripChangesTest {
    private val json = Json { ignoreUnknownKeys = true; explicitNulls = false; coerceInputValues = true }
    private val trip = json.decodeFromString(PlanResponse.serializer(),
        java.io.File("../../Tests/Fixtures/plan_walk_steps.json").readText()).itineraries.first()

    private fun changed(track: String, cancelled: Boolean = false): Itinerary =
        trip.copy(legs = trip.legs.mapIndexed { i, leg ->
            if (i != 3) leg else leg.copy(from = leg.from.copy(track = track), cancelled = cancelled)
        })

    @Test fun platformChange() {
        val moved = changed("52")
        assertNull(trip.legs[3].from.platformChange)
        assertEquals(PlatformChange("51", "52"), moved.legs[3].from.platformChange)
        assertNull(changed(" 51 ").legs[3].from.platformChange)
        assertTrue(TripStatus.at(moved.legs[2].startTime, moved).detail.contains("52 (changed)"))
    }

    @Test fun changesWorthANotification() {
        val before = trip.startTime.minusSeconds(60)
        val moved = changed("52")
        assertEquals(listOf(TripChanges.Change.Platform(3, "U6", PlatformChange("51", "52"))),
            TripChanges.between(trip, moved, before))
        assertTrue(TripChanges.between(moved, moved, before).isEmpty())
        assertTrue(TripChanges.between(trip, moved, trip.legs[3].startTime.plusSeconds(10)).isEmpty())
        val gone = changed("51", cancelled = true)
        val cancellation = listOf(TripChanges.Change.Cancelled(3, "U6", "Odeonsplatz"))
        assertEquals(cancellation, TripChanges.between(trip, gone, before))
        assertEquals(cancellation, TripChanges.between(trip, changed("52", cancelled = true), before))
        assertTrue(TripChanges.between(gone, gone, before).isEmpty())
        assertTrue(TripChanges.between(trip.copy(legs = trip.legs.drop(1)), moved, before).isEmpty())
    }
}

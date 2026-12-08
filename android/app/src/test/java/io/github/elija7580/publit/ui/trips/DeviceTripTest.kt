// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.trips

import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.SavedTrip
import io.github.elija7580.publit.sherlane.JourneyDto
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DeviceTripTest {
    private fun trip(id: String) = SavedTrip(
        id = id,
        itinerary = Itinerary(duration = 0, startTime = Instant.EPOCH, endTime = Instant.EPOCH, legs = emptyList()),
        fromName = "A",
        toName = "B",
        savedAt = Instant.EPOCH,
    )

    @Test
    fun aJourneyOpensTheTripItWasMadeFromWhenItIsSavedHere() {
        val id = "3f2504e0-4f89-41d3-9a0c-0305e82c3301"
        val journey = JourneyDto(id = 1, clientId = id.uppercase())
        assertEquals(id, TripsRules.deviceTripFor(journey, listOf(trip("other"), trip(id)))?.id)
    }

    @Test
    fun aJourneyWithNoTripSavedHereHasNoDeviceTrip() {
        assertNull(TripsRules.deviceTripFor(JourneyDto(id = 2, clientId = "abc"), listOf(trip("other"))))
        assertNull(TripsRules.deviceTripFor(JourneyDto(id = 3, clientId = null), listOf(trip("abc"))))
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.SavedTrip
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class JourneySyncRulesTest {
    private val first = "3f2504e0-4f89-41d3-9a0c-0305e82c3301"
    private val second = "9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d"

    private fun trip(id: String) = SavedTrip(
        id = id,
        itinerary = Itinerary(duration = 0, startTime = Instant.EPOCH, endTime = Instant.EPOCH, legs = emptyList()),
        fromName = "A",
        toName = "B",
        savedAt = Instant.EPOCH,
    )

    @Test
    fun onlyTripsTheServerDoesNotHoldArePushed() {
        val trips = listOf(trip(first), trip(second))
        val pushed = JourneySyncRules.toPush(trips, serverClientIds = setOf(first.uppercase()))
        assertEquals(listOf(second), pushed.map { it.id })
    }

    @Test
    fun aTripWithoutAUuidIsNeverPushed() {
        assertFalse(JourneySyncRules.toPush(listOf(trip("local-1")), emptySet()).isNotEmpty())
        assertTrue(JourneySyncRules.clientIdOf(trip("local-1")) == null)
    }
}

class TransitousMigrationRulesTest {
    @Test
    fun digitsGlobalIdsAndVehicleIdsAreKept() {
        assertFalse(TransitousIds.isDropped("123"))
        assertFalse(TransitousIds.isDropped("gt-st-9f2"))
        assertFalse(TransitousIds.isDropped("sl-st-1"))
        assertFalse(TransitousIds.isDropped("veh:12:345"))
    }

    @Test
    fun anyOtherIdIsDroppedAndNullIsNot() {
        assertTrue(TransitousIds.isDropped("de-DELFI_de:09162:6"))
        assertTrue(TransitousIds.isDropped("s-u33d-zagreb-glavni"))
        assertFalse(TransitousIds.isDropped(null))
        assertFalse(TransitousIds.isDropped(""))
    }

    @Test
    fun aTripIsDroppedWhenAnyOfItsIdsIsDropped() {
        assertTrue(TransitousIds.anyDropped(listOf("123", "hr-ZET:1234")))
        assertFalse(TransitousIds.anyDropped(listOf("123", null)))
    }
}

class AppUpdateRulesTest {
    @Test
    fun requiredBelowMinimumAvailableBelowLatest() {
        val info = AppVersionInfo(platform = "android", latestBuild = 50, minimumBuild = 40)
        assertEquals(UpdateDecision.REQUIRED, AppUpdateRules.decide(39, info))
        assertEquals(UpdateDecision.AVAILABLE, AppUpdateRules.decide(45, info))
        assertEquals(UpdateDecision.NONE, AppUpdateRules.decide(50, info))
    }

    @Test
    fun noAnswerOrNoBuildGivesNoDecision() {
        assertEquals(UpdateDecision.NONE, AppUpdateRules.decide(10, null))
        assertEquals(UpdateDecision.NONE, AppUpdateRules.decide(0, AppVersionInfo(latestBuild = 50)))
    }

    @Test
    fun messageFallsBackToEnglish() {
        val info = AppVersionInfo(messages = mapOf("en" to "Update now"))
        assertEquals("Update now", AppUpdateRules.messageFor(info, "de"))
    }
}

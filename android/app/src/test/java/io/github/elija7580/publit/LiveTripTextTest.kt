// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.LiveTripText
import io.github.elija7580.publit.data.PlanResponse
import io.github.elija7580.publit.data.TripStatus
import io.github.elija7580.publit.ui.OpenTripRefresh
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import java.util.Locale

/** Texts and card sizes of the live trip (Publit#245: cut and run-together text). */
class LiveTripTextTest {
    private val now: Instant = Instant.parse("2026-11-29T09:41:00Z")

    /** ResourceUseTests.testConstrainedEnergyDoublesScreenRefreshes */
    @Test fun constrainedEnergyDoublesScreenRefreshes() {
        assertEquals(30L, OpenTripRefresh.intervalSeconds(guide = true, constrained = false))
        assertEquals(60L, OpenTripRefresh.intervalSeconds(guide = true, constrained = true))
        assertEquals(60L, OpenTripRefresh.intervalSeconds(guide = false, constrained = false))
        assertEquals(120L, OpenTripRefresh.intervalSeconds(guide = false, constrained = true))
    }

    @Test fun guideSkipsARefreshLessThan25SecondsOld() {
        assertTrue(OpenTripRefresh.due(true, null, now))
        assertTrue(OpenTripRefresh.due(true, now.minusSeconds(25), now))
        assertFalse(OpenTripRefresh.due(true, now.minusSeconds(25).plusMillis(1), now))
        assertTrue(OpenTripRefresh.due(false, now, now))
    }

    /** TripStatusTests.testPhasesAlongTheTrip plus the walk after the last ride. */
    @Test fun lastWalkHasNoMoreLineOrRideData() {
        val json = Json { ignoreUnknownKeys = true; explicitNulls = false; coerceInputValues = true }
        val trip = json.decodeFromString(PlanResponse.serializer(),
            java.io.File("../../Tests/Fixtures/plan_roma.json").readText()).itineraries.first()
        val first = trip.transitLegs.first()
        val before = trip.startTime.minusSeconds(6 * 60L)
        val leave = TripStatus.at(before, trip)
        assertEquals(TripStatus.Phase.BEFORE_LEAVING, leave.phase)
        assertEquals("Leave in 6 min", leave.headline)
        assertTrue(leave.detail.contains(first.from.name))
        assertEquals(first, leave.liveLeg(trip, before))
        assertEquals(trip.startTime.minusSeconds(300), TripStatus.reminderTime(trip))
        val riding = first.startTime.plusSeconds(30)
        val ride = TripStatus.at(riding, trip)
        assertEquals(TripStatus.Phase.RIDING, ride.phase)
        assertEquals("Get off at ${first.to.name}", ride.headline)
        assertEquals(first, ride.liveLeg(trip, riding))
        val walk = trip.transitLegs.last().endTime
        val last = TripStatus.at(walk, trip)
        assertEquals(TripStatus.Phase.WALKING, last.phase)
        assertNull(last.liveLeg(trip, walk))
        assertEquals(trip.endTime, last.nextEvent)
        assertEquals(TripStatus.Phase.ARRIVED, TripStatus.at(trip.endTime.plusSeconds(1), trip).phase)
    }

    @Test fun minutesRoundUpAndNeverGoNegative() {
        assertEquals(4, LiveTripText.minutesLeft(now.plusSeconds(181), now))
        assertEquals(3, LiveTripText.minutesLeft(now.plusSeconds(180), now))
        assertEquals(0, LiveTripText.minutesLeft(now.minusSeconds(300), now))
    }

    @Test fun platformsWithBlankTracksLeftOut() {
        assertEquals("Pl. 51 → Pl. 8", LiveTripText.platforms("51", "8"))
        assertEquals("→ Pl. 8", LiveTripText.platforms(" ", "8"))
        assertEquals("Pl. 51", LiveTripText.platforms("51", null))
        assertNull(LiveTripText.platforms(null, ""))
    }

    @Test fun platformsInTheAppsLanguage() {
        val before = L10n.locale
        L10n.install(mapOf("Pl. %@" to "Gl. %s"), Locale.GERMAN) { if (it == 1L) "one" else "other" }
        try {
            assertEquals("Gl. 51 → Gl. 8", LiveTripText.platforms("51", "8"))
        } finally {
            L10n.install(emptyMap(), before) { if (it == 1L) "one" else "other" }
        }
    }

    @Test fun emptyPartsLeaveNoStrayDots() {
        assertEquals("Very tight change", LiveTripText.joined("Very tight change", ""))
        assertEquals("Pl. 2 → Pl. 3 · R 1990 · Safe change", LiveTripText.joined("Pl. 2 → Pl. 3", "R 1990", null, "Safe change", " "))
        assertEquals("", LiveTripText.joined(null, ""))
    }

    @Test fun cardsGrowWithTheTextSize() {
        assertEquals(LiveTripText.STAGE_CARD_DP, LiveTripText.stageCardHeight(0.85f), 0.01f)
        assertEquals(2 * LiveTripText.STAGE_CARD_DP, LiveTripText.stageCardHeight(2f), 0.01f)
        assertEquals(2 * LiveTripText.STAGE_CARD_DP, LiveTripText.stageCardHeight(3f), 0.01f)
        val small = LiveTripText.peekHeight(1f, hasChange = true)
        val large = LiveTripText.peekHeight(2f, hasChange = true)
        assertTrue(large > small)
        assertEquals(LiveTripText.stageCardHeight(1f) + 8f + LiveTripText.changeCardHeight(1f) + LiveTripText.SHEET_EXTRA_DP, small, 0.01f)
        assertEquals(LiveTripText.stageCardHeight(1f) + LiveTripText.SHEET_EXTRA_DP, LiveTripText.peekHeight(1f, hasChange = false), 0.01f)
    }
}

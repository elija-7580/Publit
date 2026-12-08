// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui.trips

import io.github.elija7580.publit.sherlane.JourneyDto
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.assertFalse
import org.junit.Test

class TripsRulesTest {
    private val now = Instant.parse("2026-12-08T10:00:00Z")

    @Test
    fun accountJourneysOfPhoneTripsAreLeftOut() {
        val journeys = listOf(
            JourneyDto(id = 1, clientId = "ABC-1"),
            JourneyDto(id = 2, clientId = "other"),
            JourneyDto(id = 3, clientId = null),
        )
        val kept = TripsRules.accountOnly(journeys, phoneTripIds = setOf("abc-1"))
        assertEquals(listOf(2, 3), kept.map { it.id })
    }

    @Test
    fun windowReadsTheServerTimesAndNullsTheBadOnes() {
        val journey = JourneyDto(startsAt = "2026-12-08T10:00:00Z", endsAt = "not a time")
        val (start, end) = TripsRules.window(journey)
        assertEquals(Instant.parse("2026-12-08T10:00:00Z"), start)
        assertNull(end)
    }

    @Test
    fun aJourneyWithoutAnEndCountsAsUpcoming() {
        assertTrue(TripsRules.isUpcoming(end = null, now = now))
        assertTrue(TripsRules.isUpcoming(end = now.plusSeconds(60), now = now))
        assertFalse(TripsRules.isUpcoming(end = now.minusSeconds(60), now = now))
    }

    @Test
    fun searchMatchesEveryWordIgnoringCase() {
        assertTrue(TripsRules.matches("", "Zagreb → Split"))
        assertTrue(TripsRules.matches("ZAGREB split", "Zagreb → Split"))
        assertFalse(TripsRules.matches("wien", "Zagreb → Split"))
    }

    private data class PhoneTrip(val id: String, val start: Instant, val end: Instant)

    @Test
    fun theFollowedTripIsTheNextTripWhileItHasNotEnded() {
        val trips = listOf(PhoneTrip("a", now.plusSeconds(3600), now.plusSeconds(7200)), PhoneTrip("b", now.minusSeconds(600), now.plusSeconds(600)))
        assertEquals("b", TripsRules.nextTrip(trips, { it.id }, { it.start }, { it.end }, activeId = "b", now = now)?.id)
    }

    @Test
    fun withoutAFollowedTripTheSoonestTripThatHasNotStartedIsNext() {
        val trips = listOf(PhoneTrip("late", now.plusSeconds(7200), now.plusSeconds(9000)),
            PhoneTrip("soon", now.plusSeconds(600), now.plusSeconds(1200)),
            PhoneTrip("past", now.minusSeconds(7200), now.minusSeconds(6000)))
        assertEquals("soon", TripsRules.nextTrip(trips, { it.id }, { it.start }, { it.end }, activeId = null, now = now)?.id)
    }

    @Test
    fun withNothingToComeThereIsNoNextTrip() {
        val trips = listOf(PhoneTrip("past", now.minusSeconds(7200), now.minusSeconds(6000)))
        assertNull(TripsRules.nextTrip(trips, { it.id }, { it.start }, { it.end }, activeId = null, now = now))
    }

    @Test
    fun theNextTripIsNotListedAgainInTheRestOfUpcoming() {
        assertEquals(listOf("b", "c"), TripsRules.withoutNext(listOf("a", "b", "c"), "a") { it })
        assertEquals(listOf("a", "b"), TripsRules.withoutNext(listOf("a", "b"), null) { it })
    }

    @Test
    fun listStateTellsEmptyFromNoMatchAndLoadingFromFailed() {
        assertEquals(TripsListState.ROWS, TripsRules.listState(loading = false, failed = false, rowsShown = 2, rowsBeforeSearch = 2))
        assertEquals(TripsListState.NO_MATCH, TripsRules.listState(loading = false, failed = false, rowsShown = 0, rowsBeforeSearch = 2))
        assertEquals(TripsListState.LOADING, TripsRules.listState(loading = true, failed = false, rowsShown = 0, rowsBeforeSearch = 0))
        assertEquals(TripsListState.FAILED, TripsRules.listState(loading = false, failed = true, rowsShown = 0, rowsBeforeSearch = 0))
        assertEquals(TripsListState.EMPTY, TripsRules.listState(loading = false, failed = false, rowsShown = 0, rowsBeforeSearch = 0))
    }

    @Test
    fun upcomingIsInTimeOrderWithUndatedLast() {
        val items = listOf<Pair<String, Instant?>>("late" to now.plusSeconds(300), "none" to null, "early" to now.plusSeconds(60))
        assertEquals(listOf("early", "late", "none"), TripsRules.byStart(items) { it.second }.map { it.first })
    }

    @Test
    fun pastIsNewestFirstWithUndatedLast() {
        val items = listOf<Pair<String, Instant?>>("old" to now.minusSeconds(900), "none" to null, "new" to now.minusSeconds(60))
        assertEquals(listOf("new", "old", "none"), TripsRules.pastFirst(items) { it.second }.map { it.first })
    }
}

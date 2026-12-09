// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TicketReadingsTest {
    private fun item(key: String, state: String) = TicketReadingItem(blobKey = key, state = state)

    @Test
    fun aReadyReadingNotOpenedYetIsACardToCheck() {
        val cards = ReadingCards.of(listOf(item("a", READING_READY)), opened = emptySet(), dismissed = emptySet())
        assertEquals(listOf(ReadingCard("a", ReadingCardKind.READY)), cards)
    }

    @Test
    fun aReadyReadingAlreadyOpenedShowsNoCard() {
        assertEquals(emptyList<ReadingCard>(), ReadingCards.of(listOf(item("a", READING_READY)), opened = setOf("a"), dismissed = emptySet()))
    }

    @Test
    fun aFailedReadingIsACardUntilItIsDismissed() {
        assertEquals(listOf(ReadingCard("b", ReadingCardKind.FAILED)),
            ReadingCards.of(listOf(item("b", READING_FAILED)), opened = emptySet(), dismissed = emptySet()))
        assertEquals(emptyList<ReadingCard>(),
            ReadingCards.of(listOf(item("b", READING_FAILED)), opened = emptySet(), dismissed = setOf("b")))
    }

    @Test
    fun aWaitingReadingOrAMissingKeyShowsNothing() {
        assertEquals(emptyList<ReadingCard>(), ReadingCards.of(listOf(item("c", "Waiting"), item("", READING_READY)), emptySet(), emptySet()))
    }

    @Test
    fun theDraftTakesTheNameAndTheEnds() {
        val draft = ReadingForm(blobKey = "k", extraction = ReadingExtraction(ticketName = "Day pass", originName = "Zagreb", destinationName = ""))
            .toDraft()
        assertEquals("Day pass", draft.title)
        assertEquals("Zagreb", draft.origin)
        assertNull(draft.destination)
    }

    @Test
    fun theDraftUsesTheRouteWhenThereIsNoName() {
        val draft = ReadingForm(blobKey = "k", extraction = ReadingExtraction(ticketName = " ", routeDescription = "Zagreb - Split")).toDraft()
        assertEquals("Zagreb - Split", draft.title)
        assertNull(ReadingForm(blobKey = "k").toDraft().origin)
    }
}

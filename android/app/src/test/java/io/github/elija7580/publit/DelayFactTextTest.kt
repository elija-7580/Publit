// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.DelayFactText
import io.github.elija7580.publit.data.LegDelayFact
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class DelayFactTextTest {
    private fun fact(
        delay: String? = null,
        low: Int? = null,
        high: Int? = null,
        runs: Long? = null,
        notRunOneIn: Int? = null,
        cancelledOneIn: Int? = null,
    ) = LegDelayFact(
        legIndex = 0, delay = delay, minutesLow = low, minutesHigh = high, observations = runs,
        notRunOneIn = notRunOneIn, cancelledOneIn = cancelledOneIn, notable = false,
    )

    @Test
    fun aLateUsualDelayQuotesTheRangeAndTheRecordedRuns() {
        val lines = DelayFactText.lines("UsuallyOk", fact(delay = "Late", low = 2, high = 4, runs = 12))
        assertEquals(listOf("Usually 2–4 min late at the boarding stop, from 12 recorded runs"), lines)
    }

    @Test
    fun withoutARangeTheDelayIsStillSaidWithItsRuns() {
        val lines = DelayFactText.lines(null, fact(delay = "Early", runs = 3))
        assertEquals(listOf("Usually early at the boarding stop, from 3 recorded runs"), lines)
    }

    @Test
    fun aDelayWithoutRecordedRunsIsNotSaid() {
        assertTrue(DelayFactText.lines(null, fact(delay = "Late", low = 1, high = 2, runs = 0)).isEmpty())
        assertTrue(DelayFactText.lines(null, fact(delay = "Late", low = 1, high = 2, runs = null)).isEmpty())
    }

    @Test
    fun runsSeenAndCancelledAreOneInN() {
        val lines = DelayFactText.lines("Reliable", fact(notRunOneIn = 8, cancelledOneIn = 12))
        assertEquals(
            listOf(
                "About one run in 8 was not seen in the live data",
                "About one run in 12 was cancelled, from the recorded history",
            ),
            lines,
        )
    }

    @Test
    fun noDataSaysNotEnoughHistoryAndNothingElseDoes() {
        assertEquals(listOf("Not enough history yet"), DelayFactText.lines("NoData", null))
        assertEquals(listOf("Not enough history yet"), DelayFactText.lines("NoData", fact()))
        assertTrue(DelayFactText.lines("Reliable", null).isEmpty())
        assertTrue(DelayFactText.lines("Reliable", fact()).isEmpty())
    }

    @Test
    fun noLineCarriesAPercentageOrAChance() {
        val all = DelayFactText.lines("Risky", fact(delay = "Late", low = 1, high = 3, runs = 5, notRunOneIn = 9, cancelledOneIn = 10))
        assertTrue(all.none { it.contains('%') || it.contains("chance", ignoreCase = true) })
    }
}

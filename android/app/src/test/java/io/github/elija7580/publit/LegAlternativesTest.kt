// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.SmartRouting
import io.github.elija7580.publit.data.TransitousClient
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** Smaller plan answers (Dec 2026, "requests time out"): next vehicles per ride only for searches leaving soon. */
class LegAlternativesTest {
    private val now = Instant.ofEpochSecond(1_800_000_000)

    @Test fun onlySearchesLeavingSoonAskForAlternatives() {
        assertTrue(TransitousClient.wantsLegAlternatives(null, now))
        assertTrue(TransitousClient.wantsLegAlternatives(now.plusSeconds(3600), now))
        assertFalse(TransitousClient.wantsLegAlternatives(now.plusSeconds(3 * 3600), now))
        assertFalse("tomorrow", TransitousClient.wantsLegAlternatives(now.plusSeconds(86_400), now))
        assertTrue(TransitousClient.wantsLegAlternatives(now.minusSeconds(600), now))
    }

    @Test fun smartRoutingLeavesOutAlternativesWhenAsked() {
        val with = SmartRouting.queryItems(arriveBy = false, legAlternatives = true).map { it.first }
        val without = SmartRouting.queryItems(arriveBy = false, legAlternatives = false).map { it.first }
        assertTrue(with.contains("numLegAlternatives"))
        assertFalse(without.contains("numLegAlternatives"))
        assertTrue("the rest of smart routing stays", without.contains("slowDirect"))
    }

    @Test fun refreshAsksForAlternativesWithSmartRouting() {
        val on = TransitousClient.refreshQuery("x", smart = true).toMap()
        assertEquals("2", on["numLegAlternatives"])
        assertEquals("false", on["withFares"])
        assertFalse(TransitousClient.refreshQuery("x", smart = false).toMap().containsKey("numLegAlternatives"))
    }
}

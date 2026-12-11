// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.SupportNudge
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Duration
import java.time.Instant

/** When the "Support Publit" card shows in Saved (same rules as iOS `SupportNudgeTests`). */
class SupportNudgeTest {
    private val now = Instant.ofEpochSecond(1_800_000_000)

    @Test fun notBeforeTheTenthArrival() {
        assertFalse(SupportNudge.shouldShow(9, null, now))
        assertTrue(SupportNudge.shouldShow(10, null, now))
    }

    @Test fun putAwayItStaysAwayForHalfAYear() {
        assertFalse(SupportNudge.shouldShow(40, now.minus(Duration.ofDays(179)), now))
        assertTrue(SupportNudge.shouldShow(40, now.minus(Duration.ofDays(180)), now))
    }
}

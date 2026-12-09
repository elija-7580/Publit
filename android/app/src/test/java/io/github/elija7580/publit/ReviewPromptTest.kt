// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.ReviewPrompt
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Duration
import java.time.Instant

/** When Publit asks for a rating (same rules as iOS `ReviewPromptTests`). */
class ReviewPromptTest {
    private val now = Instant.ofEpochSecond(1_800_000_000)

    @Test fun notBeforeTheThirdGoodArrival() {
        assertFalse(ReviewPrompt.shouldAsk(2, null, null, "1.3", now))
        assertTrue(ReviewPrompt.shouldAsk(3, null, null, "1.3", now))
    }

    @Test fun oncePerVersion() {
        val long = now.minus(Duration.ofDays(200))
        assertFalse(ReviewPrompt.shouldAsk(9, long, "1.3", "1.3", now))
        assertTrue(ReviewPrompt.shouldAsk(9, long, "1.3", "1.4", now))
    }

    @Test fun waits120Days() {
        assertFalse(ReviewPrompt.shouldAsk(9, now.minus(Duration.ofDays(30)), "1.2", "1.4", now))
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.ui.RailDots
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** The dotted rail fills a row of any height (same rule as iOS `RailDotsTests`). */
class RailDotsTest {
    @Test fun dotsFollowTheHeight() {
        assertEquals(1, RailDots.count(3f))
        assertEquals(3, RailDots.count(22f))
        assertEquals(8, RailDots.count(61.5f))
        for (h in listOf(22f, 26f, 44f, 130f)) assertTrue(h / RailDots.count(h) in 5.3f..10.7f)
    }
}

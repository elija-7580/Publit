// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import java.time.Instant
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class UsualRouteStaleTest {
    private val now = Instant.parse("2026-12-08T10:00:00Z")

    @Test
    fun aRouteNeverCheckedIsStale() {
        assertTrue(UsualRouteChecks.isStale(null, now))
    }

    @Test
    fun aCheckOfThreeMinutesOrMoreIsStaleAndAnyNewerIsNot() {
        assertFalse(UsualRouteChecks.isStale(now.minusSeconds(179), now))
        assertTrue(UsualRouteChecks.isStale(now.minusSeconds(180), now))
        assertTrue(UsualRouteChecks.isStale(now.minusSeconds(600), now))
    }
}

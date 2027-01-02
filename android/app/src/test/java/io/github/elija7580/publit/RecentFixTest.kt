// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.location.Fix
import io.github.elija7580.publit.location.recent
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** "Current location" in a search is where the phone is now, not the last known position (car time of 1 min, 12.12.2026). */
class RecentFixTest {
    private val now = 10_000_000_000_000L
    private fun fix(lat: Double, ageSeconds: Long) = Fix(LatLon(lat, 7.62), 10f, now - ageSeconds * 1_000_000_000L, "test")
    private val home = fix(51.95, ageSeconds = 3_600)
    private val here = fix(52.05, ageSeconds = 1)

    @Test fun anOldLastKnownPositionIsNotWhereThePhoneIs() = runBlocking {
        assertEquals(here, flowOf(home, here).recent(now = { now }))
    }

    @Test fun aRecentPositionIsUsedAtOnce() = runBlocking {
        val recent = fix(51.95, ageSeconds = 59)
        assertEquals(recent, flowOf(recent, here).recent(now = { now }))
    }

    @Test fun withoutANewFixTheNewestOneIsUsedAfterTheWait() = runBlocking {
        val newer = fix(51.96, ageSeconds = 600)
        assertEquals(newer, flow { emit(home); emit(newer); awaitCancellation() }.recent(waitMs = 50, now = { now }))
    }

    @Test fun withoutAnyFixThereIsNone() = runBlocking {
        assertNull(emptyFlow<Fix>().recent(now = { now }))
    }
}

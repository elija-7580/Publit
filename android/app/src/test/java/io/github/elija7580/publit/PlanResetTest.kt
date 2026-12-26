// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.ui.PlanState
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.Instant

class PlanResetTest {
    @Test fun routeFromHereClearsPreviousResultsAndCursors() {
        val stale = Itinerary("a", 60, Instant.EPOCH, Instant.EPOCH.plusSeconds(60), legs = emptyList())
        val state = PlanState(to = null, loadingMore = true, loading = true, opened = stale, walkOnly = stale,
            routes = listOf(stale), searched = true, error = "old", note = "old", nextCursor = "b", previousCursor = "c")
        assertEquals(PlanState(), state.withoutResults())
    }
}

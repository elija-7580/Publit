// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.LiveMap
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** #445/#455, same cases as iOS LiveSourceTests. */
class LiveSourceTest {
    @Test fun staleOnlyAfterMissedRefreshes() {
        val loaded = Instant.ofEpochSecond(1_800_000_000)
        assertNull(LiveMap.staleNotice(null, 30, loaded))
        assertNull(LiveMap.staleNotice(loaded, 30, loaded.plusSeconds(119)))
        assertNotNull(LiveMap.staleNotice(loaded, 30, loaded.plusSeconds(120)))
        assertNull(LiveMap.staleNotice(loaded, 120, loaded.plusSeconds(180)))
    }

    @Test fun sourceNoteNamesTheOperator() {
        assertTrue(LiveMap.sourceNote("TTC").contains("TTC"))
        assertFalse(LiveMap.sourceNote(" ").contains("Transitous"))
    }
}

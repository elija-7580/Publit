// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui

import org.junit.Assert.assertEquals
import org.junit.Test

class PublitTabsTest {
    @Test
    fun fiveTabsInTheSherlaneOrder() {
        assertEquals(listOf("home", "trips", "map", "tickets", "profile"), PublitTab.entries.map { it.id })
    }

    @Test
    fun oldTabIdsOpenHome() {
        assertEquals(PublitTab.HOME, PublitTab.of("nearby"))
        assertEquals(PublitTab.HOME, PublitTab.of("plan"))
        assertEquals(PublitTab.HOME, PublitTab.of("saved"))
        assertEquals(PublitTab.HOME, PublitTab.of(null))
        assertEquals(PublitTab.HOME, PublitTab.of("unknown"))
    }

    @Test
    fun knownIdsOpenTheirTab() {
        assertEquals(PublitTab.MAP, PublitTab.of("map"))
        assertEquals(PublitTab.TICKETS, PublitTab.of("tickets"))
        assertEquals(PublitTab.TRIPS, PublitTab.of("trips"))
        assertEquals(PublitTab.PROFILE, PublitTab.of("profile"))
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.ui.MapAppearance
import org.junit.Assert.*
import org.junit.Test

class MapAppearanceTest {
    @Test fun changingJustTheBaseInvalidatesTheStationaryMap() {
        val muted = MapAppearance("muted", false)
        val standard = MapAppearance("standard", false)
        val satellite = MapAppearance("satellite", false)
        assertEquals(muted, MapAppearance("muted", false))
        assertNotEquals(muted, standard)
        assertNotEquals(standard, satellite)
        assertTrue(muted.url.endsWith("/positron"))
        assertTrue(standard.url.endsWith("/liberty"))
        assertTrue(satellite.url.contains("s2cloudless"))
        assertEquals(satellite.url, MapAppearance("satellite", true).url)
        assertTrue(MapAppearance("standard", true).url.endsWith("/dark"))
    }
}

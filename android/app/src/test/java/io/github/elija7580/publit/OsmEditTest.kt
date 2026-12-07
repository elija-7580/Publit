// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.ShareLinks
import org.junit.Assert.assertEquals
import org.junit.Test
import java.util.Locale

/** Wish #60: "Edit in OpenStreetMap" opens the OSM editor at the stop, as OSMEdit on iOS. */
class OsmEditTest {
    @Test fun editorAtTheStopWithADotWhateverTheLocale() {
        val before = Locale.getDefault()
        try {
            Locale.setDefault(Locale.GERMANY)
            assertEquals("https://www.openstreetmap.org/edit#map=19/48.198500/16.372100", ShareLinks.osmEdit(LatLon(48.1985, 16.3721)))
        } finally { Locale.setDefault(before) }
    }
}

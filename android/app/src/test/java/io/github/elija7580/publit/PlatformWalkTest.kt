// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.PlatformWalk
import io.github.elija7580.publit.data.StationPlatform
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** #427, same cases as iOS PlatformWalkTests. */
class PlatformWalkTest {
    private val station = LatLon(50.10668, 8.662828)
    private val platforms = listOf(
        StationPlatform(listOf("11", "12"), LatLon(50.1078, 8.6630), 0.0),
        StationPlatform(listOf("1", "2"), LatLon(50.1065, 8.6655)),
        StationPlatform(listOf("101", "102"), LatLon(50.10670, 8.66290), -2.0),
    )

    @Test fun refsFromOsmTags() {
        assertEquals(listOf("11", "12"), PlatformWalk.refs(mapOf("ref" to "11;12")))
        assertEquals(listOf("3", "4"), PlatformWalk.refs(mapOf("railway:track_ref" to "3", "local_ref" to "Gleis 3/4")))
        assertEquals("7A", PlatformWalk.normalize("Gleis 7a"))
        assertTrue(PlatformWalk.refs(emptyMap()).isEmpty())
    }

    @Test fun addsTheWayFromTheStationPointToTheTrack() {
        val extra = PlatformWalk.extraMeters(station, "11", platforms)
        assertTrue(extra > 100)
        assertEquals(0.0, PlatformWalk.extraMeters(station, "101", platforms), 0.0)
        assertEquals(extra, PlatformWalk.extraMeters(station, "11a", platforms), 0.0)
        assertEquals(0.0, PlatformWalk.extraMeters(station, "77", platforms), 0.0)
        assertEquals(0.0, PlatformWalk.extraMeters(station, null, platforms), 0.0)
        assertEquals(0.0, PlatformWalk.extraMeters(LatLon(50.2, 8.7), "11", platforms), 0.0)
    }
}

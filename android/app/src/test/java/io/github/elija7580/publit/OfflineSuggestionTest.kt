// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.offline.OfflineSuggestion
import org.junit.Assert.*
import org.junit.Test
import java.io.File

/** Which country the card on Plan offers for offline use; the same cases as `OfflineSuggestionTests` on iOS. */
class OfflineSuggestionTest {
    private val vienna = LatLon(48.2082, 16.3738)
    private val sydney = LatLon(-33.8688, 151.2093)

    private fun area(id: String, near: Map<String, Int>) = OfflineSuggestion(id, id.uppercase(), id, 1_000_000, near)

    private fun pick(list: List<OfflineSuggestion>, here: LatLon?, region: String? = null, installed: Set<String> = emptySet(),
                     closed: Set<String> = emptySet()) = OfflineSuggestion.pick(list, here, region, installed, closed)?.id

    /** Trains from abroad stop in Vienna as well: the file with the most departures around you is the right one. */
    @Test fun theFileThatKnowsMostAboutThePlaceWins() {
        val list = listOf(area("hu", mapOf("192,65" to 900)), area("at", mapOf("192,65" to 90_000)), area("de", mapOf("210,53" to 200_000)))
        assertEquals("at", pick(list, vienna, "DE"))
        assertNull("somewhere without a timetable the phone's region is no help", pick(list, sydney, "DE"))
        assertEquals("de", pick(list, null, "DE"))
        assertNull(pick(list, null, "US"))
        assertNull(pick(list, null))
    }

    @Test fun atABorderThePhoneRegionDecides() {
        val bregenz = LatLon(47.503, 9.74)
        val list = listOf(area("de", mapOf("190,38" to 70_000)), area("at", mapOf("190,38" to 19_000)), area("it", mapOf("167,49" to 9_000)))
        assertEquals("at", pick(list, bregenz, "AT"))
        assertEquals("Italy has nothing there", "de", pick(list, bregenz, "IT"))
    }

    @Test fun nothingIsOfferedTwice() {
        val list = listOf(area("hu", mapOf("192,65" to 900)), area("at", mapOf("192,65" to 90_000)))
        assertNull("Austria is on the phone: Hungary is no replacement", pick(list, vienna, installed = setOf("at")))
        assertNull(pick(list, vienna, closed = setOf("at")))
        assertEquals("at", pick(list, vienna, installed = setOf("hu"), closed = setOf("hu")))
    }

    /** Cells are named by their south-west corner, also south of the equator and west of Greenwich. */
    @Test fun cellsBelowZero() {
        val lisbon = area("pt", mapOf("154,-37" to 7))
        assertEquals(7, lisbon.departures(LatLon(38.72, -9.14)))
        assertEquals(0, lisbon.departures(LatLon(38.72, -8.99)))
        assertEquals(0, lisbon.departures(LatLon(Double.NaN, 0.0)))
    }

    /** The list that comes with the app is the one on iOS, and capitals lead to their own country. */
    @Test fun listInTheApp() {
        val text = File("src/main/assets/${OfflineSuggestion.ASSET}").readText()
        val ios = File("../../Sources/Models/${OfflineSuggestion.ASSET}")
        if (ios.exists()) assertEquals("run tools/offline/app_list.py", ios.readText(), text)
        val all = OfflineSuggestion.parse(text)
        assertTrue(all.size >= 30)
        val capitals = mapOf("at" to vienna, "de" to LatLon(52.52, 13.405), "fr" to LatLon(48.8566, 2.3522), "gb" to LatLon(51.5074, -0.1278),
            "hu" to LatLon(47.4979, 19.0402), "sk" to LatLon(48.1486, 17.1077), "ch" to LatLon(46.948, 7.4474), "lu" to LatLon(49.6117, 6.1319),
            "be" to LatLon(50.8503, 4.3517), "cy" to LatLon(35.17, 33.36), "pt" to LatLon(38.7223, -9.1393), "rs" to LatLon(44.7866, 20.4489))
        for ((id, place) in capitals) assertEquals(id, pick(all, place))
    }
}

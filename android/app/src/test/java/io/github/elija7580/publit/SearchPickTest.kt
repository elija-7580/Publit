// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.GeocodeArea
import io.github.elija7580.publit.data.GeocodeMatch
import io.github.elija7580.publit.data.SearchMemberDto
import io.github.elija7580.publit.data.SearchPick
import io.github.elija7580.publit.data.SearchPickCaller
import io.github.elija7580.publit.data.SearchRowDto
import io.github.elija7580.publit.data.SearchStationDto
import io.github.elija7580.publit.data.TransitGraphMapping
import io.github.elija7580.publit.data.encodeJson
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** `POST search/pick`: the body the map receives, its length caps, and the caller made once per run. */
class SearchPickTest {
    private val caller = "abcdefghijklmnop0123456789-_ABCD"

    private fun row(kind: String, title: String = "Trg bana", category: String? = null, members: List<SearchMemberDto>? = null) =
        TransitGraphMapping.geocodeMatch(SearchRowDto(kind = kind, title = title, area = "Zagreb", category = category,
            lat = 45.813, lon = 15.977, station = members?.let { SearchStationDto(it) }))!!

    @Test fun aStationPickCarriesItsKindLabelAreaAndStopIdsBusiestFirst() {
        val station = row("station", members = listOf(SearchMemberDto(id = 3, onestopId = "s-busy", globalId = "gt-st-3"),
            SearchMemberDto(id = 4, onestopId = "s-quiet")))
        val pick = SearchPick.of(station, "  trg bana ", caller)!!
        assertEquals("trg bana", pick.text)
        assertEquals("station", pick.kind)
        assertEquals("Trg bana", pick.label)
        assertEquals("Zagreb", pick.area)
        assertEquals(listOf("s-busy", "s-quiet"), pick.onestopIds)
        assertEquals(caller, pick.caller)
        val keys = Json.parseToJsonElement(encodeJson(pick)).jsonObject.keys
        assertEquals(setOf("text", "kind", "label", "area", "lat", "lon", "onestopIds", "caller"), keys)
    }

    @Test fun aPlaceKeepsItsCategoryAndANullFieldIsLeftOut() {
        val pick = SearchPick.of(row("poi", title = "Muzej", category = "museum"), "muzej", caller = null)!!
        assertEquals("museum", pick.category)
        assertNull(pick.onestopIds)
        val keys = Json.parseToJsonElement(encodeJson(pick)).jsonObject.keys
        assertFalse("caller" in keys)
        assertFalse("onestopIds" in keys)
    }

    @Test fun addressesAndRowsFromElsewhereAreNeverSent() {
        assertNull(SearchPick.of(row("address", title = "Savska 1"), "savska"))
        // A pin or a saved place has no search kind.
        assertNull(SearchPick.of(GeocodeMatch(type = "PLACE", name = "Café", lat = 45.8, lon = 15.9), "cafe"))
        assertNull(SearchPick.of(row("settlement", title = "Velika Gorica"), "   "))
        assertNotNull(SearchPick.of(row("settlement", title = "Velika Gorica"), "velika"))
    }

    @Test fun everyFieldIsCutToTheServersCaps() {
        val long = "x".repeat(500)
        val ids = (0 until 80).map { "id-$it" } + "i".repeat(101)
        val m = GeocodeMatch(type = "STOP", name = long, lat = 45.8, lon = 15.9, areas = listOf(GeocodeArea(long)),
            category = long, searchKind = "station", onestopIds = ids)
        val pick = SearchPick.of(m, long, caller)!!
        assertEquals(SearchPick.TEXT_MAX, pick.text.length)
        assertEquals(SearchPick.LABEL_MAX, pick.label.length)
        assertEquals(SearchPick.AREA_MAX, pick.area!!.length)
        assertEquals(SearchPick.CATEGORY_MAX, pick.category!!.length)
        assertEquals(SearchPick.ONESTOP_IDS_MAX, pick.onestopIds!!.size)
        assertTrue(pick.onestopIds!!.all { it.length <= SearchPick.ONESTOP_ID_MAX })
    }

    @Test fun anUnusablePositionOrABadCallerIsNotSent() {
        assertNull(SearchPick.of(GeocodeMatch(type = "PLACE", name = "X", lat = 95.0, lon = 15.9, searchKind = "settlement"), "xyz"))
        val ok = GeocodeMatch(type = "PLACE", name = "X", lat = 45.0, lon = 15.9, searchKind = "settlement")
        // A caller the map would refuse (400) is left out, so the pick still counts its day.
        assertNull(SearchPick.of(ok, "xyz", "short")!!.caller)
        assertNull(SearchPick.of(ok, "xyz", "has spaces in it, too many")!!.caller)
    }

    @Test fun theCallerIsMadeOncePerRunWithTheShapeTheMapAccepts() {
        val current = SearchPickCaller.current
        assertTrue(SearchPickCaller.isValid(current))
        assertTrue(current.length in 16..64)
        assertEquals(current, SearchPickCaller.current)
        assertNotEquals(SearchPickCaller.make(), SearchPickCaller.make())
        assertEquals(16, SearchPickCaller.make(4).length)
        assertEquals(64, SearchPickCaller.make(500).length)
        assertFalse(SearchPickCaller.isValid("a".repeat(15)))
        assertFalse(SearchPickCaller.isValid("a".repeat(65)))
        assertFalse(SearchPickCaller.isValid("abcdefghijklmnopä"))
    }
}

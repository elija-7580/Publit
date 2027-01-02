// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.core.Polyline
import io.github.elija7580.publit.data.EncodedPolyline
import io.github.elija7580.publit.data.ExitAdvice
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.PlatformOutline
import io.github.elija7580.publit.data.PlatformWalk
import io.github.elija7580.publit.data.StationPlatform
import io.github.elija7580.publit.data.StationPlatforms
import io.github.elija7580.publit.data.WalkRoute
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import kotlin.math.cos

/**
 * Publit#289, same cases and recorded stations as iOS BoardingPlatformTests: front, middle and back of the train are
 * measured on the platform from OpenStreetMap, because the feed's stop point is often at one end of it.
 */
class BoardingPlatformTest {
    private class Case(val name: String, val expected: String?, val legs: List<Leg>, val platforms: List<StationPlatform>)

    private val json = Json { ignoreUnknownKeys = true; explicitNulls = false; coerceInputValues = true }
    private val recorded by lazy {
        json.parseToJsonElement(javaClass.classLoader!!.getResource("boarding_platforms.json")!!.readText()).jsonObject["cases"]!!.jsonArray.map {
            val c = it.jsonObject
            Case(c["name"]!!.jsonPrimitive.content, c["expected"]?.jsonPrimitive?.contentOrNull,
                json.decodeFromJsonElement(ListSerializer(Leg.serializer()), c["legs"]!!), StationPlatforms.parse(c["platforms"].toString()))
        }
    }

    @After fun clear() = StationPlatforms.clear()

    @Test fun recordedStationsGetThePartTheirPlatformShows() {
        assertEquals(9, recorded.size)
        for (c in recorded) {
            val a = ExitAdvice.forRide(0, c.legs, corrected = false) { PlatformWalk.outlines(it, c.platforms) }
            assertEquals(c.name, c.expected, a?.part?.key)
        }
    }

    @Test fun aTrainWithoutAKnownPlatformGetsNoPart() {
        for (c in recorded) assertNull(c.name, ExitAdvice.forRide(0, c.legs, corrected = false) { emptyList() }?.part)
    }

    @Test fun stairsBesideThePlatformOrFromAnotherFloorAreNotItsStairs() {
        val ber = recorded.first { it.name == "ber_rb24" }
        val stairs = ExitAdvice.leavesPlatform(WalkRoute(ber.legs[1]))!!
        assertTrue(PlatformWalk.outlines(ber.legs[0].to, ber.platforms).mapNotNull { it.aside(stairs) }.max() > ExitAdvice.MAX_STAIRS_ASIDE)
        val krems = recorded.first { it.name == "krems" }
        fun part(level: Double?) = ExitAdvice.forRide(0, krems.legs, corrected = false) { p ->
            PlatformWalk.outlines(p, krems.platforms).map { PlatformOutline(it.ends, level) }
        }?.part
        assertEquals(ExitAdvice.Part.MIDDLE, part(krems.legs[1].steps?.firstOrNull()?.fromLevel))
        assertNull(part(-3.0))
    }

    // Made-up station: the train drives north, the stop point is at the platform's south end.

    private val stop = LatLon(50.0, 10.0)
    private fun at(north: Double, east: Double = 0.0) =
        LatLon(stop.lat + north / 110_540, stop.lon + east / (111_320 * cos(Math.toRadians(stop.lat))))
    private fun platform(refs: List<String>, from: Double, to: Double, east: Double = 3.0, edge: Boolean = false) =
        StationPlatform(refs, at((from + to) / 2, east), ends = listOf(at(from, east), at(to, east)), isEdge = edge)
    private fun place(p: LatLon, track: String? = null) = Place(name = "S", lat = p.lat, lon = p.lon, track = track)
    private fun leg(mode: String, from: LatLon, to: LatLon, track: String? = null, fromTrack: String? = null) =
        Leg(mode = mode, from = place(from, fromTrack), to = place(to, track), startTime = Instant.ofEpochSecond(1_798_900_000L),
            endTime = Instant.ofEpochSecond(1_798_900_600L), legGeometry = EncodedPolyline(Polyline.encode(listOf(from, to), 6), 6, 2))
    private fun outlines(track: String?, vararg platforms: StationPlatform) = PlatformWalk.outlines(place(stop, track), platforms.toList())

    @Test fun thePartIsMeasuredFromTheMiddleOfThePlatform() {
        val ride = leg("REGIONAL_RAIL", at(-900.0), stop, "2")
        val own = outlines("2", platform(listOf("2"), 0.0, 300.0))
        assertEquals("ahead of the stop point, at the back of the train", ExitAdvice.Part.BACK, ExitAdvice.part(ride, at(20.0), own))
        assertEquals(ExitAdvice.Part.MIDDLE, ExitAdvice.part(ride, at(150.0), own))
        assertEquals(ExitAdvice.Part.FRONT, ExitAdvice.part(ride, at(280.0), own))
        assertNull("between middle and front", ExitAdvice.part(ride, at(215.0), own))
        assertNull("no platform known", ExitAdvice.part(ride, at(20.0)))
        assertEquals("a metro fills its platform", ExitAdvice.Part.FRONT, ExitAdvice.part(leg("SUBWAY", at(-900.0), stop), at(60.0)))
    }

    @Test fun thePlatformOfTheTrack() {
        val station = arrayOf(platform(listOf("1"), -20.0, 200.0, east = -8.0), platform(listOf("2A"), 0.0, 150.0),
            platform(listOf("2B"), 150.0, 300.0), platform(emptyList(), -10.0, 90.0, east = 2.0))
        fun ends(vararg p: LatLon) = listOf(PlatformOutline(p.toList()))
        assertEquals("both sections", ends(at(0.0, 3.0), at(150.0, 3.0), at(150.0, 3.0), at(300.0, 3.0)), outlines("2", *station))
        assertEquals("its own section", ends(at(0.0, 3.0), at(150.0, 3.0)), outlines("2a", *station))
        assertTrue("sections nobody can place", outlines("2 A-B", *station).isEmpty())
        assertEquals("signed with other tracks: not its platform", ends(at(-10.0, 2.0), at(90.0, 2.0)), outlines("7", *station))
        assertEquals("no track: everything beside the stop, sections of a track together", 3, outlines(null, *station).size)
        assertTrue("another station's track 1", outlines("1", platform(listOf("1"), 0.0, 200.0, east = 90.0)).isEmpty())
        assertEquals("the edge of the track is more exact", ends(at(0.0, 3.0), at(200.0, 3.0)),
            outlines("1", platform(listOf("1", "2"), -50.0, 250.0), platform(listOf("1"), 0.0, 200.0, edge = true)))
    }

    @Test fun withoutATrackOnlyWhatHoldsForEveryPlatformIsSaid() {
        val ride = leg("REGIONAL_RAIL", at(-900.0), stop)
        val both = outlines(null, platform(listOf("1"), 0.0, 300.0, east = -5.0), platform(listOf("2"), -300.0, 0.0, east = 5.0))
        assertNull("back on one, front on the other", ExitAdvice.part(ride, at(0.0, 20.0), both))
        assertEquals(ExitAdvice.Part.FRONT, ExitAdvice.part(ride, at(310.0), both))
        assertNull("a platform across the line is not this train's",
            ExitAdvice.part(ride, at(60.0), listOf(PlatformOutline(listOf(at(0.0, -100.0), at(0.0, 100.0))))))
        assertNull("a fragment", ExitAdvice.part(ride, at(60.0), listOf(PlatformOutline(listOf(at(0.0), at(30.0))))))
    }

    @Test fun aChangeWithoutStairsAimsAtTheMiddleOfTheNextPlatform() {
        val legs = listOf(leg("REGIONAL_RAIL", at(-900.0), stop, "2"), leg("REGIONAL_RAIL", at(0.0, 10.0), at(900.0, 10.0), fromTrack = "3"))
        fun part(third: StationPlatform?): ExitAdvice.Part? {
            val known = listOfNotNull(platform(listOf("2"), 0.0, 300.0), third)
            return ExitAdvice.forRide(0, legs, corrected = false) { PlatformWalk.outlines(it, known) }?.part
        }
        assertNull("across the platform: every door is as good", part(platform(listOf("3"), 0.0, 300.0, east = 10.0)))
        assertEquals(ExitAdvice.Part.BACK, part(platform(listOf("3"), -50.0, 60.0, east = 10.0)))
        assertNull("where the next train stands is not known", part(null))
    }

    @Test fun outlinesFromOverpass() {
        val p = StationPlatforms.parse("""
            {"elements":[
             {"type":"way","id":1,"bounds":{"minlat":50.0,"minlon":10.0,"maxlat":50.002,"maxlon":10.0002},"tags":{"railway":"platform_edge","ref":"2A"},
              "geometry":[{"lat":50.0,"lon":10.0},{"lat":50.001,"lon":10.0001},{"lat":50.002,"lon":10.0002}]},
             {"type":"relation","id":2,"bounds":{"minlat":50.0,"minlon":10.0,"maxlat":50.004,"maxlon":10.0},"tags":{"railway":"platform"},
              "members":[{"type":"way","ref":3,"role":"outer","geometry":[{"lat":50.0,"lon":10.0},null,{"lat":50.004,"lon":10.0}]}]},
             {"type":"node","id":4,"lat":50.0,"lon":10.0,"tags":{"public_transport":"platform","ref":"5"}},
             {"type":"node","id":5,"lat":50.0,"lon":10.0,"tags":{"public_transport":"platform"}}]}""")
        assertEquals("a point without tracks says nothing", 3, p.size)
        assertEquals("the middle of its bounds, as before", 50.001, p[0].coordinate.lat, 1e-9)
        assertEquals(listOf(LatLon(50.0, 10.0), LatLon(50.002, 10.0002)), p[0].ends)
        assertTrue(p[0].isEdge)
        assertEquals(listOf(LatLon(50.0, 10.0), LatLon(50.004, 10.0)), p[1].ends)
        assertNull(p[2].ends)
        assertNull("edges do not change the way counted at a change (#427)", PlatformWalk.platform("2A", stop, p))
        val query = StationPlatforms.query(stop)
        assertTrue(query, "\"^platform(_edge)?$\"" in query && query.endsWith("out geom;"))
        assertTrue(runCatching { StationPlatforms.parse("""{"elements":[],"remark":"runtime error: Query timed out"}""") }.isFailure)
    }

    @Test fun platformsAreLookedUpWhereAHintNeedsThem() {
        val krems = recorded.first { it.name == "krems" }.legs
        assertEquals("stairs after the train", listOf(krems[0].to.coordinate), StationPlatforms.wanted(krems))
        assertTrue("a metro does without", StationPlatforms.wanted(listOf(leg("SUBWAY", at(-900.0), stop), krems[1])).isEmpty())
        assertTrue("the walk is missing: no hint", StationPlatforms.wanted(krems.take(1)).isEmpty())
        StationPlatforms.store(listOf(platform(listOf("2"), 0.0, 300.0)), at(150.0))
        assertEquals("looked up for another point of the station", 1, StationPlatforms.platformsAround(stop)?.size)
        assertNull(StationPlatforms.platformsAround(at(900.0)))
    }
}

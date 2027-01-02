// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.core.Polyline
import io.github.elija7580.publit.data.LiveMap
import io.github.elija7580.publit.data.ModeFilter
import io.github.elija7580.publit.data.TripSegment
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/**
 * Publit#224: Metrovalencia was drawn as straight lines criss-crossing the city. The feed's shapes run
 * back and forth between far stations (line 5, 500 m between two stops, drawn as a 10 to 24 km zigzag).
 * Fixture: real /map/trips answer (metro and tram), recorded 29 Nov 2026 around Valencia.
 */
class ShapelessLinesTest {
    private val json = Json { ignoreUnknownKeys = true; explicitNulls = false; coerceInputValues = true }
    private val segments: List<TripSegment> = json.decodeFromString(
        ListSerializer(TripSegment.serializer()),
        javaClass.classLoader!!.getResource("map_trips_valencia.json")!!.readText(),
    )

    private fun length(p: List<LatLon>) = p.zipWithNext { a, b -> a.distanceTo(b) }.sum()

    /** LiveMapTests.testTerminusJumpIsNotDrawn. No extra line and no vehicle crossing the city. */
    @Test fun terminusJumpIsNotDrawn() {
        val list = json.decodeFromString(ListSerializer(TripSegment.serializer()),
            java.io.File("../../Tests/Fixtures/map_trips.json").readText())
        val jump = list[0].copy(from = list[2].to.copy(lat = 48.19344, stopId = "far-end"),
            to = list[0].from, polyline = "_xceHwareA`nGeyA")
        assertTrue(LiveMap.isTerminusJump(jump, raw = 2, shaped = true))
        assertFalse(LiveMap.isTerminusJump(jump, raw = 2, shaped = false))
        assertFalse(LiveMap.isTerminusJump(jump, raw = 3, shaped = true))
        assertFalse(LiveMap.isTerminusJump(jump.copy(mode = "LONG_DISTANCE"), raw = 2, shaped = true))
        val original = LiveMap.build(list, ModeFilter(), 5, 2.0)
        for (input in listOf(list + jump, listOf(jump) + list)) {
            val snap = LiveMap.build(input, ModeFilter(), 5, 2.0)
            assertEquals(15, snap.shapes.size)
            assertEquals(original.tracks.sumOf { it.pieces.size }, snap.tracks.sumOf { it.pieces.size })
        }
        assertEquals(1, LiveMap.build(listOf(jump), ModeFilter(), 5, 2.0).shapes.size)
    }

    @Test fun noDrawnPieceWandersFarFromItsStops() {
        val snap = LiveMap.build(segments, ModeFilter(), 5, 2.0)
        assertTrue(snap.shapes.isNotEmpty())
        for (shape in snap.shapes) assertTrue("${shape.id} zigzags across the city", length(shape.points) < 5_000)
    }

    @Test fun brokenShapeFallsBackToTheStraightHop() {
        val s = segments.first { it.from.name == "Marítim" && it.to.name == "Ayora" }
        val raw = Polyline.decode(s.polyline, 5)
        assertTrue(length(raw) > 20_000)
        val way = LiveMap.trackPoints(s, raw)
        assertFalse(way.followsTracks)
        assertEquals(listOf(LatLon(s.from.lat, s.from.lon), LatLon(s.to.lat, s.to.lon)), way.points)
    }

    /** Bus 486 Krems to Mautern (recorded 30 Nov 2026): 2.6 km apart, 7.5 km over the Danube bridge. Kept, not drawn straight. */
    @Test fun roadRoundARiverIsKept() {
        val s = json.decodeFromString(ListSerializer(TripSegment.serializer()),
            javaClass.classLoader!!.getResource("map_trips_krems.json")!!.readText()).first()
        val raw = Polyline.decode(s.polyline, 5)
        assertTrue(length(raw) > LatLon(s.from.lat, s.from.lon).distanceTo(LatLon(s.to.lat, s.to.lon)) * LiveMap.MAX_DETOUR_RATIO)
        val way = LiveMap.trackPoints(s, raw)
        assertTrue(way.followsTracks)
        assertEquals(raw, way.points)
    }

    @Test fun realShapeIsKept() {
        val s = segments.first { it.from.name == "Horta Vella" && it.to.name == "Masies" }
        val raw = Polyline.decode(s.polyline, 5)
        val way = LiveMap.trackPoints(s, raw)
        assertTrue(way.followsTracks)
        assertEquals(raw, way.points)
    }

    @Test fun straightHopIsDrawnOnceForBothDirections() {
        val snap = LiveMap.build(segments, ModeFilter(), 5, 2.0)
        val hop = snap.shapes.filter { "es-Metro-de-Valencia_122" in it.id && "es-Metro-de-Valencia_123" in it.id }
        assertEquals(1, hop.count { it.colorHex == "8884BF" })
        assertEquals(1, hop.count { it.colorHex == "82CEE6" })
    }

    @Test fun vehicleTravelsTheStraightHop() {
        val trip = "20261129_13:00_es-Metro-de-Valencia_4871836"
        val track = LiveMap.build(segments, ModeFilter(), 5, 2.0).tracks.first { it.id == trip }
        val v = track.vehicle(Instant.parse("2026-11-29T12:00:30Z"))!!
        val s = segments.first { it.trips.firstOrNull()?.tripId == trip && it.from.name == "Marítim" }
        val mid = LatLon((s.from.lat + s.to.lat) / 2, (s.from.lon + s.to.lon) / 2)
        assertTrue(v.coordinate.distanceTo(mid) < 50)
    }

    /**
     * EC 202 and EC 144 between Wien Westbahnhof and Wien Meidling (recorded 9 Dec 2026): 2.5 km apart, the tracks
     * run out west via Penzing, 10.5 km. Straightened, they ran north-south through Sechshaus (feedback 2026-12-09).
     */
    @Test fun trainLoopAroundTheCityIsKept() {
        val vienna: List<TripSegment> = json.decodeFromString(
            ListSerializer(TripSegment.serializer()),
            javaClass.classLoader!!.getResource("map_trips_vienna_westbahn.json")!!.readText(),
        )
        assertTrue(vienna.isNotEmpty())
        for (s in vienna) {
            val raw = Polyline.decode(s.polyline, 5)
            assertTrue(length(raw) > 9_000)
            val way = LiveMap.trackPoints(s, raw)
            assertTrue(s.trips.firstOrNull()?.displayName, way.followsTracks)
            assertEquals(raw, way.points)
        }
    }
}

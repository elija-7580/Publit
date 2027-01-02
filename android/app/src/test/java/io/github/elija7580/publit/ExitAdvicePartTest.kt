// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.core.Polyline
import io.github.elija7580.publit.data.EncodedPolyline
import io.github.elija7580.publit.data.ExitAdvice
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.PathGeometry
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.PlatformOutline
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import kotlin.math.cos

/** Front or back of the train along the direction of travel (ExitAdviceTests on iOS), Publit#289. */
class ExitAdvicePartTest {
    /** `metres` from `p` towards `bearing` (flat earth, fine at station scale). */
    private fun offset(p: LatLon, metres: Double, bearing: Double): LatLon {
        val r = Math.toRadians(bearing)
        return LatLon(p.lat + metres * cos(r) / 110_540, p.lon + metres * kotlin.math.sin(r) / (111_320 * cos(Math.toRadians(p.lat))))
    }

    /** Heerenveen, train from Zwolle heading north-west (bearing 320). */
    private val stop = LatLon(52.96078, 5.915515)
    private val heading = 320.0

    private fun ride(path: List<LatLon>) = Leg(mode = "REGIONAL_RAIL",
        from = Place(name = "Zwolle", lat = path.first().lat, lon = path.first().lon), to = Place(name = "Heerenveen", stopId = "hv", lat = stop.lat, lon = stop.lon),
        startTime = Instant.ofEpochSecond(1_800_000_000L), endTime = Instant.ofEpochSecond(1_800_003_600L), routeShortName = "Sprinter",
        headsign = "Leeuwarden", tripId = "t1", legGeometry = EncodedPolyline(Polyline.encode(path, 6), 6, path.size))

    /** Its platform, with the stop point in the middle: the part of a train is only said where the platform is known. */
    private val platform = listOf(PlatformOutline(listOf(offset(stop, 100.0, heading), offset(stop, 100.0, heading + 180))))

    private val approach = listOf(1000.0, 600.0, 300.0, 100.0).map { offset(stop, it, heading + 180) }

    @Test fun aShapeEndingAtTheStop() {
        val r = ride(approach + stop)
        assertEquals(ExitAdvice.Part.FRONT, ExitAdvice.part(r, offset(stop, 60.0, heading), platform))
        assertEquals(ExitAdvice.Part.BACK, ExitAdvice.part(r, offset(stop, 60.0, heading + 180), platform))
    }

    @Test fun aShapeThatRunsOnPastTheStopAndJumpsBack() {
        // As NS shapes from Transitous: on past the platform, then back to the stop's point.
        val path = approach + offset(stop, 15.0, heading + 90) + offset(stop, 90.0, heading) + stop
        val r = ride(path)
        assertEquals(ExitAdvice.Part.FRONT, ExitAdvice.part(r, offset(stop, 60.0, heading), platform))
        assertEquals(ExitAdvice.Part.BACK, ExitAdvice.part(r, offset(stop, 60.0, heading + 180), platform))
        val pass = PathGeometry.firstPass(stop, path)!!
        assertTrue("the first pass, not the jump back", pass < PathGeometry.length(path) - 100)
    }
}

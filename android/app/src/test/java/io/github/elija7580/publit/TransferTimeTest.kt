// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.TransferTime
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.Instant

/** The router's 2 min per change stay out of the live verdict: the real walk counts (iOS `TransferTimeTests`). */
class TransferTimeTest {
    private val t = Instant.parse("2026-12-11T06:30:00Z")
    private val p = Place(name = "Kagran", lat = 48.24, lon = 16.43)
    private fun leg(mode: String, from: Int, to: Int, distance: Double? = null) =
        Leg(mode = mode, from = p, to = p, duration = to - from, startTime = t.plusSeconds(from.toLong()),
            endTime = t.plusSeconds(to.toLong()), scheduledStartTime = t.plusSeconds(from.toLong()),
            scheduledEndTime = t.plusSeconds(to.toLong()), distance = distance)
    private fun route(vararg legs: Leg) =
        Itinerary(id = "t", duration = legs.sumOf { it.duration }, startTime = legs.first().startTime, endTime = legs.last().endTime, legs = legs.toList())

    @Test fun paddedChangeWalkGetsItsRealLength() {
        // U1 arrives, the router keeps 2 min for 56 m, then the 26A.
        val r = route(leg("WALK", 0, 300, 332.0), leg("SUBWAY", 300, 960), leg("WALK", 960, 1080, 56.0),
                      leg("BUS", 1080, 2400), leg("WALK", 2400, 2520, 60.0))
        val n = TransferTime.natural(r)
        assertEquals(60, n.legs[2].duration)
        assertEquals(t.plusSeconds(1020), n.legs[2].endTime)
        assertEquals(300, n.legs[0].duration)
        assertEquals("the walk to the destination stays", 120, n.legs[4].duration)
        assertEquals(r.legs[3].startTime, n.legs[3].startTime)
    }

    @Test fun longerUnknownOrSlowWalksStay() {
        assertEquals(120, TransferTime.natural(route(leg("SUBWAY", 0, 600), leg("WALK", 600, 720, 150.0), leg("BUS", 720, 1200))).legs[1].duration)
        assertEquals(120, TransferTime.natural(route(leg("SUBWAY", 0, 600), leg("WALK", 600, 720), leg("BUS", 720, 1200))).legs[1].duration)
        assertEquals(120, TransferTime.natural(route(leg("SUBWAY", 0, 600), leg("WALK", 600, 720, 56.0), leg("BUS", 720, 1200)), 0.8).legs[1].duration)
    }
}

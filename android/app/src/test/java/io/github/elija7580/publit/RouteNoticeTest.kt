// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.*
import java.time.Instant
import org.junit.Assert.*
import org.junit.Test

class RouteNoticeTest {
    private fun leg(mode: String, a: String, b: String, start: Int, end: Int, schedule: Int = end): Leg {
        fun at(m: Int) = Instant.ofEpochSecond(1_791_360_000L + m * 60L)
        fun stop(name: String) = Place(name, lat = 48.0, lon = 11.0)
        return Leg(mode, stop(a), stop(b), (end - start) * 60, at(start), at(end), at(start), at(schedule), true)
    }
    private fun notice(vararg legs: Leg) = RouteNotice.first(Itinerary("t", 0, legs.first().startTime,
        legs.last().endTime, legs = legs.toList()))

    @Test fun transferRiskFromCoreTests() {
        assertNull(notice(leg("SUBWAY","A","B",0,8), leg("WALK","B","B",8,10), leg("BUS","B","C",14,30)))
        val n = notice(leg("SUBWAY","A","Nordfriedhof",0,10,8), leg("WALK","Nordfriedhof","Nordfriedhof",10,12),
            leg("BUS","Nordfriedhof","C",13,30))!!
        assertEquals(RouteNotice("Nordfriedhof", 1), n)
        assertFalse(n.missed)
        assertTrue(notice(leg("SUBWAY","A","B",0,10,6), leg("WALK","B","B",10,14), leg("BUS","B","C",12,30))!!.missed)
        assertNull(notice(leg("WALK","Home","A",0,3), leg("SUBURBAN","A","Airport",5,45)))
    }

    @Test fun arrivalDayFromTripOrderTests() {
        val t = Instant.ofEpochSecond(1_793_739_600)
        fun days(m: Int, zone: String = "Europe/Vienna") =
            RouteNotice.days(Itinerary("x", 0, t, t.plusSeconds(m * 60L), legs = emptyList()), zone)
        assertEquals(0L, days(110))
        assertEquals(1L, days(130))
        assertEquals(3L, days(50 * 60))
        assertEquals(0L, days(130, "UTC"))
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.Reroute
import io.github.elija7580.publit.data.SmartRouting
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** Proactive rerouting (#446, iOS RerouteTests): why to look, where from, which way, and the cooldown. */
class RerouteTest {
    private val t0 = Instant.ofEpochSecond(1_797_000_000)
    private fun at(min: Double): Instant = t0.plusSeconds((min * 60).toLong())

    private fun p(name: String, id: String, lat: Double, arr: Double? = null, late: Double = 0.0) =
        Place(name = name, stopId = id, lat = lat, lon = 16.3, arrival = arr?.let { at(it + late) }, scheduledArrival = arr?.let { at(it) })

    private val a = p("A", "a", 48.20); private val b = p("B", "b", 48.21); private val m = p("M", "m", 48.215); private val z = p("Z", "z", 48.30)

    private fun ride(line: String, trip: String, from: Place, to: Place, dep: Double, arr: Double, late: Double = 0.0,
                     stops: List<Place> = emptyList(), cancelled: Boolean = false) =
        Leg(mode = "SUBWAY", from = from, to = to, startTime = at(dep + late), endTime = at(arr + late), scheduledStartTime = at(dep),
            scheduledEndTime = at(arr), realTime = true, routeShortName = line, tripId = trip, cancelled = cancelled, intermediateStops = stops)

    private fun trip(id: String, vararg legs: Leg) =
        Itinerary(id = id, duration = 0, startTime = legs.first().startTime, endTime = legs.last().endTime, transfers = legs.size - 1, legs = legs.toList())

    @Test fun lateTripIsAReasonAndOnTimeIsNot() {
        assertNull(Reroute.reason(trip("1", ride("U1", "t1", a, z, 0.0, 30.0)), emptyList(), at(5.0)))
        val late = trip("2", ride("U1", "t1", a, z, 0.0, 30.0, late = 7.0))
        assertEquals(Reroute.Reason.Late(7), Reroute.reason(late, emptyList(), at(5.0))?.first)
        assertNull("arrived", Reroute.reason(late, emptyList(), at(40.0)))
        val gone = trip("3", ride("U1", "t1", a, z, 10.0, 30.0, cancelled = true))
        assertEquals(Reroute.Reason.Cancelled("A"), Reroute.reason(gone, emptyList(), at(0.0))?.first)
    }

    @Test fun shakyChangeSearchesFromTheChangeStopAndStopsBefore() {
        val feeder = ride("U1", "t1", a, b, 0.0, 20.0, late = 4.0,
            stops = listOf(p("M1", "m1", 48.205, 8.0, 4.0), p("M2", "m2", 48.207, 12.0, 4.0), p("M3", "m3", 48.209, 16.0, 4.0)))
        val next = ride("S2", "t2", b, z, 22.0, 40.0)
        val change = SmartRouting.Change("B", feeder, next, 1, 60, -3.0, 0.2)
        val it = trip("1", feeder, next)
        assertEquals(Reroute.Reason.AtRisk("B"), Reroute.reason(it, listOf(change), at(5.0))?.first)
        val origins = Reroute.origins(it, change, null, at(5.0))
        assertEquals("B", origins.first().name)
        assertEquals("live arrival plus the way to another platform", at(26.0), origins.first().time)
        assertEquals(listOf("M1", "M2"), origins.filter { o -> o.getOff }.map { o -> o.name })
    }

    @Test fun pickTakesTheEarliestWayThatIsNotTheFailingRide() {
        val planned = ride("S2", "t2", b, z, 22.0, 40.0)
        val current = trip("cur", ride("U1", "t1", a, b, 0.0, 20.0), planned)
        val atB = Reroute.Origin("B", 48.21, 16.3, "b", at(22.0))
        val atM = Reroute.Origin("M", 48.215, 16.3, "m", at(12.0), getOff = true)
        val same = trip("x", ride("S2", "t2", b, z, 22.0, 40.0))
        val slow = trip("y", ride("S3", "t3", b, z, 25.0, 50.0))
        val viaM = trip("w", ride("17", "t4", m, z, 14.0, 44.0))
        val gone = trip("v", ride("S4", "t5", b, z, 23.0, 35.0, cancelled = true))
        val p = Reroute.pick(listOf(atB to listOf(same, slow, gone), atM to listOf(viaM)), current, Reroute.Reason.AtRisk("B"), planned, at(5.0))
        assertEquals("w", p?.second?.id)
        assertTrue(p?.first?.getOff == true)

        val lateCurrent = trip("cur2", ride("U1", "t1", a, z, 0.0, 30.0, late = 8.0))
        val saves2 = trip("s2", ride("U2", "t6", b, z, 10.0, 36.0))
        val saves5 = trip("s5", ride("U2", "t6", b, z, 10.0, 33.0))
        val early = atB.copy(time = at(8.0))
        assertNull(Reroute.pick(listOf(early to listOf(saves2)), lateCurrent, Reroute.Reason.Late(8), null, at(5.0)))
        assertEquals("s5", Reroute.pick(listOf(early to listOf(saves2, saves5)), lateCurrent, Reroute.Reason.Late(8), null, at(5.0))?.second?.id)
    }

    @Test fun cooldown() {
        assertTrue(Reroute.shouldOffer(at(40.0), "k", null, at(0.0)))
        val m = Reroute.Memory(at(40.0).epochSecond, at(0.0).epochSecond, "k")
        assertFalse("the same way never twice", Reroute.shouldOffer(at(40.0), "k", m, at(20.0)))
        assertFalse("a bit better, too soon", Reroute.shouldOffer(at(38.0), "k2", m, at(5.0)))
        assertTrue("clearly better", Reroute.shouldOffer(at(34.0), "k2", m, at(5.0)))
        assertTrue("after 10 minutes", Reroute.shouldOffer(at(41.0), "k2", m, at(11.0)))
        val d = m.copy(dismissedAt = at(1.0).epochSecond)
        assertFalse("quiet after Keep my trip", Reroute.shouldOffer(at(30.0), "k2", d, at(10.0)))
        assertFalse("then only clearly better", Reroute.shouldOffer(at(38.0), "k2", d, at(20.0)))
        assertTrue(Reroute.shouldOffer(at(34.0), "k2", d, at(20.0)))
    }
}

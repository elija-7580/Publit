// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.RouteBuilder
import io.github.elija7580.publit.data.RoutePart
import io.github.elija7580.publit.data.SectionPlan
import io.github.elija7580.publit.data.SharedRoute
import io.github.elija7580.publit.data.SkipRide
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** Same cases as iOS RouteBuilderTests (#142, #143): stops on a line, 0.01° (about 1.1 km) apart. */
class RouteBuilderTest {
    private val t0 = Instant.ofEpochSecond(1_791_360_000)
    private fun time(m: Int) = t0.plusSeconds(m * 60L)
    private fun place(n: Int) = Place(name = "S$n", stopId = "s$n", lat = 48 + n * 0.01, lon = 16.0)
    private fun leg(mode: String, from: Int, to: Int, start: Int, end: Int, trip: String? = null, delay: Int = 0) =
        Leg(mode = mode, from = place(from), to = place(to), duration = (end - start) * 60,
            startTime = time(start + delay), endTime = time(end + delay), realTime = delay != 0,
            scheduledStartTime = time(start), scheduledEndTime = time(end),
            tripId = if (mode == "WALK") null else trip ?: "$mode-$from-$start")
    private fun route(id: String, legs: List<Leg>) =
        Itinerary(id = id, duration = (legs.last().endTime.epochSecond - legs.first().startTime.epochSecond).toInt(),
            startTime = legs.first().startTime, endTime = legs.last().endTime, legs = legs)

    /** Walk to S1, bus to S2, tram to S3, walk to S4. */
    private val planned = route("A", listOf(leg("WALK", 0, 1, 0, 5), leg("BUS", 1, 2, 6, 16), leg("TRAM", 2, 3, 20, 30), leg("WALK", 3, 4, 30, 34)))

    private val subway = route("B", listOf(leg("SUBWAY", 2, 4, 25, 33)))
    private val built = RouteBuilder.splice(planned, 2, subway)!!

    @Test fun theSameVehicleRunningOnIsNoChange() {
        val x = route("X", listOf(leg("BUS", 0, 1, 0, 10), leg("TRAM", 1, 3, 12, 40)))
        val b = route("B", listOf(leg("RAIL", 1, 2, 15, 30), leg("RAIL", 2, 3, 30, 50).copy(interlineWithPreviousLeg = true)))
        assertEquals(1, RouteBuilder.splice(x, 1, b)!!.transfers)
    }

    @Test fun keptLegsAndANewRestBecomeOneRoute() {
        assertEquals(listOf("WALK", "BUS", "SUBWAY"), built.legs.map { it.mode })
        assertEquals(time(0), built.startTime)
        assertEquals(time(33), built.endTime)
        assertEquals(33 * 60, built.duration)
        assertEquals(1, built.transfers)
        assertEquals(listOf(RoutePart("A", 0, 2), RoutePart("B", 0, 1)), built.builtFrom)
        assertNotEquals(planned.id, built.id)
        assertNull(RouteBuilder.firstBrokenLeg(built))
        assertNull(planned.builtFrom)
        assertNull(RouteBuilder.splice(planned, 2, route("E", listOf(leg("SUBWAY", 2, 4, 15, 23)))))
        assertNull(RouteBuilder.splice(planned, 2, route("F", listOf(leg("SUBWAY", 3, 4, 25, 30)))))
    }

    @Test fun cuttingAtTheFirstLegTakesTheWholeNewRoute() {
        val b = route("B", listOf(leg("WALK", 0, 1, 10, 15), leg("BUS", 1, 4, 16, 40)))
        val replaced = RouteBuilder.splice(planned, 0, b)!!
        assertEquals(2, replaced.legs.size)
        assertEquals(time(10), replaced.startTime)
        assertEquals(0, replaced.transfers)
        assertEquals(listOf(RoutePart("B", 0, 2)), replaced.builtFrom)
    }

    @Test fun aBuiltRouteCanBeCutAgain() {
        val b = route("B", listOf(leg("SUBWAY", 2, 3, 25, 29), leg("BUS", 3, 4, 32, 36)))
        val once = RouteBuilder.splice(planned, 2, b)!!
        val c = route("C", listOf(leg("WALK", 3, 4, 29, 40)))
        val twice = RouteBuilder.splice(once, 3, c)!!
        assertEquals(listOf("WALK", "BUS", "SUBWAY", "WALK"), twice.legs.map { it.mode })
        assertEquals(1, twice.transfers)
        assertEquals(listOf(RoutePart("A", 0, 2), RoutePart("B", 0, 1), RoutePart("C", 0, 1)), twice.builtFrom)
        assertEquals(listOf("A", "B"), RouteBuilder.refreshIds(twice))
    }

    @Test fun refreshSurvivesNewTripIdsAfterATimetableUpdate() {
        val walk = leg("WALK", 0, 1, 1, 5).copy(from = Place(name = "START", lat = 48.0, lon = 16.0))
        val newA = route("A2", listOf(walk, leg("BUS", 1, 2, 6, 16, "new-bus", delay = 2),
            leg("TRAM", 2, 3, 20, 30, "new-tram"), leg("WALK", 3, 4, 30, 34)))
        val newB = route("B2", listOf(leg("SUBWAY", 2, 4, 25, 33, "new-subway")))
        val fresh = RouteBuilder.refreshed(built, mapOf("A" to newA, "B" to newB))!!
        assertEquals(built.id, fresh.id)
        assertEquals(listOf("new-bus", "new-subway"), fresh.legs.mapNotNull { it.tripId })
        assertEquals(time(18), fresh.legs[1].endTime)
        assertNotNull(RouteBuilder.refreshed(fresh, mapOf("A2" to newA, "B2" to newB)))
        val later = route("B3", listOf(leg("SUBWAY", 2, 4, 30, 38, "later")))
        assertNull(RouteBuilder.refreshed(built, mapOf("A" to newA, "B" to later)))
        val other = route("B4", listOf(leg("BUS", 2, 4, 25, 33, "bus")))
        assertNull(RouteBuilder.refreshed(built, mapOf("A" to newA, "B" to other)))
    }

    private fun lateBus(id: String, delay: Int) = route(id, planned.legs.map {
        if (it.mode == "BUS") leg("BUS", 1, 2, 6, 16, delay = delay) else it
    })

    @Test fun liveTimesAreRefreshedPartByPart() {
        val sameB = subway.copy(id = "B2")
        val fresh = RouteBuilder.refreshed(built, mapOf("A" to lateBus("A2", 4), "B" to sameB))!!
        assertEquals(time(20), fresh.legs[1].endTime)
        assertEquals(time(33), fresh.endTime)
        assertEquals(listOf("A2", "B2"), fresh.builtFrom?.map { it.itineraryId })
        assertEquals(built.id, fresh.id)
        assertNull(RouteBuilder.firstBrokenLeg(fresh))
        val broken = RouteBuilder.refreshed(built, mapOf("A" to lateBus("A3", 10), "B" to sameB))!!
        assertEquals(2, RouteBuilder.firstBrokenLeg(broken))
    }

    @Test fun aRefreshWithAMissingOrDifferentPartKeepsWhatThereIs() {
        assertNull(RouteBuilder.refreshed(built, mapOf("A" to planned)))
        val other = route("B9", listOf(leg("SUBWAY", 2, 4, 35, 43)))
        assertNull(RouteBuilder.refreshed(built, mapOf("A" to planned, "B" to other)))
        val short = route("A9", listOf(planned.legs.first()))
        assertNull(RouteBuilder.refreshed(built, mapOf("A" to short, "B" to subway)))
        assertNull(RouteBuilder.refreshed(planned, mapOf("A" to planned)))
    }

    @Test fun aBuiltRouteSurvivesSavingAndOldRoutesLoadWithoutParts() {
        fun roundTrip(route: Itinerary): Itinerary {
            val codec = Itinerary.serializer()
            return Json.decodeFromString(codec, Json.encodeToString(codec, route))
        }
        val back = roundTrip(built)
        assertEquals(built.builtFrom, back.builtFrom)
        assertEquals(3, back.legs.size)
        val old = roundTrip(planned)
        assertNull(old.builtFrom)
        assertEquals(4, old.legs.size)
    }

    @Test fun aBuiltRouteIsRefreshedThroughEachOfItsParts() = runBlocking {
        assertEquals(listOf("A", "B"), RouteBuilder.refreshIds(built))
        assertEquals(listOf("A"), RouteBuilder.refreshIds(planned))
        val replies = mapOf("A" to lateBus("A'", 2), "B" to subway)
        val fresh = RouteBuilder.refresh(built) { replies.getValue(it) }
        assertEquals(time(18), fresh.legs[1].endTime)
        assertEquals(listOf("WALK", "BUS", "SUBWAY"), fresh.legs.map { it.mode })
        assertEquals(listOf("A'", "B"), fresh.builtFrom?.map { it.itineraryId })
        assertEquals("A'", RouteBuilder.refresh(planned) { replies.getValue(it) }.id)
    }

    @Test fun repeatedSourceLoadedOnceAndLegacyIdsNeverSent() = runBlocking {
        val requests = mutableListOf<String>()
        val repeated = planned.copy(id = "built|old", builtFrom = listOf(RoutePart("A", 0, 2), RoutePart("A", 2, 2)))
        assertEquals(planned.legs, RouteBuilder.refresh(repeated) { requests += it; planned }.legs)
        val old = repeated.copy(builtFrom = null)
        assertNull(runCatching { RouteBuilder.refresh(old) { requests += it; planned } }.getOrNull())
        assertEquals(listOf("A"), requests)
    }

    @Test fun aBuiltRouteTravelsInALinkAndIsPutTogetherAgain() = runBlocking {
        val link = SharedRoute.of(built, "Home", "Work")
        assertNull(link.itineraryId)
        assertEquals(built.builtFrom, link.parts)
        val read = SharedRoute.parse(link.query)!!
        assertEquals(built.builtFrom, read.parts)
        assertEquals("Home", read.fromName)
        val parts = read.parts!!
        val replies = mapOf("A" to planned, "B" to subway)
        val again = read.open(replies::getValue) { error("Live parts need no new search") }!!
        assertEquals(built.routeKey, again.routeKey)
        assertEquals(built.endTime, again.endTime)
        assertNull(RouteBuilder.assemble(parts, mapOf("A" to planned)))
        val plain = SharedRoute.of(planned, "Home", "Work")
        assertNull(plain.parts)
        assertFalse(plain.query.contains("p0="))
        assertTrue(link.query.contains("f=Home") && link.query.contains("t=Work") && link.query.contains("&d="))
    }

    @Test fun aBuiltRouteWithAPartOnTheStreetSharesTheSearchOnly() {
        val drive = route("", listOf(leg("WALK", 0, 2, 0, 20)))
        val link = SharedRoute.of(SectionPlan.chain(listOf(drive, subway))!!, "", "")
        assertNull(link.parts)
        assertNull(link.itineraryId)
    }

    @Test fun aBrokenPartInALinkIsIgnored() {
        val read = SharedRoute.parse("f=A&fl=48.0,16.0&t=B&tl=48.1,16.0&d=1791360000&p0=sA~x~2")!!
        assertNull(read.parts)
    }

    @Test fun missingPartFallsBackToOneSearchAtTheSharedDeparture() = runBlocking {
        val link = SharedRoute.of(built, "Home", "Work")
        val searches = mutableListOf<Instant>()
        val result = link.open({ error("expired part") }) {
            searches += it
            listOf(planned)
        }
        assertEquals(listOf(time(-5)), searches)
        assertEquals(planned, result)
    }

    @Test fun theChangeMovesToAnotherStopOfTheRide() {
        val sameRide = route("Y", listOf(leg("BUS", 1, 3, 6, 20, "BUS-1-6")))
        val other = route("X", listOf(leg("TRAM", 1, 3, 7, 19)))
        val way = RouteBuilder.wayToChange(planned, 1, "BUS-1-6", listOf(other, sameRide))!!
        assertEquals("Y", way.id)
        assertEquals("X", RouteBuilder.wayToChange(planned, 1, "gone", listOf(sameRide, other))?.id)
        val built = RouteBuilder.changeAt(planned, 1, way, route("Z", listOf(leg("WALK", 3, 4, 21, 25))))!!
        assertEquals(listOf("WALK", "BUS", "WALK"), built.legs.map { it.mode })
        assertEquals("S3", built.legs[1].to.name)
        assertEquals(time(25), built.endTime)
        assertEquals(listOf(RoutePart("A", 0, 1), RoutePart("Y", 0, 1), RoutePart("Z", 0, 1)), built.builtFrom)
        assertNull(RouteBuilder.changeAt(planned, 1, way, route("E", listOf(leg("WALK", 3, 4, 18, 22)))))
        val late = route("L", listOf(leg("WALK", 3, 4, 22, 26)))
        assertEquals(1, RouteBuilder.choices(planned, 1, way, listOf(late, late)).size)
        assertNull(RouteBuilder.wayToChange(planned, 1, null, listOf(route("T", listOf(leg("BUS", 1, 3, 2, 12))))))
    }

    /** Publit#324 (iOS `testSkippingARideTakesTheNextOneFromItsStop`): skip the bus, take the next one. */
    @Test fun skippingARideTakesTheNextOneFromItsStop() {
        val cut = SkipRide.restart(planned, 1)!!
        assertEquals("S1", cut.from.name)
        assertEquals("S4", cut.to.name)
        assertEquals(time(7), cut.earliest)
        assertNull(SkipRide.restart(planned, 0))
        val sameBus = route("B0", listOf(leg("BUS", 1, 4, 6, 30, "BUS-1-6")))
        val nextBus = route("B1", listOf(leg("BUS", 1, 2, 16, 26), leg("TRAM", 2, 3, 30, 40), leg("WALK", 3, 4, 40, 44)))
        val subway = route("B2", listOf(leg("SUBWAY", 1, 4, 20, 38)))
        val next = SkipRide.next(planned, 1, listOf(sameBus, nextBus, subway))!!
        assertEquals(listOf("WALK", "SUBWAY"), next.legs.map { it.mode })
        assertNull(SkipRide.next(planned, 1, listOf(sameBus)))
    }

    @Test fun theStopsToGetOffAreThoseAfterBoarding() {
        val ride = leg("BUS", 1, 3, 6, 20)
        assertEquals(listOf("S3"), RouteBuilder.exitStops(ride, null).map { it.name })
        val trip = leg("BUS", 0, 5, 0, 30).copy(intermediateStops = listOf(place(1), place(2), place(3), place(4)))
        assertEquals(listOf("S2", "S3", "S4", "S5"), RouteBuilder.exitStops(ride, trip).map { it.name })
        assertNotNull(RouteBuilder.restart(planned, 0))
    }
}

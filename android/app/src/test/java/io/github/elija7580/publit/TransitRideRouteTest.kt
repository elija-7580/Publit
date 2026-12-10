// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.Aboard
import io.github.elija7580.publit.data.ApiAnswer
import io.github.elija7580.publit.data.ApiException
import io.github.elija7580.publit.data.GraphTransport
import io.github.elija7580.publit.data.TransitousClient
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.IOException
import java.time.Instant

/** The planned-ride and live-vehicle routes of the map, through the client with a fake transport (no network). */
class TransitRideRouteTest {
    private val now = Instant.parse("2026-12-07T10:02:00Z")
    private val rideId = "20261207_09:05_bus_12:trip-1"

    /** Answers by path; records each call. An unknown path fails the way a lost connection does. */
    private class RecordingTransport(private val answers: Map<String, String>) : GraphTransport {
        val gets = mutableListOf<Pair<String, List<Pair<String, String>>>>()

        override suspend fun get(path: String, query: List<Pair<String, String>>): ApiAnswer {
            gets += path to query
            val body = answers[path] ?: throw IOException("unexpected $path")
            return ApiAnswer(body.toByteArray(), emptyMap())
        }

        override suspend fun post(path: String, json: String): ApiAnswer = throw IOException("not used here")
    }

    private val stations = mapOf(
        "stations/7" to """{"id":7,"globalId":"gt-st-a","name":"A","latitude":45.8,"longitude":15.97}""",
        "stations/8" to """{"id":8,"globalId":"gt-st-b","name":"B","latitude":45.81,"longitude":15.98}""",
    )

    private val ride = """{"found":true,"routeShortName":"5","routeType":"Bus","hasRealtime":true,"timeZone":"Europe/Zagreb","stops":[
        {"stationId":7,"name":"A","scheduledDepartureUtc":"2026-12-07T10:00:00Z","delaySeconds":60},
        {"stationId":8,"name":"B","scheduledArrivalUtc":"2026-12-07T10:05:00Z","estimatedArrivalUtc":"2026-12-07T10:07:00Z"}]}"""

    private fun message(block: suspend () -> Unit): String = runBlocking {
        try {
            block()
            fail("expected an ApiException")
            ""
        } catch (e: ApiException) {
            e.message.orEmpty()
        }
    }

    @Test fun plannedLegIsReadFromTheRideRouteWithItsStopsPlaced() = runBlocking {
        val transport = RecordingTransport(stations + ("realtime/rides" to ride))
        val trip = TransitousClient(transport = transport).trip(rideId)
        assertEquals(listOf("realtime/rides" to listOf("tripId" to rideId, "aiacts" to "1")), transport.gets.filter { it.first == "realtime/rides" })
        val leg = trip.legs.single()
        assertEquals(rideId, leg.tripId)
        assertEquals("7", leg.from.stopId)
        assertEquals("8", leg.to.stopId)
        assertEquals(Instant.parse("2026-12-07T10:01:00Z"), leg.startTime)
        assertEquals(Instant.parse("2026-12-07T10:07:00Z"), leg.endTime)
    }

    @Test fun rideNoLongerInTheTimetableSaysSoInsteadOfShowingNoStops() {
        val transport = RecordingTransport(mapOf("realtime/rides" to """{"found":false,"reason":"TripNotInTimetable","stops":[]}"""))
        assertEquals(L10n.t("The timetable changed. Plan this trip again."), message { TransitousClient(transport = transport).trip(rideId) })
    }

    @Test fun oldTransitousIdIsRefusedWithoutAnyCall() {
        val transport = RecordingTransport(emptyMap())
        val text = message { TransitousClient(transport = transport).trip("trip-1") }
        assertEquals(L10n.t("This ride can't be followed by its old id. Start it again."), text)
        assertTrue(transport.gets.isEmpty())
    }

    @Test fun liveVehicleTripStillUsesItsVehicleRoute() = runBlocking {
        val transport = RecordingTransport(stations + ("realtime/vehicles/feed/v1/trip" to ride))
        val trip = TransitousClient(transport = transport).trip("veh:feed:v1")
        assertEquals("veh:feed:v1", trip.legs.single().tripId)
        assertEquals("realtime/vehicles/feed/v1/trip", transport.gets.first().first)
    }

    @Test fun mapTripsAsksTheBoxRoundedAsTheMapRoundsIt() = runBlocking {
        val vehicles = """[
            {"vehicleId":"v1","feedId":"feed","routeShortName":"5","routeType":"Bus","delaySeconds":90,"isRealtime":true,
             "latitude":45.81,"longitude":15.98},
            {"vehicleId":"v2","latitude":45.8,"longitude":15.9}]"""
        val transport = RecordingTransport(mapOf("realtime/vehicles" to vehicles))
        val start = now.minusSeconds(180)
        val tracks = TransitousClient(transport = transport)
            .mapTrips(LatLon(45.8012, 15.9749), LatLon(45.8149, 15.9951), start, now.plusSeconds(300))
        assertEquals(
            listOf("minLat" to "45.8", "minLon" to "15.97", "maxLat" to "45.81", "maxLon" to "16"),
            transport.gets.single().second,
        )
        assertEquals(listOf("veh:feed:v1"), tracks.map { it.id })
        val candidates = Aboard.candidates(tracks, LatLon(45.81, 15.98), now)
        assertEquals(listOf("veh:feed:v1"), candidates.map { it.id })
    }
}

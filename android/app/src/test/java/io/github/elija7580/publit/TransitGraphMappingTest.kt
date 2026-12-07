package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.DepartureDto
import io.github.elija7580.publit.data.JourneyStatusResponseDto
import io.github.elija7580.publit.data.PlanRequestDto
import io.github.elija7580.publit.data.RouteOptions
import io.github.elija7580.publit.data.SearchRowDto
import io.github.elija7580.publit.data.StationRef
import io.github.elija7580.publit.data.TransitGraphMapping
import io.github.elija7580.publit.data.VehicleTripDto
import io.github.elija7580.publit.data.apiJson
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** Request building and answer mapping, against small fixtures shaped like TransitGraphAPI's answers. */
class TransitGraphMappingTest {
    /** Two routes: the first is readable, the second has a leg with no start time and is dropped (the answer is then partial). */
    private val planJson = """
        [{"durationSeconds":900,"startTime":"2026-12-07T09:00:00Z","endTime":"2026-12-07T09:15:00Z","legs":[
          {"mode":"WALK","startTime":"2026-12-07T09:00:00Z","endTime":"2026-12-07T09:05:00Z","distanceMeters":350,"isTransit":false,
           "from":{"name":"Start","lat":45.8,"lon":15.97},
           "to":{"name":"Stop","lat":45.81,"lon":15.98,"stopId":"moti-1","stationGlobalId":"gt-st-zagreb-1"},
           "fromTimeZone":"Europe/Zagreb","toTimeZone":"Europe/Zagreb","alerts":[]},
          {"mode":"BUS","startTime":"2026-12-07T09:05:00Z","endTime":"2026-12-07T09:15:00Z","routeShortName":"5","isTransit":true,
           "from":{"name":"Stop","lat":45.81,"lon":15.98,"stopId":"moti-1","stationGlobalId":"gt-st-zagreb-1"},
           "to":{"name":"End","lat":45.82,"lon":16.0,"stopId":"moti-2"},
           "operatorGlobalId":"gt-ag-zet","tripGtfsId":"trip-1","realtimeState":true,"geometry":"abc","isCancelled":false,
           "fromTimeZone":"Europe/Zagreb","toTimeZone":"Europe/Zagreb",
           "alerts":[{"header":"Detour","description":"Road works","noticeUrl":"https://example.test/notice"}]}]},
         {"durationSeconds":60,"startTime":"2026-12-07T09:00:00Z","endTime":"2026-12-07T09:01:00Z","legs":[
          {"mode":"BUS","startTime":null,"endTime":"2026-12-07T09:01:00Z","isTransit":true,
           "from":{"name":"A","lat":1.0,"lon":1.0},"to":{"name":"B","lat":1.0,"lon":2.0}}]}]
    """.trimIndent()

    @Test fun planAnswerMapsLegsAndMarksADroppedRouteAsPartial() {
        val res = TransitGraphMapping.planAnswer(planJson, mapOf("x-plan-truncated" to "5"))
        assertEquals(1, res.itineraries.size)
        assertTrue(res.partial)
        assertEquals("5", res.truncated)
        val itinerary = res.itineraries.single()
        assertEquals(0, itinerary.transfers)
        val bus = itinerary.legs[1]
        assertEquals("BUS", bus.mode)
        assertEquals(600, bus.duration)
        assertEquals("gt-ag-zet", bus.operatorGlobalId)
        assertEquals("trip-1", bus.tripId)
        assertEquals("Europe/Zagreb", bus.from.tz)
        assertEquals("moti-1", bus.from.stopId)
        assertEquals("gt-st-zagreb-1", bus.from.globalId)
        assertEquals(5, bus.legGeometry!!.precision)
        assertEquals("Detour", bus.alerts!!.single().headerText)
        assertTrue(bus.realTime)
    }

    @Test fun planRequestSendsAnOffsetInstantAndNoSharingUnlessChosen() {
        val req = TransitGraphMapping.planRequest(
            LatLon(45.8, 15.97), LatLon(45.82, 16.0), Instant.parse("2026-12-07T09:00:00Z"), false, RouteOptions(),
        )
        val json = apiJson.encodeToString(PlanRequestDto.serializer(), req)
        assertTrue(json.contains("\"departAt\":\"2026-12-07T09:00:00Z\""))
        assertTrue(json.contains("\"includeSharedMobility\":false"))
        assertTrue(json.contains("\"arriveBy\":false"))
    }

    @Test fun boardRowsAskTheStationByItsNumberAndCarryItsZone() {
        val station = StationRef(7, "gt-st-zagreb-1", "Glavni kolodvor", 45.8, 15.97)
        val row = DepartureDto(
            tripId = "t1",
            routeName = "5",
            direction = "Centar",
            scheduledDepartureUtc = "2026-12-07T10:00:00Z",
            estimatedDeparture = "2026-12-07T10:02:00Z",
            routeType = "Bus",
        )
        val stopTime = TransitGraphMapping.stopTime(row, station, "Europe/Zagreb")!!
        assertEquals("7", stopTime.place.stopId)
        assertEquals("gt-st-zagreb-1", stopTime.place.globalId)
        assertEquals("Europe/Zagreb", stopTime.place.tz)
        assertEquals("BUS", stopTime.mode)
        assertTrue(stopTime.realTime)
        assertEquals(2, stopTime.delayMinutes)
    }

    @Test fun boardRowWithoutScheduledTimeIsDropped() {
        val station = StationRef(7, "gt-st-zagreb-1", "Glavni kolodvor", 45.8, 15.97)
        assertNull(TransitGraphMapping.stopTime(DepartureDto(tripId = "t2"), station, null))
    }

    @Test fun instantWithoutOffsetIsReadAsUtcAndGarbageIsNull() {
        assertEquals(Instant.parse("2026-12-07T10:00:00Z"), TransitGraphMapping.instant("2026-12-07T10:00:00"))
        assertEquals(Instant.parse("2026-12-07T09:00:00Z"), TransitGraphMapping.instant("2026-12-07T10:00:00+01:00"))
        assertNull(TransitGraphMapping.instant("not a time"))
    }

    @Test fun refreshAsksOnlyLegsWithAnOperatorAndTakesEstimatedTimes() {
        val itinerary = TransitGraphMapping.planAnswer(planJson, emptyMap()).itineraries.single()
        val (request, indices) = TransitGraphMapping.journeyStatusRequest(itinerary)
        assertEquals(listOf(1), indices)
        assertEquals("gt-ag-zet", request.legs.single().operatorGlobalId)
        val status = apiJson.decodeFromString(
            JourneyStatusResponseDto.serializer(),
            """{"legs":[{"tripStatusKnown":true,"cancelled":false,"estimatedDepartureUtc":"2026-12-07T09:08:00Z","delayMeasured":true}]}""",
        )
        val updated = TransitGraphMapping.applyJourneyStatus(itinerary, indices, status)
        assertEquals(Instant.parse("2026-12-07T09:08:00Z"), updated.legs[1].startTime)
        assertEquals(Instant.parse("2026-12-07T09:15:00Z"), updated.legs[1].endTime)
        assertEquals(Instant.parse("2026-12-07T09:08:00Z"), updated.legs[1].from.departure)
        assertTrue(updated.legs[1].realTime)
    }

    @Test fun searchRowOfAStationIsAStopWithItsPermanentId() {
        val row = apiJson.decodeFromString(
            SearchRowDto.serializer(),
            """{"kind":"station","title":"Glavni kolodvor","area":"Zagreb","countryCode":"HR","lat":45.8,"lon":15.97,
               "station":{"members":[{"id":7,"globalId":"gt-st-zagreb-1","lat":45.8,"lon":15.97}]}}""",
        )
        val match = TransitGraphMapping.geocodeMatch(row)!!
        assertTrue(match.isStop)
        assertEquals("gt-st-zagreb-1", match.id)
        assertEquals("Zagreb", match.areas.single().name)
        assertEquals(7, TransitGraphMapping.searchStations(row).single().id)
    }

    @Test fun vehicleTripIsOneRideWhenEveryStopIsPlaced() {
        val dto = apiJson.decodeFromString(
            VehicleTripDto.serializer(),
            """{"found":true,"routeShortName":"5","routeType":"Bus","hasRealtime":true,"timeZone":"Europe/Zagreb","stops":[
               {"stationId":7,"name":"A","scheduledDepartureUtc":"2026-12-07T10:00:00Z","delaySeconds":60},
               {"stationId":8,"name":"B","scheduledArrivalUtc":"2026-12-07T10:05:00Z","estimatedArrivalUtc":"2026-12-07T10:07:00Z"}]}""",
        )
        val known = mapOf("7" to StationRef(7, "gt-st-a", "A", 45.8, 15.97), "8" to StationRef(8, "gt-st-b", "B", 45.81, 15.98))
        val trip = TransitGraphMapping.vehicleTrip(dto, "veh:feed:v1", known)!!
        val leg = trip.legs.single()
        assertEquals(Instant.parse("2026-12-07T10:01:00Z"), leg.startTime)
        assertEquals(Instant.parse("2026-12-07T10:07:00Z"), leg.endTime)
        assertEquals("8", leg.to.stopId)
        assertEquals("veh:feed:v1", leg.tripId)
    }

    @Test fun vehicleTripWithAStopOfUnknownPositionIsNotShown() {
        val dto = apiJson.decodeFromString(
            VehicleTripDto.serializer(),
            """{"found":true,"stops":[{"stationId":7,"name":"A","scheduledDepartureUtc":"2026-12-07T10:00:00Z"},
               {"stationId":9,"name":"Z","scheduledArrivalUtc":"2026-12-07T10:05:00Z"}]}""",
        )
        assertNull(TransitGraphMapping.vehicleTrip(dto, "veh:feed:v1", mapOf("7" to StationRef(7, "gt-st-a", "A", 45.8, 15.97))))
        assertFalse(TransitGraphMapping.vehicleTrip(dto, "veh:feed:v1", emptyMap()) != null)
    }
}

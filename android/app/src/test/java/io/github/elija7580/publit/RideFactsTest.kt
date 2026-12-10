// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.DelayFacts
import io.github.elija7580.publit.data.DepartureDto
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.JourneyStatusResponseDto
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.LegDelayFact
import io.github.elija7580.publit.data.MapCrowding
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.RideNote
import io.github.elija7580.publit.data.RideWords
import io.github.elija7580.publit.data.SmartRouting
import io.github.elija7580.publit.data.StationRef
import io.github.elija7580.publit.data.TransferFact
import io.github.elija7580.publit.data.TransitGraphMapping
import io.github.elija7580.publit.data.VehicleResponseDto
import io.github.elija7580.publit.data.VehicleTripDto
import io.github.elija7580.publit.data.WalkModel
import io.github.elija7580.publit.data.apiJson
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/**
 * The map's crowding, reliability and trip facts (iOS RideFactsTests): reading the wire shapes, the wording rules (Live, Usual,
 * NoData, the AI badge) and the choice between the map's recorded figure for a change and the "≈" rule of thumb.
 */
class RideFactsTest {
    private val t0 = Instant.parse("2026-12-10T08:00:00Z")

    private fun leg(mode: String, from: String, to: String, start: Long, end: Long, trip: String, op: String? = "gt-ag-zet") = Leg(
        mode = mode, from = Place(name = from, stopId = "s-$from", lat = 45.8, lon = 15.97, tz = "Europe/Zagreb"),
        to = Place(name = to, stopId = "s-$to", lat = 45.81, lon = 15.98, tz = "Europe/Zagreb"),
        duration = ((end - start) * 60).toInt(), startTime = t0.plusSeconds(start * 60), endTime = t0.plusSeconds(end * 60),
        scheduledStartTime = t0.plusSeconds(start * 60), scheduledEndTime = t0.plusSeconds(end * 60),
        tripId = trip, operatorGlobalId = op, routeShortName = trip.uppercase())

    /** Tram, walk, bus: the two rides are asked (indices 0 and 2). */
    private fun route(): Itinerary {
        val legs = listOf(
            leg("TRAM", "A", "B", 0, 10, "t6"),
            leg("WALK", "B", "B2", 10, 12, "w", op = null),
            leg("BUS", "B2", "C", 15, 30, "b109"),
        )
        return Itinerary(id = "r1", duration = 1800, startTime = legs[0].startTime, endTime = legs[2].endTime, transfers = 1, legs = legs)
    }

    private val statusJson = """
        {"legs":[
          {"tripStatusKnown":true,"cancelled":false,"estimatedDepartureUtc":"2026-12-10T08:02:00Z","estimatedArrivalUtc":"2026-12-10T08:12:00Z",
           "delayMeasured":true,"skippedAtBoard":false,"skippedAtAlight":false,"reduced":true,"reducedSource":"AiNotice",
           "liveState":"Live","liveAsOfUtc":"2026-12-10T07:59:30Z","alerts":[],"timesChanged":false,
           "crowding":{"kind":"Live","level":"FewSeats","sourceName":"ZET","asOfUtc":"2026-12-10T07:59:00Z"},
           "readNotices":[{"operatorGlobalId":"gt-ag-zet","operatorName":"ZET","officialName":"ZET d.o.o.","kind":"notice","effect":"reduced",
             "scope":"listed","modes":[],"header":"Fewer trams on line 6","quotes":["Line 6 runs every 20 minutes"],"periods":[],"lines":["6"],
             "stops":[],"trains":[],"url":"https://zet.hr/n/1","ai":true,"noticeUrl":"https://zet.hr/n/1","readByAi":true,"textHidden":false,
             "noticeDate":"2026-12-09","trips":[]}],
           "generalWarnings":[{"level":"general","origin":"hak","ai":false,"category":"Road","sentence":"Road closed near B2.","header":"Roadworks"}],
           "liveObservations":[]},
          {"tripStatusKnown":true,"cancelled":true,"cancelReason":"Line 109 does not run today","cancelSource":"AiNotice",
           "delayMeasured":true,"skippedAtBoard":false,"skippedAtAlight":false,"reduced":false,"alerts":[
             {"ai":false,"header":"Detour via Savska","description":"Works","severity":"WARNING","sourceName":"ZET"}],
           "readNotices":[],"generalWarnings":[],"liveObservations":[]}],
         "reliability":{"badge":"Risky","chance":0.42,"onTimeChance":0.4,"actionable":true,"leaveEarlierSeconds":300,"spareSeconds":120,
           "recoveryUnknown":false,"firstLegHeadwayMinutes":10,
           "legs":[{"legIndex":0,"routeShortName":"6","operatorName":"ZET","state":"Habit","delay":"Late","minutesLow":2,"minutesHigh":4,
             "observations":31,"basis":"StopHour","delayBasis":"StopHour","notable":false,"cancelledOneIn":12}],
           "reasons":[{"kind":"TightTransfer","legIndex":1,"stopName":"B2","percent":61,"minutes":3,"basis":"StopHour"}],
           "transfers":[{"fromLegIndex":0,"toLegIndex":1,"stopName":"B2","marginSeconds":180,"walkSeconds":120,"state":"Read",
             "atLeastPercent":85,"risky":false,"basis":"StopHour","inboundLive":false,"outboundLive":false,
             "inboundLateMinutes":3,"inboundLateCount":4,"inboundTotal":40,"outboundEarlyCount":0,"outboundTotal":38}]}}
    """.trimIndent()

    @Test fun journeyStatusGivesCrowdingFactsNotesAndTheReliabilityReadByRouteIndex() {
        val it = route()
        val (_, indices) = TransitGraphMapping.journeyStatusRequest(it)
        assertEquals(listOf(0, 2), indices)
        val status = apiJson.decodeFromString(JourneyStatusResponseDto.serializer(), statusJson)
        val updated = TransitGraphMapping.applyJourneyStatus(it, indices, status)

        val tram = updated.legs[0]
        assertEquals(MapCrowding.LIVE, tram.crowding?.kind)
        assertEquals("FewSeats", tram.crowding?.level)
        assertEquals(Instant.parse("2026-12-10T07:59:00Z"), tram.crowding?.asOf)
        assertTrue(tram.facts!!.reduced && tram.facts!!.reducedByAi)
        assertEquals("Live", tram.facts!!.liveState)
        val reading = tram.facts!!.notes.first { n -> n.kind == RideNote.READING }
        assertTrue(reading.ai)
        assertEquals("Fewer trams on line 6", reading.title)
        assertEquals("“Line 6 runs every 20 minutes”", reading.text)
        assertEquals("https://zet.hr/n/1", reading.url)
        assertEquals("2026-12-09", reading.date)
        val warning = tram.facts!!.notes.first { n -> n.kind == RideNote.WARNING }
        assertFalse(warning.ai)
        assertEquals("Roadworks", warning.title)

        val bus = updated.legs[2]
        assertEquals(true, bus.cancelled)
        assertTrue(bus.facts!!.cancelByAi)
        assertEquals("Line 109 does not run today", bus.facts!!.cancelReason)
        // The agency's own alert goes to the leg's alerts, not the AI notes.
        assertTrue(bus.alerts.orEmpty().any { a -> a.headerText == "Detour via Savska" })
        assertNull(updated.legs[1].facts)

        val r = updated.reliability!!
        assertEquals("Risky", r.badge)
        assertTrue(r.actionable)
        assertEquals(0, r.habitOf(0)?.legIndex)
        assertEquals(2, r.reasons.single().legIndex)
        val t = r.transferInto(2)!!
        assertEquals(0, t.fromLeg)
        assertEquals(85, t.atLeastPercent)
    }

    @Test fun vehicleTripFactsSaySkipsAssumedDatesOldLiveDataAndApproximateTimes() {
        val json = """
            {"found":true,"routeShortName":"6","routeType":"Tram","hasRealtime":true,"cancelled":false,"timeZone":"Europe/Zagreb",
             "serviceDateCertain":false,"serviceDaysUnconfirmed":false,"realtimeExpired":true,"alertsLoaded":true,"reduced":false,
             "crowding":{"kind":"Live","level":"StandingRoom","sourceName":"ZET"},
             "alerts":[{"ai":true,"header":"Stop closed","description":"Closed for works","noticeUrl":"http://zet.hr/n/2"}],
             "readNotices":[],
             "stops":[
              {"stationId":1,"name":"A","sequence":1,"scheduledDepartureUtc":"2026-12-10T08:00:00Z","delaySeconds":120,"passed":false,"skipped":false},
              {"stationId":2,"name":"B","sequence":2,"scheduledArrivalUtc":"2026-12-10T08:05:00Z","scheduledDepartureUtc":"2026-12-10T08:05:00Z",
               "passed":false,"skipped":true,"skipSource":"AiNotice"},
              {"stationId":3,"name":"C","sequence":3,"scheduledArrivalUtc":"2026-12-10T08:10:00Z","scheduleIsApproximate":true,
               "estimatedArrivalUtc":"2026-12-10T08:13:00Z","passed":false,"skipped":false}]}
        """.trimIndent()
        val dto = apiJson.decodeFromString(VehicleTripDto.serializer(), json)
        val known = (1..3).associate { i -> i.toString() to StationRef(i, "gt-st-$i", ('A' + i - 1).toString(), 45.8, 15.97) }
        val leg = TransitGraphMapping.vehicleTrip(dto, "veh:feed:v1", known)!!.legs.single()
        assertEquals("StandingRoom", leg.crowding?.level)
        val facts = leg.facts!!
        assertTrue(facts.dateAssumed)
        assertTrue(facts.realtimeExpired)
        assertEquals(listOf("B"), facts.skippedStopsByAi)
        assertTrue(facts.skippedStops.isEmpty())
        // The AI alert is a note with the badge; an http link is never offered.
        val note = facts.notes.single()
        assertTrue(note.ai)
        assertNull(note.url)
        // Old live data: the times are the timetable's.
        assertEquals(Instant.parse("2026-12-10T08:10:00Z"), leg.to.arrival)
        assertEquals(true, leg.to.approximate)
        assertEquals(Instant.parse("2026-12-10T08:00:00Z"), leg.startTime)
    }

    @Test fun boardRowsAndVehiclesCarryCrowdingAndAnAiCancellation() {
        val row = apiJson.decodeFromString(DepartureDto.serializer(), """
            {"tripId":"t","routeName":"6","direction":"Borongaj","scheduledDepartureUtc":"2026-12-10T08:00:00Z","isCancelled":true,
             "cancelReason":"Fewer trams","cancelSource":"AiNotice","skippedHere":false,"delayMeasured":true,"alerts":[],
             "crowding":{"kind":"Usual","level":"Full","sourceName":"ZET","dayKind":"Weekday","localHour":8,"timeZone":"Europe/Zagreb",
               "daysRecorded":20,"daysWithLevel":14,"lookbackDays":28},
             "readNotices":[]}
        """.trimIndent())
        val st = TransitGraphMapping.stopTime(row, StationRef(7, "gt-st-a", "A", 45.8, 15.97), "Europe/Zagreb")!!
        assertEquals(MapCrowding.USUAL, st.crowding?.kind)
        assertEquals(14, st.crowding?.daysWithLevel)
        assertTrue(st.facts!!.cancelByAi)
        assertEquals("Fewer trams", st.facts!!.cancelReason)

        val v = apiJson.decodeFromString(VehicleResponseDto.serializer(), """
            {"feedId":"zet","vehicleId":"v1","routeType":"Tram","routeShortName":"6","isRealtime":true,"latitude":45.8,"longitude":15.97,
             "crowding":{"kind":"Live","level":"ManySeats","sourceName":"ZET"}}
        """.trimIndent())
        val track = TransitGraphMapping.vehicleTrack(v, t0, t0.plusSeconds(60))!!
        assertEquals("ManySeats", track.crowding?.level)
    }

    @Test fun planAnswerReadsBothShapesAndPutsActingReadingsOnTheirAgencysRides() {
        val leg = """{"mode":"TRAM","startTime":"2026-12-10T08:00:00Z","endTime":"2026-12-10T08:10:00Z","isTransit":true,
            "from":{"name":"A","lat":45.8,"lon":15.97,"stopId":"m-1"},"to":{"name":"B","lat":45.81,"lon":15.98,"stopId":"m-2"},
            "operatorGlobalId":"gt-ag-zet","tripGtfsId":"t6","realtimeState":false,"isCancelled":true,"cancelReason":"Line 6 not running",
            "cancelSource":"AiNotice","reduced":false,"alerts":[]}"""
        val itinerary = """{"durationSeconds":600,"startTime":"2026-12-10T08:00:00Z","endTime":"2026-12-10T08:10:00Z","legs":[$leg]}"""
        val bare = TransitGraphMapping.planAnswer("[$itinerary]", emptyMap())
        assertEquals(1, bare.itineraries.size)
        assertTrue(bare.itineraries.single().legs.single().facts!!.cancelByAi)
        val withNotices = TransitGraphMapping.planAnswer("""{"itineraries":[$itinerary],"aiActedNotices":[
            {"operatorGlobalId":"gt-ag-zet","operatorName":"ZET","officialName":"","kind":"notice","effect":"line-not-running",
             "header":"Line 6 not running","quotes":["No trams on line 6"],"url":"https://zet.hr/n/3","ai":true},
            {"operatorGlobalId":"gt-ag-other","operatorName":"Other","kind":"notice","effect":"detour","header":"Elsewhere","quotes":[],"ai":true}]}""",
            emptyMap())
        val notes = withNotices.itineraries.single().legs.single().facts!!.notes
        assertEquals(listOf("Line 6 not running"), notes.map { n -> n.title })
        assertEquals("https://zet.hr/n/3", notes.single().url)
    }

    // --- Wording ---------------------------------------------------------------------------------------------------

    @Test fun crowdingWordsNameTheirSourceAndNeverAPercentage() {
        assertEquals("Few seats free (ZET's live data)", RideWords.crowding(MapCrowding("Live", "FewSeats", "ZET")))
        assertEquals("Usually very full at this hour (14 of 20 days, ZET)",
            RideWords.crowding(MapCrowding("Usual", "Full", "ZET", daysRecorded = 20, daysWithLevel = 14)))
        // A Usual without its day counts, or a level this build does not know, says nothing.
        assertNull(RideWords.crowding(MapCrowding("Usual", "Full", "ZET")))
        assertNull(RideWords.crowding(MapCrowding("Live", "Overflowing", "ZET")))
        assertFalse(RideWords.crowding(MapCrowding("Live", "Full", "ZET"))!!.contains("%"))
    }

    @Test fun habitsAreRecordedFactsAndNoDataIsSaidAsSuch() {
        val habit = LegDelayFact(0, "Late", 2, 4, 31, null, 12, false, operatorName = "ZET")
        assertEquals(listOf("Usually 2–4 min late (31 runs)", "Cancelled about 1 in 12 (ZET's live data)"), RideWords.habit(habit))
        val thin = LegDelayFact(0, null, null, null, null, null, null, false, state = "NotEnoughHistory")
        assertEquals(listOf("Not enough history yet"), RideWords.habit(thin))
        assertEquals("Not enough history yet", RideWords.badge(DelayFacts(badge = "NoData", legs = emptyList())))
        // Not actionable: no badge and no reasons (the server's one decision).
        assertNull(RideWords.badge(DelayFacts(badge = "Risky", legs = emptyList(), actionable = false)))
        assertTrue(RideWords.reasons(DelayFacts(badge = "Risky", legs = emptyList(), actionable = false,
            reasons = listOf(io.github.elija7580.publit.data.ReliabilityReason("ThinData")))).isEmpty())
    }

    @Test fun aiNotesCarryTheBadgeTheWarningAndOnlyAnHttpsLink() {
        assertEquals("AI", RideWords.aiBadge)
        assertEquals("Read by AI and may be wrong", RideWords.aiWarning)
        val reading = RideNote(RideNote.READING, "Fewer trams", ai = true, source = "ZET")
        assertEquals("Read by AI from ZET's notice, may be wrong:", RideWords.aiWarning(reading, null))
        assertEquals("Read by AI from ZET's notice of 9 Dec 2026, may be wrong:", RideWords.aiWarning(reading, "9 Dec 2026"))
        assertEquals("Read by AI and may be wrong", RideWords.aiWarning(RideNote(RideNote.ALERT, "x", ai = true), null))
        assertNull(RideWords.safeLink("http://zet.hr/n"))
        assertEquals("https://zet.hr/n", RideWords.safeLink(" https://zet.hr/n "))
        val lines = RideWords.legFacts(io.github.elija7580.publit.data.LegFacts(cancelReason = "No trams", cancelByAi = true, dateAssumed = true))
        assertTrue(lines.first().ai)
        assertFalse(lines.last().ai)
    }

    // --- The chance of a change -------------------------------------------------------------------------------------

    private fun changes(it: Itinerary) = SmartRouting.changes(it, t0, WalkModel.PRIOR, 0.0, null)

    @Test fun aChangeTakesTheMapsRecordedFigureWhenItReadOne() {
        val read = TransferFact(fromLeg = 0, toLeg = 2, state = "Read", atLeastPercent = 85)
        val it = route().copy(reliability = DelayFacts(badge = "UsuallyOk", legs = emptyList(), transfers = listOf(read)))
        val c = changes(it).single()
        assertTrue(c.source is SmartRouting.Change.Source.Measured)
        assertEquals(85, c.percent)
        assertEquals("≥ 85 %", c.percentLabel)
        assertFalse(c.isEstimate)
    }

    @Test fun aChangeKeepsTheRuleOfThumbWithoutAFigure() {
        // No read at all, and a read with no chance (Frequent): the "≈" estimate stands, the fact is kept for its words.
        assertTrue(changes(route()).single().isEstimate)
        val frequent = TransferFact(fromLeg = 0, toLeg = 2, state = "Frequent", headwayMinutes = 5)
        val c = changes(route().copy(reliability = DelayFacts(badge = "Reliable", legs = emptyList(), transfers = listOf(frequent)))).single()
        assertTrue(c.isEstimate)
        assertTrue(c.percentLabel!!.startsWith("≈ "))
        assertEquals(frequent, c.fact)
        assertEquals(listOf("Runs every 5 min: a missed one is soon followed by the next"), RideWords.transfer(frequent))
    }

    @Test fun aCancelledRideIsNeverGivenTheMapsFigure() {
        val read = TransferFact(fromLeg = 0, toLeg = 2, state = "Read", atLeastPercent = 90)
        val base = route()
        val legs = base.legs.toMutableList().also { l -> l[2] = l[2].copy(cancelled = true) }
        val it = base.copy(legs = legs, reliability = DelayFacts(badge = "Risky", legs = emptyList(), transfers = listOf(read)))
        val c = changes(it).single()
        assertTrue(c.isEstimate)
        assertEquals(1, c.percent)
    }
}

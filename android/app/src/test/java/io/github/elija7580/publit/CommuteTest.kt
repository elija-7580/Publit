// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.Commute
import io.github.elija7580.publit.data.CommuteLearning
import io.github.elija7580.publit.data.CommuteSchedule
import io.github.elija7580.publit.data.CommuteSnapshot
import io.github.elija7580.publit.data.CommuteWatch
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.TravelLog
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId

/** Smart Commute (#444, iOS CommuteTests): schedule, today's connection, learning regular trips. */
class CommuteTest {
    private val zone = ZoneId.of("Europe/Vienna")

    /** Wednesday 16 Dec 2026, h:m in Vienna. */
    private fun wed(h: Int, m: Int = 0, plusDays: Long = 0): Instant =
        LocalDateTime.of(2026, 12, 16, h, m).plusDays(plusDays).atZone(zone).toInstant()

    @Test fun scheduleFindsTheNextWorkdayArrivalAndTheWindow() {
        val c = Commute(Commute.WORKDAYS, 8 * 60 + 30)
        assertEquals(wed(8, 30), CommuteSchedule.next(c, wed(7), zone))
        assertEquals(wed(8, 30, 1), CommuteSchedule.next(c, wed(9), zone))
        assertEquals("Friday evening: Monday", wed(8, 30, 5), CommuteSchedule.next(c, wed(9, 0, 2), zone))
        assertEquals(wed(8, 30), CommuteSchedule.active(c, wed(7), zone))
        assertNull("more than two hours ahead", CommuteSchedule.active(c, wed(6), zone))
        assertNull("Saturday", CommuteSchedule.active(c, wed(7, 0, 3), zone))
    }

    private fun route(id: String, trip: String, leave: Instant, depart: Instant, arrive: Instant, late: Long = 0, cancelled: Boolean = false,
                      line: String = "U1"): Itinerary {
        val home = Place(name = "Home", lat = 48.2, lon = 16.3)
        val stop = Place(name = "Stop", stopId = "s1", lat = 48.201, lon = 16.3)
        val work = Place(name = "Work", stopId = "s2", lat = 48.22, lon = 16.37)
        val walk = Leg(mode = "WALK", from = home, to = stop, startTime = leave, endTime = depart)
        val ride = Leg(mode = "SUBWAY", from = stop, to = work, startTime = depart.plusSeconds(late * 60), endTime = arrive.plusSeconds(late * 60),
            scheduledStartTime = depart, scheduledEndTime = arrive, realTime = true, routeShortName = line, tripId = trip, cancelled = cancelled)
        return Itinerary(id = id, duration = 0, startTime = leave, endTime = ride.endTime, legs = listOf(walk, ride))
    }

    @Test fun firstLookSuggestsTheLastConnectionThatArrivesInTime() {
        val target = wed(8, 30)
        val early = route("a", "t1", wed(7, 50), wed(7, 55), wed(8, 15))
        val good = route("b", "t2", wed(8, 0), wed(8, 5), wed(8, 25))
        val tooLate = route("c", "t3", wed(8, 10), wed(8, 15), wed(8, 35))
        val out = CommuteWatch.decide(null, listOf(early, good, tooLate), target, wed(7))
        assertEquals(CommuteWatch.Notice.Leave("b"), out.notice)
        assertEquals("t2", out.snapshot?.tripId)
        assertNull(CommuteWatch.decide(out.snapshot, listOf(early, good, tooLate), target, wed(7, 20)).notice)
    }

    @Test fun lateRideIsToldOnceWithABetterConnection() {
        val target = wed(8, 30)
        val early = route("a", "t1", wed(7, 50), wed(7, 55), wed(8, 15))
        val good = route("b", "t2", wed(8, 0), wed(8, 5), wed(8, 25))
        val first = CommuteWatch.decide(null, listOf(early, good), target, wed(7)).snapshot
        val lateGood = route("b2", "t2", wed(8, 0), wed(8, 5), wed(8, 25), late = 7)
        val out = CommuteWatch.decide(first, listOf(early, lateGood), target, wed(7, 30))
        assertEquals(CommuteWatch.Notice.Late(7, "a"), out.notice)
        assertNull("told once", CommuteWatch.decide(out.snapshot, listOf(early, lateGood), target, wed(7, 35)).notice)
        val bitLate = route("b3", "t2", wed(8, 0), wed(8, 5), wed(8, 25), late = 2)
        assertNull(CommuteWatch.decide(first, listOf(early, bitLate), target, wed(7, 30)).notice)
    }

    @Test fun cancelledRideOffersTheNextBest() {
        val target = wed(8, 30)
        val early = route("a", "t1", wed(7, 50), wed(7, 55), wed(8, 15))
        val good = route("b", "t2", wed(8, 0), wed(8, 5), wed(8, 25))
        val first = CommuteWatch.decide(null, listOf(early, good), target, wed(7)).snapshot
        val gone = route("b2", "t2", wed(8, 0), wed(8, 5), wed(8, 25), cancelled = true)
        val out = CommuteWatch.decide(first, listOf(early, gone), target, wed(7, 30))
        assertEquals(CommuteWatch.Notice.Cancelled("a"), out.notice)
        assertEquals("t1", out.snapshot?.tripId)
        val none = CommuteWatch.decide(first, listOf(gone), target, wed(7, 30))
        assertEquals(CommuteWatch.Notice.Cancelled(null), none.notice)
        assertNull(CommuteWatch.decide(none.snapshot, listOf(gone), target, wed(7, 40)).notice)
    }

    private fun entry(id: String, end: Instant, from: Pair<Double, Double> = 48.2 to 16.3, to: Pair<Double, Double> = 48.22 to 16.37) =
        TravelLog.Entry(id, end.minusSeconds(1500), end, emptyList(), 300.0,
            TravelLog.End("Home", from.first, from.second), TravelLog.End("Office", to.first, to.second))

    @Test fun learnsAWorkdayCommuteFromFourMornings() {
        val log = listOf(entry("1", wed(8, 12, -2)), entry("2", wed(8, 20, -1)), entry("3", wed(8, 24)), entry("4", wed(8, 18, 1)),
            entry("x", wed(18, 0), from = 48.22 to 16.37, to = 48.2 to 16.3))
        val s = CommuteLearning.suggest(log, emptySet(), wed(20, 0, 1), zone)
        assertNotNull(s)
        assertEquals(Commute.WORKDAYS, s!!.commute.weekdays)
        assertEquals(8 * 60 + 20, s.commute.arriveBy)
        assertEquals(4, s.trips)
        assertEquals("Home", s.from.name)
        assertNull(CommuteLearning.suggest(log, setOf(s.key), wed(20, 0, 1), zone))
        assertNull(CommuteLearning.suggest(log.take(3), emptySet(), wed(20, 0, 1), zone))
        assertNull(CommuteLearning.suggest(log, emptySet(), wed(20, 0, 60), zone))
    }

    @Test fun scatteredTimesAreNoCommute() {
        val log = listOf(entry("1", wed(7, 0, -2)), entry("2", wed(11, 0, -1)), entry("3", wed(15, 0)), entry("4", wed(19, 0, 1)))
        assertNull(CommuteLearning.suggest(log, emptySet(), wed(20, 0, 1), zone))
    }

    private fun snap(target: Instant, depart: Instant, checked: Instant? = null, late: Long = 0) = CommuteSnapshot(
        target = target, tripId = "t", scheduledDeparture = depart, leave = depart.minusSeconds(300),
        departure = depart.plusSeconds(late * 60), arrival = target.minusSeconds(300), line = "U1", fromStop = "Stop", checked = checked)

    @Test fun plansTheEveningBeforeThenOnlyWithinTheWindow() {
        val c = Commute(Commute.WORKDAYS, 8 * 60 + 30)
        val tue = wed(18, 0, -1)
        assertEquals(wed(8, 30), CommuteSchedule.upcoming(c, tue, zone))
        assertNull("Friday after 8:30: Monday is too far", CommuteSchedule.upcoming(c, wed(9, 0, 2), zone))
        val target = wed(8, 30)
        assertTrue(CommuteSchedule.needsSearch(null, target, tue))
        val planned = snap(target, wed(8), checked = tue)
        assertFalse(CommuteSchedule.needsSearch(planned, target, tue.plusSeconds(3600)))
        assertTrue(CommuteSchedule.needsSearch(planned, target, wed(7)))
        val fresh = snap(target, wed(8), checked = wed(7))
        assertFalse(CommuteSchedule.needsSearch(fresh, target, wed(7, 1)))
        assertTrue(CommuteSchedule.needsSearch(fresh, target, wed(7, 3)))
        assertFalse("gone", CommuteSchedule.needsSearch(fresh, target, wed(8, 5)))
        assertTrue(CommuteSchedule.needsSearch(fresh, wed(8, 30, 1), wed(18)))
    }

    @Test fun cardShowsTheNextCommuteUntilItsRideLeaves() {
        val a = snap(wed(8, 30), wed(8), late = 4)
        val all = mapOf("a" to a, "b" to snap(wed(17, 30), wed(17)), "gone" to snap(wed(8, 30), wed(8)))
        assertEquals("a", CommuteSchedule.card(all, setOf("a", "b"), wed(7))?.first)
        assertEquals(4, a.lateMinutes)
        assertEquals("b", CommuteSchedule.card(all, setOf("a", "b"), wed(9))?.first)
        assertNull(CommuteSchedule.card(all, setOf("a", "b"), wed(18)))
    }

    @Test fun departAtTakesTheFirstLeavingThenAndPrefersTheLine() {
        val at = wed(7, 45)
        val before = route("a", "t1", wed(7, 40), wed(7, 44), wed(8, 10))
        val first = route("b", "t2", wed(7, 46), wed(7, 50), wed(8, 15), line = "13A")
        val u1 = route("c", "t3", wed(7, 52), wed(7, 56), wed(8, 20))
        val leave = Commute(Commute.WORKDAYS, 7 * 60 + 45, departs = true)
        val all = listOf(before, first, u1)
        assertEquals("b", CommuteSchedule.best(all, leave, at, wed(7))?.id)
        assertEquals("c", CommuteSchedule.best(all, leave.copy(line = "U1"), at, wed(7))?.id)
        assertEquals("b", CommuteSchedule.best(all, leave.copy(line = "U6"), at, wed(7))?.id)
        assertEquals("b", CommuteSchedule.best(all, Commute(Commute.WORKDAYS, 8 * 60 + 30, line = "13A"), wed(8, 30), wed(7))?.id)
    }

    @Test fun olderSavedCommutesStillLoad() {
        val c = kotlinx.serialization.json.Json { ignoreUnknownKeys = true }
            .decodeFromString(Commute.serializer(), """{"weekdays":[2,3],"arriveBy":510,"alerts":false}""")
        assertEquals(510, c.arriveBy)
        assertFalse(c.departs)
        assertNull(c.line)
    }
}

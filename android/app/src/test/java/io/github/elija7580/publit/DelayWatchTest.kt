// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.CommuteSnapshot
import io.github.elija7580.publit.data.CommuteWatch
import io.github.elija7580.publit.data.DelayWatch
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

/** "Your train is N min late" (#509): when to tell, when to stay quiet, when to take it back. The same cases as iOS DelayWatchTests. */
class DelayWatchTest {
    private val t0 = Instant.ofEpochSecond(1_798_900_000)
    private fun at(min: Int): Instant = t0.plusSeconds(min * 60L)

    private fun ride(line: String = "U3", trip: String = "t1", from: String = "a", to: String = "b", dep: Int = 30, arr: Int = 50,
                     late: Int = 0, lateArr: Int = late, live: Boolean = true, cancelled: Boolean = false, track: String? = null) =
        Leg(mode = "SUBWAY", from = Place(name = from, stopId = from, lat = 53.5, lon = 10.0, track = track),
            to = Place(name = to, stopId = to, lat = 53.6, lon = 10.1), startTime = at(dep + late), endTime = at(arr + lateArr),
            scheduledStartTime = at(dep), scheduledEndTime = at(arr), realTime = live, headsign = "Barmbek", routeShortName = line,
            tripId = trip, cancelled = cancelled)

    private fun trip(vararg legs: Leg) =
        Itinerary(id = "it", duration = 0, startTime = legs.first().startTime, endTime = legs.last().endTime, transfers = legs.size - 1, legs = legs.toList())

    private fun decide(it: Itinerary, id: String = "x", threshold: Int = 5, memory: Map<String, DelayWatch.Told> = emptyMap(),
                       taken: Set<Int> = emptySet(), throughRuns: Set<Int> = emptySet(), now: Int = 0) =
        DelayWatch.decide(id, it, threshold, memory, taken, throughRuns, at(now))

    private fun alerts(o: DelayWatch.Outcome) = o.actions.filterIsInstance<DelayWatch.Action.Alert>().map { it.notice.minutes }
    private fun updates(o: DelayWatch.Outcome) = o.actions.filterIsInstance<DelayWatch.Action.Update>().map { it.notice.minutes }
    private fun removals(o: DelayWatch.Outcome) = o.actions.filterIsInstance<DelayWatch.Action.Remove>().map { it.key }

    @Test fun tellsFromTheThresholdOn() {
        assertEquals(emptyList<Int>(), alerts(decide(trip(ride(late = 4)))))
        assertEquals(listOf(5), alerts(decide(trip(ride(late = 5)))))
        assertEquals(emptyList<Int>(), alerts(decide(trip(ride(late = 5)), threshold = 10)))
    }

    @Test fun tellsAgainOnlyWhenTheDelayGrowsByTheThreshold() {
        val first = decide(trip(ride(late = 6)))
        assertEquals(listOf(6), alerts(first))
        val same = decide(trip(ride(late = 6)), memory = first.memory)
        assertTrue(same.actions.isEmpty())
        val bit = decide(trip(ride(late = 10)), memory = same.memory)
        assertEquals(emptyList<Int>(), alerts(bit))
        assertEquals("the shown text follows without a sound", listOf(10), updates(bit))
        assertEquals(listOf(11), alerts(decide(trip(ride(late = 11)), memory = bit.memory)))
    }

    @Test fun shrinkingDelayUpdatesThenRemoves() {
        val first = decide(trip(ride(late = 10)))
        val less = decide(trip(ride(late = 3)), memory = first.memory)
        assertEquals(emptyList<Int>(), alerts(less))
        assertEquals(listOf(3), updates(less))
        val onTime = decide(trip(ride()), memory = less.memory)
        assertEquals(1, removals(onTime).size)
        assertTrue("removed once", decide(trip(ride()), memory = onTime.memory).actions.isEmpty())
        assertEquals("late again is news again", listOf(7), alerts(decide(trip(ride(late = 7)), memory = onTime.memory)))
    }

    @Test fun flickeringAroundTheThresholdStaysQuiet() {
        val first = decide(trip(ride(late = 5)))
        val four = decide(trip(ride(late = 4)), memory = first.memory)
        assertEquals(emptyList<Int>(), alerts(decide(trip(ride(late = 5)), memory = four.memory)))
    }

    @Test fun cancelledRideIsNotLate() {
        assertTrue(decide(trip(ride(late = 8, cancelled = true))).actions.isEmpty())
        val told = decide(trip(ride(late = 8)))
        val gone = decide(trip(ride(late = 8, cancelled = true)), memory = told.memory)
        assertEquals(1, removals(gone).size)
        assertEquals(emptyList<Int>(), alerts(gone))
    }

    @Test fun timetableOnlyIsNeverTold() {
        assertTrue(decide(trip(ride(late = 8, live = false))).actions.isEmpty())
        val told = decide(trip(ride(late = 8)))
        val lost = decide(trip(ride(live = false)), memory = told.memory)
        assertEquals("no live times any more: nothing to claim", 1, removals(lost).size)
        assertEquals("live times back: no second message", emptyList<Int>(), alerts(decide(trip(ride(late = 8)), memory = lost.memory)))
    }

    @Test fun boardedRideTellsItsArrivalNotItsDeparture() {
        assertTrue(decide(trip(ride(late = 8, lateArr = 1)), now = 40).actions.isEmpty())
        val riding = decide(trip(ride(lateArr = 7)), now = 40)
        assertEquals(listOf(7), alerts(riding))
        assertEquals(DelayWatch.Kind.ARRIVAL, (riding.actions.first() as DelayWatch.Action.Alert).notice.kind)
    }

    @Test fun departureMessageBecomesTheArrivalOnBoardWithoutASecondSound() {
        val told = decide(trip(ride(late = 6)))
        val riding = decide(trip(ride(late = 6)), memory = told.memory, now = 40)
        assertEquals(emptyList<Int>(), alerts(riding))
        assertEquals(listOf(6), updates(riding))
        assertEquals(listOf(11), alerts(decide(trip(ride(late = 6, lateArr = 11)), memory = riding.memory, now = 40)))
    }

    @Test fun rideThatIsOverIsTakenBack() {
        val it = trip(ride(late = 6), ride("S1", "t2", "b", "c", 70, 90))
        val after = decide(it, memory = decide(it).memory, now = 60)
        assertEquals(1, removals(after).size)
        assertEquals(emptyList<Int>(), alerts(after))
    }

    @Test fun eachRideHasItsOwnMessage() {
        assertEquals(listOf(6, 9), alerts(decide(trip(ride(late = 6), ride("S1", "t2", "b", "c", 70, 90, late = 9)))))
    }

    @Test fun stayingSeatedIsNoSecondDeparture() {
        val through = trip(ride(late = 6), ride("U3", "t2", "b", "c", 50, 70, late = 6))
        assertEquals(listOf(6), alerts(decide(through, throughRuns = setOf(1))))
        assertEquals("the arrival where nobody gets off", emptyList<Int>(),
            alerts(decide(trip(ride(lateArr = 6), ride("U3", "t2", "b", "c", 50, 70)), throughRuns = setOf(1), now = 40)))
    }

    @Test fun twoTripsAreKeptApart() {
        val it = trip(ride(late = 6))
        val a = decide(it, "a")
        val b = decide(it, "b", memory = a.memory)
        assertEquals(listOf(6), alerts(b))
        assertTrue(decide(it, "a", memory = b.memory).actions.isEmpty())
        val gone = DelayWatch.forget(setOf("b"), b.memory)
        assertEquals(listOf("a"), removals(gone).map { k -> DelayWatch.tripIdOf(k) })
        assertTrue(decide(it, "b", memory = gone.memory).actions.isEmpty())
    }

    @Test fun offIsSilentAndClearsWhatIsShown() {
        assertTrue(decide(trip(ride(late = 30)), threshold = 0).actions.isEmpty())
        val told = decide(trip(ride(late = 6)))
        assertEquals(1, removals(decide(trip(ride(late = 6)), threshold = 0, memory = told.memory)).size)
    }

    @Test fun anotherConnectionTakesTheOldMessageBack() {
        val told = decide(trip(ride(late = 6)))
        assertEquals(1, removals(decide(trip(ride("S1", "t9", "q", "r", 40, 60)), memory = told.memory)).size)
    }

    @Test fun moreImportantMessageReplacesIt() {
        val told = decide(trip(ride(late = 6)))
        val taken = decide(trip(ride(late = 7)), memory = told.memory, taken = setOf(0))
        assertEquals(1, removals(taken).size)
        assertEquals(emptyList<Int>(), alerts(taken))
        assertEquals("already told by the other one", emptyList<Int>(), alerts(decide(trip(ride(late = 8)), memory = taken.memory)))
        assertEquals(listOf(12), alerts(decide(trip(ride(late = 12)), memory = taken.memory)))
        assertEquals(emptyList<Int>(), alerts(decide(trip(ride(late = 8)), taken = setOf(0))))
    }

    @Test fun changeWarningRerouteAndCommuteTakeTheirRides() {
        val feeder = ride(late = 12); val next = ride("S1", "t2", "b", "c", 55, 75)
        val it = trip(feeder, next)
        val change = SmartRouting.Change("b", feeder, next, 1, 60, -8.0, 0.1)
        fun taken(changes: List<SmartRouting.Change> = emptyList(), alerts: Boolean = false, offer: Reroute.Reason? = null,
                  commutes: List<CommuteSnapshot> = emptyList(), now: Int = 0) = DelayWatch.taken(it, changes, alerts, offer, commutes, at(now))
        assertEquals(setOf(0, 1), taken(listOf(change), alerts = true))
        assertEquals("change alerts off", emptySet<Int>(), taken(listOf(change)))
        assertEquals(setOf(0, 1), taken(listOf(change), offer = Reroute.Reason.AtRisk("b")))
        assertEquals(emptySet<Int>(), taken(listOf(change), offer = Reroute.Reason.AtRisk("elsewhere")))
        assertEquals(setOf(0, 1), taken(offer = Reroute.Reason.Late(12)))
        val commute = CommuteWatch.snapshot(it, at(80))!!
        assertEquals("nothing told yet", emptySet<Int>(), taken(commutes = listOf(commute)))
        val told = listOf(commute.copy(toldDelay = 12))
        assertEquals(setOf(0), taken(commutes = told))
        assertEquals("on board the commute has nothing more to say", emptySet<Int>(), taken(commutes = told, now = 45))
    }

    @Test fun whichTripsAreWatchedAndWhenToLookNext() {
        fun window(start: Int, end: Int, ended: Boolean = false) = DelayWatch.Window("$start", at(start), at(end), ended)
        assertFalse(window(61, 90).isDue(at(0)))
        assertTrue(window(60, 90).isDue(at(0)))
        assertTrue(window(-10, 20).isDue(at(0)))
        assertFalse("ended by hand on the way", window(-10, 20, ended = true).isDue(at(0)))
        assertTrue("ended before it began: still a saved trip", window(10, 20, ended = true).isDue(at(0)))
        assertFalse(window(-30, 0).isDue(at(0)))
        assertNull(DelayWatch.nextCheck(listOf(window(-30, -1)), null, at(0)))
        assertEquals(at(30), DelayWatch.nextCheck(listOf(window(200, 230), window(90, 120)), null, at(0)))
        assertEquals("every 15 minutes", at(10), DelayWatch.nextCheck(listOf(window(30, 60)), at(-5), at(0)))
        assertEquals(at(0), DelayWatch.nextCheck(listOf(window(30, 60)), null, at(0)))
        assertEquals(listOf("20", "30", "40"), DelayWatch.due(listOf(window(50, 60), window(40, 60), window(30, 60), window(20, 60)), at(0)).map { it.id })
    }

    @Test fun texts() {
        val leg = ride(late = 6, track = "2")
        val n = (decide(trip(leg)).actions.first() as DelayWatch.Action.Alert).notice
        assertEquals(L10n.f("%@ is %lld min late", L10n.f("%@ to %@", "U3", "Barmbek"), 6), DelayWatch.title(n, leg))
        val body = DelayWatch.body(n, leg)
        assertTrue(body, Fmt.time(leg.startTime) in body && Fmt.time(leg.scheduledStartTime!!) in body && "2" in body)
    }

    @Test fun choicesAndDefault() {
        assertEquals(listOf(0, 3, 5, 10, 15), DelayWatch.CHOICES)
        assertEquals(5, DelayWatch.threshold(null))
        assertEquals(0, DelayWatch.threshold(0))
        assertEquals("a value that is no choice", 5, DelayWatch.threshold(7))
    }
}

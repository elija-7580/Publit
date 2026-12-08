// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.SmartRouting
import io.github.elija7580.publit.data.TransferWalk
import io.github.elija7580.publit.data.TripLearning
import io.github.elija7580.publit.data.WalkModel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** A change as facts: its state from the minutes, its text, the rider's own record. No chance, no percentage. */
class ChangeFactsTest {
    private val t0: Instant = Instant.parse("2026-11-25T18:00:00Z")
    private val stop: Place = Place(name = "P", lat = 48.2, lon = 16.37)

    private fun leg(mode: String, startMin: Int, endMin: Int, tripId: String? = null, cancelled: Boolean? = null) = Leg(
        mode = mode, from = stop, to = stop, duration = (endMin - startMin) * 60,
        startTime = t0.plusSeconds(startMin * 60L), endTime = t0.plusSeconds(endMin * 60L), tripId = tripId, cancelled = cancelled)

    /**
     * A change with [spare] minutes left after a walk of [walk] seconds, the way the app builds it: the leaving vehicle
     * departs the walk plus the spare minutes after the arriving one, so the legs and the numbers agree.
     */
    private fun change(spare: Double, walk: Int = 180, source: SmartRouting.Change.Source = SmartRouting.Change.Source.Planned,
                       cancelled: Boolean? = null): SmartRouting.Change {
        val departs = t0.plusSeconds(10 * 60L + walk + Math.round(spare * 60))
        val outgoing = Leg(mode = "TRAM", from = stop, to = stop, duration = 9 * 60, startTime = departs,
            endTime = departs.plusSeconds(9 * 60L), cancelled = cancelled)
        return SmartRouting.Change(stopName = "P", incoming = leg("BUS", 0, 10), outgoing = outgoing,
            outgoingIndex = 1, walkSeconds = walk, spareMinutes = spare, source = source)
    }

    private fun route(id: String, vararg legs: Leg) = Itinerary(id = id, duration = 60 * 30, startTime = legs.first().startTime,
        endTime = legs.last().endTime, legs = legs.toList())

    @Test fun stateComesFromTheMinutesLeft() {
        assertEquals(SmartRouting.Change.State.Ok, change(5.0).state)
        assertEquals(SmartRouting.Change.State.Tight, change(1.5).state)
        assertEquals(SmartRouting.Change.State.Tight, change(0.0).state)
        assertEquals(SmartRouting.Change.State.Missed, change(-1.0).state)
    }

    @Test fun cancelledAndThroughRunWin() {
        assertEquals(SmartRouting.Change.State.Cancelled, change(5.0, cancelled = true).state)
        assertEquals(SmartRouting.Change.State.ThroughRun, change(-3.0, source = SmartRouting.Change.Source.ThroughRun).state)
    }

    @Test fun textIsTheMinutesAndTheWalk() {
        assertEquals("6 min to change · 3 min walk", change(3.0, walk = 180).text())
        assertEquals("3 min to change", change(3.0, walk = 0).text())
        assertEquals("Missed: arrives after the next one leaves", change(-1.0).text())
        assertEquals("Cancelled", change(5.0, cancelled = true).text())
        assertEquals("Stay on board", change(5.0, source = SmartRouting.Change.Source.ThroughRun).text())
    }

    @Test fun noChangeTextEverShowsAPercentOrAChance() {
        val states = listOf(change(5.0), change(1.0), change(-1.0), change(5.0, cancelled = true),
            change(5.0, source = SmartRouting.Change.Source.ThroughRun))
        for (c in states) {
            val text = c.text()
            assertFalse(text, text.contains('%'))
            assertFalse(text, text.contains("chance", ignoreCase = true))
        }
    }

    @Test fun liveTimesAndTheRidersExtraMinutesMoveTheState() {
        // Subway 0-10, the connecting train leaves at 15: 5 min left after the walk (no walk here).
        val plain = route("A", leg("BUS", 0, 10), leg("TRAM", 15, 25))
        assertEquals(SmartRouting.Change.State.Ok, SmartRouting.changes(plain, t0, walkModel = WalkModel.PRIOR, extra = 0.0).single().state)
        // The rider needs 4 more minutes to change: 1 left.
        assertEquals(SmartRouting.Change.State.Tight, SmartRouting.changes(plain, t0, walkModel = WalkModel.PRIOR, extra = 240.0).single().state)
        // The bus arrives 4 minutes late (a live time): 1 left.
        val late = route("B", leg("BUS", 0, 14), leg("TRAM", 15, 25))
        assertEquals(SmartRouting.Change.State.Tight, SmartRouting.changes(late, t0, walkModel = WalkModel.PRIOR, extra = 0.0).single().state)
    }

    @Test fun sameTripIsAThroughRun() {
        val sameTrip = route("C", leg("BUS", 0, 10, tripId = "t1"), leg("BUS", 11, 20, tripId = "t1"))
        assertEquals(SmartRouting.Change.State.ThroughRun, SmartRouting.changes(sameTrip, t0, walkModel = WalkModel.PRIOR, extra = 0.0).single().state)
    }

    @Test fun ownRecordIsShownFromThreeObservations() {
        fun obs(made: Boolean) = TripLearning.Observation(dateEpoch = 0, key = "k", walk = TransferWalk(0.0), made = made)
        assertNull(TripLearning.ownRecordText("k", listOf(obs(true), obs(false))))
        assertEquals("You made this change 2 of 3 times", TripLearning.ownRecordText("k", listOf(obs(true), obs(false), obs(true))))
        assertEquals("You made this change 2 of 3 times", TripLearning.ownRecordText("k", listOf(obs(true), obs(false), obs(true), obs(false).copy(key = "other"))))
        assertNull(TripLearning.ownRecordText("other", listOf(obs(true))))
    }

    @Test fun moreTimeToChangeNeedsThreeMinutesAndATightFastestChange() {
        val fastest = route("F", leg("BUS", 0, 10), leg("TRAM", 11, 20))
        val suggested = route("S", leg("BUS", 0, 10), leg("TRAM", 16, 25))
        assertTrue(SmartRouting.moreTimeToChange(suggested, fastest))
        // Fastest with enough time: nothing to say.
        val fastestOk = route("O", leg("BUS", 0, 10), leg("TRAM", 16, 25))
        assertFalse(SmartRouting.moreTimeToChange(suggested, fastestOk))
        // Only 2 minutes more: not enough.
        val suggestedClose = route("T", leg("BUS", 0, 10), leg("TRAM", 13, 22))
        assertFalse(SmartRouting.moreTimeToChange(suggestedClose, fastest))
    }
}

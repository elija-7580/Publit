// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.RouteChanges
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import java.time.Instant

/** A change as facts: its state from the minutes and its text. No chance, no percentage. */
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
    private fun change(spare: Double, walk: Int = 180, source: RouteChanges.Change.Source = RouteChanges.Change.Source.Planned,
                       cancelled: Boolean? = null): RouteChanges.Change {
        val departs = t0.plusSeconds(10 * 60L + walk + Math.round(spare * 60))
        val outgoing = Leg(mode = "TRAM", from = stop, to = stop, duration = 9 * 60, startTime = departs,
            endTime = departs.plusSeconds(9 * 60L), cancelled = cancelled)
        return RouteChanges.Change(stopName = "P", incoming = leg("BUS", 0, 10), outgoing = outgoing,
            outgoingIndex = 1, walkSeconds = walk, spareMinutes = spare, source = source)
    }

    private fun route(id: String, vararg legs: Leg) = Itinerary(id = id, duration = 60 * 30, startTime = legs.first().startTime,
        endTime = legs.last().endTime, legs = legs.toList())

    @Test fun stateComesFromTheMinutesLeft() {
        assertEquals(RouteChanges.Change.State.Ok, change(5.0).state)
        assertEquals(RouteChanges.Change.State.Tight, change(1.5).state)
        assertEquals(RouteChanges.Change.State.Tight, change(0.0).state)
        assertEquals(RouteChanges.Change.State.Missed, change(-1.0).state)
    }

    @Test fun cancelledAndThroughRunWin() {
        assertEquals(RouteChanges.Change.State.Cancelled, change(5.0, cancelled = true).state)
        assertEquals(RouteChanges.Change.State.ThroughRun, change(-3.0, source = RouteChanges.Change.Source.ThroughRun).state)
    }

    @Test fun textIsTheMinutesAndTheWalk() {
        assertEquals("6 min to change · 3 min walk", change(3.0, walk = 180).text())
        assertEquals("3 min to change", change(3.0, walk = 0).text())
        assertEquals("Missed: arrives after the next one leaves", change(-1.0).text())
        assertEquals("Cancelled", change(5.0, cancelled = true).text())
        assertEquals("Stay on board", change(5.0, source = RouteChanges.Change.Source.ThroughRun).text())
    }

    @Test fun noChangeTextEverShowsAPercentOrAChance() {
        val states = listOf(change(5.0), change(1.0), change(-1.0), change(5.0, cancelled = true),
            change(5.0, source = RouteChanges.Change.Source.ThroughRun))
        for (c in states) {
            val text = c.text()
            assertFalse(text, text.contains('%'))
            assertFalse(text, text.contains("chance", ignoreCase = true))
        }
    }

    @Test fun liveTimesMoveTheState() {
        // Subway 0-10, the connecting train leaves at 15: 5 min left after the walk (no walk here).
        val plain = route("A", leg("BUS", 0, 10), leg("TRAM", 15, 25))
        assertEquals(RouteChanges.Change.State.Ok, RouteChanges.changes(plain).single().state)
        // A 4 minute walk between them: 1 left.
        val walk = route("W", leg("BUS", 0, 10), leg("WALK", 10, 14), leg("TRAM", 15, 25))
        assertEquals(RouteChanges.Change.State.Tight, RouteChanges.changes(walk).single().state)
        // The bus arrives 4 minutes late (a live time): 1 left.
        val late = route("B", leg("BUS", 0, 14), leg("TRAM", 15, 25))
        assertEquals(RouteChanges.Change.State.Tight, RouteChanges.changes(late).single().state)
    }

    @Test fun sameTripIsAThroughRun() {
        val sameTrip = route("C", leg("BUS", 0, 10, tripId = "t1"), leg("BUS", 11, 20, tripId = "t1"))
        assertEquals(RouteChanges.Change.State.ThroughRun, RouteChanges.changes(sameTrip).single().state)
    }
}

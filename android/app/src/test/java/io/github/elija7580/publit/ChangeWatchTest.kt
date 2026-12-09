// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.ChangeWatch
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.RouteChanges
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** When a change is warned about, from its facts: tight, missed or cancelled, once, and again only when worse. */
class ChangeWatchTest {
    private val t0: Instant = Instant.parse("2026-11-25T18:00:00Z")
    private val stop = Place(name = "P", stopId = "p", lat = 48.2, lon = 16.37)

    /** Arrives at t0, leaves at t0 + [leaveMinutes]; the walk between is [walk] seconds. */
    private fun change(leaveMinutes: Int, walk: Int = 0, cancelled: Boolean? = null, at: Place = stop): RouteChanges.Change {
        val incoming = Leg(mode = "BUS", from = stop, to = at, duration = 600, startTime = t0.minusSeconds(600), endTime = t0,
            tripId = "bus")
        val outgoing = Leg(mode = "TRAM", from = at, to = stop, duration = 600, startTime = t0.plusSeconds(leaveMinutes * 60L),
            endTime = t0.plusSeconds(leaveMinutes * 60L + 600), tripId = "tram", cancelled = cancelled)
        val spare = (leaveMinutes * 60 - walk) / 60.0
        return RouteChanges.Change(stopName = "P", incoming = incoming, outgoing = outgoing, outgoingIndex = 1, walkSeconds = walk, spareMinutes = spare)
    }

    @Test fun aTightChangeIsWarnedAboutOnce() {
        val tight = change(leaveMinutes = 1)
        val due = ChangeWatch.due(listOf(tight), emptyMap(), t0.minusSeconds(600))
        assertEquals(listOf(tight), due)
        val warned = mapOf(ChangeWatch.key(tight) to ChangeWatch.Warned(RouteChanges.Change.State.Tight, 1.0))
        assertTrue(ChangeWatch.due(listOf(tight), warned, t0.minusSeconds(600)).isEmpty())
    }

    @Test fun anOkChangeIsNotWarnedAbout() {
        assertTrue(ChangeWatch.due(listOf(change(leaveMinutes = 10)), emptyMap(), t0.minusSeconds(600)).isEmpty())
    }

    // The same change (same vehicles, same leaving time) with less or more walk: only its minutes left move.

    @Test fun tightBecomingMissedIsWarnedAgain() {
        val before = change(leaveMinutes = 1)
        val warned = mapOf(ChangeWatch.key(before) to ChangeWatch.Warned(RouteChanges.Change.State.Tight, 1.0))
        val missed = change(leaveMinutes = 1, walk = 180)
        assertEquals(RouteChanges.Change.State.Missed, missed.state)
        assertEquals(listOf(missed), ChangeWatch.due(listOf(missed), warned, t0.minusSeconds(600)))
    }

    @Test fun twoMinutesWorseIsWarnedAgainButOneIsNot() {
        val warnedMissed = mapOf(ChangeWatch.key(change(-1)) to ChangeWatch.Warned(RouteChanges.Change.State.Missed, -1.0))
        // Spare -2 (one minute worse): not again. Spare -4 (three minutes worse): again.
        assertTrue(ChangeWatch.due(listOf(change(-1, walk = 60)), warnedMissed, t0.minusSeconds(600)).isEmpty())
        assertEquals(1, ChangeWatch.due(listOf(change(-1, walk = 180)), warnedMissed, t0.minusSeconds(600)).size)
    }

    @Test fun aCancelledChangeIsWarnedAbout() {
        val cancelled = change(leaveMinutes = 10, cancelled = true)
        assertEquals(1, ChangeWatch.due(listOf(cancelled), emptyMap(), t0.minusSeconds(600)).size)
        assertTrue(ChangeWatch.message(cancelled).contains("cancelled"))
    }

    @Test fun aChangeAlreadyGoneIsNotWarnedAbout() {
        assertTrue(ChangeWatch.due(listOf(change(leaveMinutes = 1)), emptyMap(), t0.plusSeconds(120)).isEmpty())
    }

    @Test fun onFootTheWalkLeftDecidesMissed() {
        // Leaves 10 minutes after the arrival; the rider stands 1 km away at 1.3 m/s: a 1000 s walk, more than the time left.
        val c = change(leaveMinutes = 10)
        val away = LatLon(stop.lat + 1000.0 / 111_320.0, stop.lon)
        val now = t0.plusSeconds(60)
        val measured = ChangeWatch.onFoot(c, away, now, 1.3)!!
        assertTrue(measured.spareMinutes < 0)
        assertEquals(RouteChanges.Change.State.Missed, measured.state)
        assertEquals("9 min left for a 17 min walk", ChangeWatch.message(measured, onFoot = true))
        // Standing at the platform: plenty of time.
        val there = ChangeWatch.onFoot(c, LatLon(stop.lat, stop.lon), now, 1.3)!!
        assertEquals(RouteChanges.Change.State.Ok, there.state)
        // Outside the walk: nothing.
        assertNull(ChangeWatch.onFoot(c, away, t0.minusSeconds(600), 1.3))
        assertFalse(ChangeWatch.onFootWindow(c, t0.plusSeconds(15 * 60)))
    }
}

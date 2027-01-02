// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.WidgetPosition
import io.github.elija7580.publit.data.WidgetPosition.Choice
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.StopTime
import io.github.elija7580.publit.data.WidgetDepartures
import java.time.Instant
import io.github.elija7580.publit.location.Fix
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.assertEquals
import org.junit.Test

/**
 * The position of the "Departures nearby" widget (Publit-Android#102): "Location needed" only when
 * access is not granted, never because the background gave no fix.
 */
class WidgetPositionTest {
    private val vienna = LatLon(48.20849, 16.37208)
    private val graz = LatLon(47.07071, 15.4395)

    @Test fun oneShotLocatorAgeLimitsAreExclusive() {
        val now = 4_000_000_000_000L
        fun ago(seconds: Long) = Fix(vienna, 10f, now - seconds * 1_000_000_000L, "last-gps")
        assertTrue(WidgetPosition.fresh(ago(119), now))
        assertFalse(WidgetPosition.fresh(ago(120), now))
        assertEquals(ago(1_799), WidgetPosition.latest(now, null, ago(1_799)))
        assertEquals(null, WidgetPosition.latest(now, ago(1_800), ago(-1)))
        // A load at the deadline does not reset the timestamp of a cached fix.
        assertEquals(null, WidgetPosition.latest(now + 1_000_000_000L, ago(1_799), null))
        assertEquals(ago(1), WidgetPosition.latest(now, ago(900).copy(coordinate = graz), ago(1)))
        assertEquals(ago(90), WidgetPosition.latest(now, ago(90), ago(1).copy(coordinate = LatLon(91.0, 0.0))))
    }

    @Test fun withoutAccessTheWidgetAsksForIt() {
        assertEquals(Choice.NoAccess, WidgetPosition.choose(granted = false, fresh = null, last = null))
    }

    /** Access taken away: a fix or an earlier position that is still around is not used. */
    @Test fun withoutAccessNoPositionIsUsed() {
        assertEquals(Choice.NoAccess, WidgetPosition.choose(granted = false, fresh = vienna, last = graz))
    }

    @Test fun aFixWinsOverTheEarlierPosition() {
        assertEquals(Choice.Use(vienna, fresh = true), WidgetPosition.choose(granted = true, fresh = vienna, last = graz))
    }

    /** The report: access granted, redrawn in the background, no fix. The widget claimed the permission was missing. */
    @Test fun inTheBackgroundTheEarlierPositionIsUsedAndMarked() {
        assertEquals(Choice.Use(graz, fresh = false), WidgetPosition.choose(granted = true, fresh = null, last = graz))
    }

    @Test fun withAccessAndNoPositionTheWidgetWaitsInsteadOfAskingForAccess() {
        assertEquals(Choice.Waiting, WidgetPosition.choose(granted = true, fresh = null, last = null))
    }

    /** A provider can hand out a location without real numbers; that is no position. */
    @Test fun anUnusableFixFallsBack() {
        val broken = LatLon(Double.NaN, 16.0)
        assertEquals(Choice.Use(graz, fresh = false), WidgetPosition.choose(granted = true, fresh = broken, last = graz))
        assertEquals(Choice.Waiting, WidgetPosition.choose(granted = true, fresh = broken, last = LatLon(91.0, 0.0)))
    }

    /** The location switch is off: "Location is off", not "Location needed" and not a tap that cannot help. */
    @Test fun withTheSwitchOffTheWidgetSaysSo() {
        assertEquals(Choice.LocationOff, WidgetPosition.choose(granted = true, fresh = null, last = null, servicesOn = false))
        assertEquals(Choice.Use(graz, fresh = false), WidgetPosition.choose(granted = true, fresh = null, last = graz, servicesOn = false))
        assertEquals(Choice.NoAccess, WidgetPosition.choose(granted = false, fresh = null, last = null, servicesOn = false))
    }

    /** Saved stops need no position, whatever the reason there is none (the favourites part of #102). */
    @Test fun savedStopsAreShownWithoutAnyPosition() {
        for (c in listOf(Choice.NoAccess, Choice.Waiting, Choice.LocationOff)) {
            assertEquals("saved", WidgetPosition.fallback(c, hasSavedStops = true))
        }
        assertEquals("noLocation", WidgetPosition.fallback(Choice.NoAccess, hasSavedStops = false))
        assertEquals("locationOff", WidgetPosition.fallback(Choice.LocationOff, hasSavedStops = false))
        assertEquals("waiting", WidgetPosition.fallback(Choice.Waiting, hasSavedStops = false))
        assertEquals(null, WidgetPosition.fallback(Choice.Use(graz, fresh = true), hasSavedStops = false))
    }

    @Test fun expiredWidgetRowsCannotTakeTheLastSlot() {
        val now = Instant.parse("2026-12-26T10:00:00Z")
        fun row(seconds: Long) = StopTime(Place("Stop", lat = 48.2, lon = 16.37, departure = now.plusSeconds(seconds)),
            "BUS", tripId = "id-$seconds")
        val times = listOf(row(-45), row(-30), row(-29), row(120))
        assertEquals(listOf(row(-29), row(120)), WidgetDepartures.upcoming(times, now).take(2))
    }
}

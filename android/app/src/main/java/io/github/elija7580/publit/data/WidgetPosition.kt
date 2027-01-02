// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.location.Fix
import java.time.Instant

/**
 * Which position the "Departures nearby" widget uses (Publit-Android#102).
 *
 * Android redraws a widget while the app is in the background, and an app whose location access is
 * "only while using the app" gets no position there (Android 10 and later; Publit asks for nothing more).
 * The widget used to answer that with "Location needed", as if the permission were missing. Now that
 * text is left for the case that access really is not granted. With access and no fix, the widget uses
 * a recent position from the last load for under 30 minutes (it is kept in memory only,
 * never written to disk), and otherwise asks for a tap. Pure, unit-tested (`WidgetPositionTest`).
 */
object WidgetPosition {
    sealed interface Choice {
        /** Location access is not granted: the widget says so. */
        data object NoAccess : Choice

        /** Access is granted, but there is no position to use: a tap opens the app, which redraws the widget. */
        data object Waiting : Choice

        /** Access is granted but the phone's location switch is off: a tap would not help, the widget says so. */
        data object LocationOff : Choice

        /** `fresh` is false for the position of an earlier load: distances from it would be wrong, so none are shown. */
        data class Use(val coordinate: LatLon, val fresh: Boolean) : Choice
    }

    /** OneShotLocator: wait for a fresh fix, then allow an older one without displaying distances.
     * Android reports elapsed time since boot, unaffected by clock or time-zone changes. */
    const val WAIT_MS = 8_000L
    private const val FRESH_NANOS = 120L * 1_000_000_000
    private const val USABLE_NANOS = 30L * 60 * 1_000_000_000

    fun fresh(fix: Fix?, now: Long): Boolean =
        fix != null && fix.coordinate.isValid && fix.elapsedNanos > 0 && now - fix.elapsedNanos in 0L until FRESH_NANOS

    fun latest(now: Long, first: Fix?, second: Fix?): Fix? =
        listOfNotNull(first, second)
            .filter { it.coordinate.isValid && it.elapsedNanos > 0 && now - it.elapsedNanos in 0L until USABLE_NANOS }
            .maxByOrNull { it.elapsedNanos }

    fun choose(granted: Boolean, fresh: LatLon?, last: LatLon?, servicesOn: Boolean = true): Choice = when {
        !granted -> Choice.NoAccess
        fresh != null && fresh.isValid -> Choice.Use(fresh, fresh = true)
        last != null && last.isValid -> Choice.Use(last, fresh = false)
        !servicesOn -> Choice.LocationOff
        else -> Choice.Waiting
    }

    /**
     * What the widget shows when it has no position (Publit-Android#102): saved stops need none, so with
     * any it shows their departures, whatever the reason; without them it says why. Pure, unit-tested.
     */
    fun fallback(choice: Choice, hasSavedStops: Boolean): String? = when {
        choice is Choice.Use -> null
        hasSavedStops -> "saved"
        choice is Choice.NoAccess -> "noLocation"
        choice is Choice.LocationOff -> "locationOff"
        else -> "waiting"
    }
}

/** A boarding row has the same lifetime on the nearby and single-stop widgets. */
object WidgetDepartures {
    fun visible(departureMs: Long, nowMs: Long) = departureMs > nowMs - 30_000

    fun upcoming(rows: List<StopTime>, now: Instant = Instant.now()) =
        StopTime.upcoming(rows, now).filter { visible(it.departureTime.toEpochMilli(), now.toEpochMilli()) }
}

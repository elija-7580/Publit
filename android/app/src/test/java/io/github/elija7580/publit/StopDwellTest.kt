// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.StopDwell
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.Instant

/** Arrival and departure apart where the vehicle waits (wish #69, StopDwellTests on iOS). */
class StopDwellTest {
    private val t = Instant.ofEpochSecond(1_800_000_000L)
    private fun stop(arr: Instant?, dep: Instant?) = Place(name = "Linz Hbf", lat = 48.29, lon = 14.29, tz = "Europe/Vienna", arrival = arr, departure = dep)

    @Test fun aWaitOfAMinuteOrMoreShowsBothTimes() {
        assertNotNull(StopDwell.line(stop(t, t.plusSeconds(180))))
    }

    @Test fun aNormalStopAndTheEndsSayNothing() {
        assertNull(StopDwell.line(stop(t, t.plusSeconds(30))))
        assertNull("first stop", StopDwell.line(stop(null, t)))
        assertNull("last stop", StopDwell.line(stop(t, null)))
    }
}

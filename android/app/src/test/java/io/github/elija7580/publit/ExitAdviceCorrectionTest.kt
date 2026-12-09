// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.ExitAdvice
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.Place
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** "Not right?" under "Board at the front" (ExitAdviceTests on iOS): remembered per station, line and direction, on the device only. */
class ExitAdviceCorrectionTest {
    private fun stop(n: Int) = Place(name = "S$n", stopId = "s$n", lat = 48.2 + n * 0.01, lon = 16.37123)
    private fun t(min: Int) = Instant.ofEpochSecond(1_800_000_000L + min * 60)
    private fun leg(mode: String, from: Int, to: Int, line: String? = null, headsign: String? = null) =
        Leg(mode = mode, from = stop(from), to = stop(to), startTime = t(from * 10), endTime = t(to * 10),
            routeShortName = line, headsign = headsign, distance = if (mode == "WALK") 80.0 else null,
            tripId = if (mode == "WALK") null else "$line-$from")

    private val legs = listOf(leg("SUBWAY", 1, 2, "U1", "Leopoldau"), leg("WALK", 2, 2), leg("SUBWAY", 2, 4, "U4", "Heiligenstadt"))

    @Test fun aCorrectionIsRememberedOnThisDevice() {
        val key = ExitAdvice.correctionKey(0, legs)!!
        assertTrue(key, key.endsWith("|Leopoldau|change:U4"))
        assertNotEquals("another direction is another key", key,
            ExitAdvice.correctionKey(0, listOf(leg("SUBWAY", 1, 2, "U1", "Oberlaa")) + legs.drop(1)))
        ExitAdvice.correct(0, legs, ExitAdvice.Part.BACK)
        val a = ExitAdvice.forRide(0, legs)!!
        assertEquals(ExitAdvice.Part.BACK, a.part)
        assertTrue(a.partSaved)
        assertEquals(a, ExitAdvice.firstChange(legs))
        assertNull("not for the other ride", ExitAdvice.forRide(2, legs)?.part)
        // Back to Publit's suggestion: the correction is gone.
        ExitAdvice.correct(0, legs, null)
        assertNull(ExitAdvice.forRide(0, legs)?.part)
    }

    @Test fun busesAndTramsHaveNoKey() {
        assertNull(ExitAdvice.correctionKey(0, listOf(leg("TRAM", 1, 2, "1"), leg("WALK", 2, 2))))
    }
}

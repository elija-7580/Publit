// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.CityPrefix
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The town in front of every stop of a trip is left out only where the whole trip stays there. */
class CityPrefixTest {
    @Test fun viennaTripDropsWien() {
        val p = CityPrefix.common(listOf("Wien Kagraner Platz", "Wien Kagran", "Wien Alte Donau", "Wien Schwedenplatz"))
        assertEquals("Wien", p)
        assertEquals("Kagran", CityPrefix.short("Wien Kagran", p))
        assertEquals("Alte Donau", CityPrefix.short("Wien Alte Donau", p))
    }

    @Test fun genericRestKeepsTown() {
        val p = CityPrefix.common(listOf("Wien Hbf", "Wien Meidling"))
        assertEquals("Wien Hbf", CityPrefix.short("Wien Hbf", p))
        assertEquals("Meidling", CityPrefix.short("Wien Meidling", p))
    }

    @Test fun tripBetweenTownsKeepsNames() {
        assertNull(CityPrefix.common(listOf("Wien Hbf", "St. Pölten Hbf", "Linz Hbf")))
        assertNull(CityPrefix.common(listOf("Wiener Neustadt Hbf", "Wien Meidling")))
    }

    @Test fun commaFormAndTwoWordTown() {
        val p = CityPrefix.common(listOf("München, Marienplatz", "München, Odeonsplatz"))
        assertEquals("Marienplatz", CityPrefix.short("München, Marienplatz", p))
        assertEquals("St. Pölten", CityPrefix.common(listOf("St. Pölten Hbf", "St. Pölten Spratzern")))
        assertNull(CityPrefix.common(listOf("Bad Vöslau Bahnhof", "Bad Ischl Bahnhof")))
    }
}

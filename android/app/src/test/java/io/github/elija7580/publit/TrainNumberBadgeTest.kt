// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.Place
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Test

/** A train whose route has no short name shows its number on the badge, as the map does (HŽPP, owner 2026-12-09). */
class TrainNumberBadgeTest {
    private val at = Place(name = "P", stopId = "p", lat = 45.8, lon = 15.98)
    private val t0 = Instant.parse("2026-12-09T08:00:00Z")
    private fun leg(mode: String, short: String? = null, long: String? = null, number: String? = null) =
        Leg(mode = mode, from = at, to = at, startTime = t0, endTime = t0, routeShortName = short, displayName = long, tripShortName = number)

    @Test
    fun trainWithoutLineNameShowsItsNumber() {
        assertEquals("581", leg("REGIONAL_RAIL", long = "Zagreb – Rijeka", number = "581").lineName)
    }

    @Test
    fun lineNameStillWins() {
        assertEquals("S3", leg("SUBURBAN", short = "S3", number = "1234").lineName)
    }

    @Test
    fun aBusKeepsItsName() {
        assertEquals("Zagreb – Rijeka", leg("BUS", long = "Zagreb – Rijeka", number = "581").lineName)
    }
}

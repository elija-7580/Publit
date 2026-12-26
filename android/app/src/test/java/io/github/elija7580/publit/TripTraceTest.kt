// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.GuideStep
import io.github.elija7580.publit.data.TripTrace
import org.junit.Assert.assertEquals
import org.junit.Test

/** TripTraceTests.swift, same path, stages and positions. */
class TripTraceTest {
    private val line = listOf(LatLon(48.0, 11.0), LatLon(48.0, 11.01), LatLon(48.0, 11.02))

    @Test fun legsBeforeTheLiveOneAreBehindYou() {
        val p = TripTrace.Progress(2, GuideStep.Kind.RIDE, null)
        assertEquals(TripTrace.Parts(line, emptyList()), TripTrace.split(line, 1, p))
        assertEquals(TripTrace.Parts(emptyList(), line), TripTrace.split(line, 3, p))
    }

    @Test fun waitingMeansTheRideHasNotStarted() {
        val p = TripTrace.Progress(1, GuideStep.Kind.WAIT, LatLon(48.0, 11.015))
        assertEquals(emptyList<LatLon>(), TripTrace.split(line, 1, p).done)
    }

    @Test fun arrivedMeansEverythingIsBehindYou() {
        val p = TripTrace.Progress(1, GuideStep.Kind.ARRIVE, null)
        assertEquals(emptyList<LatLon>(), TripTrace.split(line, 1, p).ahead)
    }

    @Test fun splitsTheLiveLegWhereYouAre() {
        val p = TripTrace.Progress(0, GuideStep.Kind.WALK, LatLon(48.0001, 11.015))
        val parts = TripTrace.split(line, 0, p)
        assertEquals(3, parts.done.size)
        assertEquals(2, parts.ahead.size)
        assertEquals(11.015, parts.done.last().lon, 1e-6)
        assertEquals(48.0, parts.done.last().lat, 1e-6)
        assertEquals(parts.done.last(), parts.ahead.first())
    }

    @Test fun aFixFarFromTheLineSaysNothing() {
        val p = TripTrace.Progress(0, GuideStep.Kind.WALK, LatLon(48.01, 11.015))
        assertEquals(TripTrace.Parts(emptyList(), line), TripTrace.split(line, 0, p))
    }
}

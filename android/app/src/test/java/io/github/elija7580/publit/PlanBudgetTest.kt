// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.PlanBudget
import io.github.elija7580.publit.data.Reroute
import io.github.elija7580.publit.notify.RerouteNotifier
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** Transitous' allowance for route searches kept in the app (iOS PlanBudgetTests). */
class PlanBudgetTest {
    @Test fun onlyRouteSearchesAndMapVehiclesCount() {
        assertTrue(PlanBudget.isLimited("https://api.transitous.org/api/v6/plan?x=1"))
        assertTrue(PlanBudget.isLimited("https://api.transitous.org/api/v6/map/trips?x=1"))
        assertFalse(PlanBudget.isLimited("https://api.transitous.org/api/v6/stoptimes?x=1"))
    }

    @Test fun aFourthSearchAtTheSameTimeWaits() = runBlocking {
        val b = PlanBudget()
        repeat(3) { b.enter(false) }
        val fourth = async { b.enter(false) }
        delay(400)
        assertEquals(3, b.inFlight())
        b.leave(200)
        fourth.await()
        assertEquals(3, b.inFlight())
    }

    @Test fun extrasLeaveTheRestForThePerson() = runBlocking {
        val b = PlanBudget()
        repeat(7) { b.enter(false); b.leave(200) }
        assertTrue(b.available() < PlanBudget.RESERVE + 1)
        val stop = Reroute.Origin("B", 48.21, 16.3, "b", Instant.EPOCH)
        val extra = async {
            RerouteNotifier.search(listOf(stop)) {
                b.enter(PlanBudget.isExtra())
                emptyList()
            }
        }
        delay(400)
        assertEquals(0, b.inFlight())
        extra.cancel()
        assertFalse(PlanBudget.isExtra())
        b.enter(PlanBudget.isExtra())
        assertEquals(1, b.inFlight())
    }

    @Test fun refusedByServerEmptiesTheCount() = runBlocking {
        val b = PlanBudget()
        b.enter(false); b.leave(429)
        assertTrue(b.available() <= 0.1)
    }

    @Test fun aCancelledSearchStillGivesItsPlaceBack() = runBlocking {
        val b = PlanBudget()
        repeat(3) { b.enter(false) }
        // The 4th search is waiting; the person starts a new one, so it is cancelled inside its finally.
        val job = launch {
            try { delay(10_000) } finally { b.leave(null) }
        }
        delay(100)
        job.cancel()
        job.join()
        assertEquals(2, b.inFlight())
    }
}

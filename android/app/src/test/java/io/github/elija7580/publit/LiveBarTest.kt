// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.LiveBar
import io.github.elija7580.publit.data.Place
import io.github.elija7580.publit.data.SavedTrip
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import io.github.elija7580.publit.data.TripStore
import io.github.elija7580.publit.data.PlanResponse
import io.github.elija7580.publit.data.TransitousClient
import java.io.File
import org.junit.Rule
import org.junit.rules.TemporaryFolder
import java.time.Instant

/**
 * The bar above the tabs (iOS `LiveTripBar`, build 99): hiding it holds for a trip that is not started;
 * a started trip always shows, so it can be ended from the bar.
 */
class LiveBarTest {
    private val t0: Instant = Instant.parse("2026-11-25T18:00:00Z")
    private val stop: Place = Place(name = "P", lat = 48.2, lon = 16.37)

    private fun saved(id: String): SavedTrip {
        val ride: Leg = Leg(mode = "SUBWAY", from = stop, to = stop, duration = 600, startTime = t0, endTime = t0.plusSeconds(600))
        val route: Itinerary = Itinerary(id = id, duration = 600, startTime = t0, endTime = t0.plusSeconds(600), legs = listOf(ride))
        return SavedTrip(id = id, itinerary = route, fromName = "A", toName = "B", savedAt = t0)
    }

    @get:Rule val folder = TemporaryFolder()

    private fun fixture(name: String) = TransitousClient().json.decodeFromString(
        PlanResponse.serializer(), File("../../Tests/Fixtures/$name.json").readText())

    // WalkTripMatchTests.testANewWalkIsNotAnOldSavedWalk
    @Test fun walksWithoutIdsMatchOnlyTheSameWalk() {
        val store = TripStore(folder.root)
        val old = fixture("plan_direct_modes").direct.first { it.legs.first().mode == "WALK" }
        assertEquals("", old.id)
        val saved = store.save(old, "Annenheim", "Somewhere")
        val fresh = old.copy(startTime = old.startTime.plusSeconds(86400), endTime = old.endTime.plusSeconds(86400))
        assertNull(store.saved(fresh))
        org.junit.Assert.assertNotEquals(saved.id, store.save(fresh, "Here", "There").id)
        assertEquals(saved.id, store.saved(old)?.id)
    }

    // TransitEnhancementTests: overlap, five-day lead, arrival grace and removal.
    @Test fun manuallyStartedTripWinsEvenFiveDaysAhead() {
        val store = TripStore(folder.root)
        val route = fixture("plan").itineraries.first()
        val a = store.save(route, "A", "B")
        val b = store.save(route.copy(id = "later", legs = emptyList(),
            startTime = route.startTime.plusSeconds(3600), endTime = route.endTime.plusSeconds(3600)), "C", "D")
        assertNull(store.current(a.startTime.minusSeconds(1860)))
        assertEquals(a.id, store.current(a.startTime.minusSeconds(600))?.id)
        assertEquals(a.id, store.current(a.endTime.plusSeconds(240))?.id)
        assertEquals(a.id, store.current(b.startTime.minusSeconds(60))?.id)
        assertEquals(b.id, store.current(a.endTime.plusSeconds(600))?.id)
        assertNull(store.current(b.endTime.plusSeconds(600)))
        store.start(b.id)
        assertEquals(b.id, store.current(a.startTime)?.id)
        assertEquals(b.id, TripStore(folder.root).current(b.startTime.minusSeconds(5 * 86400))?.id)
        assertEquals(b.id, store.current(b.endTime.plusSeconds(300))?.id)
        assertNull(store.current(b.endTime.plusSeconds(301)))
        store.remove(b.id)
        assertEquals(a.id, store.current(a.startTime)?.id)
    }

    @Test fun changingAndRemovingTripsOnlyAffectsThePreviousSession() {
        val store = TripStore(folder.root)
        store.applySync(listOf(saved("a"), saved("b")))
        store.start("a")
        assertNull(store.state.value.previousFor("a"))
        assertEquals("a", store.state.value.previousFor("b")?.id)
        store.start("b")
        assertEquals(false, store.trip("a")?.followLive)
        store.stop("a")
        store.remove("a")
        assertEquals("b", store.state.value.activeId)
        assertEquals(true, store.trip("b")?.followLive)
        store.stop("b")
        assertNull(store.state.value.activeId)
        assertEquals(false, store.trip("b")?.followLive)
    }

    private val trip: SavedTrip = saved("one")

    @Test fun showsTheBarsTrip() {
        assertEquals(trip, LiveBar.shown(trip, activeId = null, hiddenId = ""))
        assertNull(LiveBar.shown(null, activeId = null, hiddenId = ""))
    }

    @Test fun hiddenByHandStaysHidden() {
        assertNull(LiveBar.shown(trip, activeId = null, hiddenId = "one"))
        // Another trip is started: this one is still hidden.
        assertNull(LiveBar.shown(trip, activeId = "other", hiddenId = "one"))
    }

    @Test fun hidingOneTripDoesNotHideTheNext() {
        val next: SavedTrip = saved("two")
        assertEquals(next, LiveBar.shown(next, activeId = null, hiddenId = "one"))
    }

    @Test fun aStartedTripAlwaysShows() {
        // Hidden before it was started: it shows again while it runs.
        assertEquals(trip, LiveBar.shown(trip, activeId = "one", hiddenId = "one"))
        assertEquals(trip, LiveBar.shown(trip, activeId = "one", hiddenId = ""))
    }

    @Test fun endedFromTheBarItIsGone() {
        // The X on a started trip hides the bar for this trip and ends the trip: nothing is started any more.
        assertNull(LiveBar.shown(trip, activeId = null, hiddenId = "one"))
    }
}

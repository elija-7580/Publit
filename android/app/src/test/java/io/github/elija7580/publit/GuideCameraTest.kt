// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.*
import io.github.elija7580.publit.ui.GuideCamera
import io.github.elija7580.publit.ui.MapCamera
import java.time.Instant
import org.junit.Assert.*
import org.junit.Test

class GuideCameraTest {
    private val t = Instant.ofEpochSecond(1_791_360_000)
    private val home = Place("Home", lat = 48.1300, lon = 11.5500)
    private val a = Place("Harras", lat = 48.1180, lon = 11.5370)
    private val goal = Place("Office", lat = 48.1450, lon = 11.5900)
    private val walk = Leg("WALK", home, a, 300, t, t.plusSeconds(300))
    private val bus = Leg("BUS", a, goal, 840, t.plusSeconds(360), t.plusSeconds(1200), routeShortName = "62")
    private val route = Itinerary("test", 1200, t, bus.endTime, legs = listOf(walk, bus))
    private val stage = GuideStep(GuideStep.Kind.WALK, 0)
    private val here = home.coordinate

    @Test fun walkFrameFromRouteChangePointsTests() {
        val frame = GuideCamera.choose(route, stage, false, here, 33.0, false) as MapCamera.Fit
        assertTrue(here in frame.points)
        assertTrue(a.coordinate in frame.points)
        assertTrue((GuideCamera.choose(route, stage.copy(legIndex = 7), false, null, null, false) as MapCamera.Fit).points.isEmpty())
    }

    @Test fun followOnlyOnCurrentWalkAndResumeAfterPan() {
        fun camera(pan: Boolean, heading: Double? = null) = GuideCamera.choose(route, stage, true, here, heading, pan)
        assertEquals(MapCamera.Follow(here, 90.0), camera(false, 90.0))
        assertEquals(MapCamera.Hold, camera(true, 90.0))
        assertEquals(MapCamera.Around(here, 300.0), camera(false))
        val overview = GuideCamera.choose(route, null, true, here, 90.0, true) as MapCamera.Fit
        assertTrue(goal.coordinate in overview.points)
        assertEquals(MapCamera.Around(a.coordinate, 400.0),
            GuideCamera.choose(route, GuideStep(GuideStep.Kind.WAIT, 1), true, here, 90.0, true))
    }

    @Test fun overviewAfterPreviewUsesLiveStageForTrace() {
        val live = 2
        var selection = GuideCamera.Selection(0, live)
        assertEquals(0, selection.picked)
        selection = GuideCamera.Selection(null, live)
        assertTrue(selection.overview)
        assertEquals(live, selection.picked ?: live)
        val now = GuideCamera.Selection(live, live)
        assertFalse(now.overview)
        assertNull(now.picked)
    }

    @Test fun showOnMapAfterPanningAPreviewFitsTheWalkAgain() {
        fun camera(pan: Boolean) = GuideCamera.choose(route, stage, false, here, 90.0, pan)
        val initial = camera(false)
        assertTrue(initial is MapCamera.Fit)
        assertEquals(MapCamera.Hold, camera(true))
        assertEquals(initial, camera(false))
    }

    @Test fun detourRefreshesOnTargetOrCellChangeOnly() {
        val key = GuideCamera.detourKey(here, a.coordinate)
        assertEquals(key, GuideCamera.detourKey(LatLon(48.13001,11.55), a.coordinate))
        assertNotEquals(key, GuideCamera.detourKey(LatLon(48.1305,11.55), a.coordinate))
        assertNotEquals(key, GuideCamera.detourKey(here, goal.coordinate))
    }
}

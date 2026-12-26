// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.ChangeGuide
import io.github.elija7580.publit.data.PlanResponse
import io.github.elija7580.publit.data.TransitousClient
import io.github.elija7580.publit.data.WalkManeuver.Kind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** StationViewsTests.swift, using the same recorded Transitous plans. */
class ChangeGuideTest {
    @Test fun changeGuideForEveryChange() {
        val decoder = TransitousClient().json
        val kinds = setOf(Kind.STAIRS, Kind.STAIRS_UP, Kind.STAIRS_DOWN, Kind.ELEVATOR, Kind.LEVEL_UP, Kind.LEVEL_DOWN)
        var checked = 0
        for (name in listOf("plan", "plan_muc", "plan_park_ride")) {
            val response = decoder.decodeFromString(PlanResponse.serializer(), File("../../Tests/Fixtures/$name.json").readText())
            assertTrue(name, response.itineraries.isNotEmpty())
            for (route in response.itineraries) {
                val rides = route.legs.indices.filter { route.legs[it].isTransit }
                rides.firstOrNull()?.let { assertNull(ChangeGuide.before(route, it)) }
                for (i in rides.drop(1)) {
                    val guide = checkNotNull(ChangeGuide.before(route, i))
                    assertTrue(guide.path.size >= 2)
                    assertTrue(guide.headline.contains("→"))
                    assertEquals(guide.stairs == 0, guide.isStepFree)
                    assertTrue(guide.steps.all { it.kind in kinds || it.exitNote != null })
                    assertTrue(guide.frame!!.second >= 250)
                    checked++
                }
            }
        }
        assertTrue(checked > 0)
    }

    @Test fun changeGuideDefaultsToOn() {
        assertTrue(ChangeGuide.DEFAULT)
        assertEquals("stationChangeGuide", ChangeGuide.KEY)
    }
}

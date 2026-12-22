// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.PlanKind
import io.github.elija7580.publit.data.PlatformWalk
import io.github.elija7580.publit.data.StationLevels
import io.github.elija7580.publit.data.StationPlan
import io.github.elija7580.publit.data.StationPlanItem
import io.github.elija7580.publit.data.StationPlans
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** #443, same cases as iOS StationPlanTests. */
class StationPlanTest {
    @Test fun levelTagForms() {
        assertEquals(listOf(0.0), StationLevels.parse("0"))
        assertEquals(listOf(-1.0, 0.0), StationLevels.parse("-1;0"))
        assertEquals(listOf(0.0, 1.0, 2.0), StationLevels.parse("0-2"))
        assertEquals(listOf(-2.0, -1.0), StationLevels.parse("-2--1"))
        assertEquals(listOf(1.5), StationLevels.parse("1.5;x"))
        assertEquals("-1", StationLevels.name(-1.0))
        assertEquals(listOf(-1.0), StationLevels.parse("1e20-1e20;Infinity;NaN;-1"))
    }

    @Test fun osmTagsBecomePlanItems() {
        val at = LatLon(48.1966, 16.3385)
        assertEquals("1/2", StationPlans.item("w1", at, mapOf("railway" to "platform", "ref" to "1;2"))?.label)
        assertEquals("A", StationPlans.item("n2", at, mapOf("railway" to "subway_entrance", "ref" to "A"))?.label)
        assertEquals(listOf(-2.0, -1.0, 0.0), StationPlans.item("n3", at, mapOf("highway" to "elevator", "level" to "-2;-1;0"))?.levels)
        assertEquals(PlanKind.ESCALATOR, StationPlans.item("w4", at, mapOf("highway" to "steps", "conveying" to "forward"))?.kind)
        assertNull(StationPlans.item("w5", at, mapOf("highway" to "steps")))
        assertEquals(PlanKind.STAIRS, StationPlans.item("w6", at, mapOf("highway" to "steps", "tunnel" to "yes"))?.kind)
    }

    private val p1 = StationPlanItem("w1", PlanKind.PLATFORM, LatLon(48.1966, 16.3385), "1", listOf(0.0))
    private val u3 = StationPlanItem("w2", PlanKind.PLATFORM, LatLon(48.1960, 16.3385), "U3", listOf(-2.0))
    private val stairs = StationPlanItem("w3", PlanKind.STAIRS, LatLon(48.1963, 16.3385), null, listOf(-2.0, -1.0, 0.0))
    private val lift = StationPlanItem("n4", PlanKind.ELEVATOR, LatLon(48.1963, 16.3400), null, listOf(-2.0, 0.0))

    @Test fun wayTakesTheNearestConnectionAndLiftsWhenStepFree() {
        val plan = StationPlan(listOf(p1, u3, stairs, lift))
        assertEquals(listOf(0.0, -1.0, -2.0), plan.levels)
        val quick = plan.way(p1, u3, false)
        assertEquals(stairs, quick.via)
        assertEquals(66.7 * PlatformWalk.DETOUR, quick.meters, 3.0)
        val stepFree = plan.way(p1, u3, true)
        assertEquals(lift, stepFree.via)
        assertTrue(stepFree.meters > quick.meters)
    }

    @Test fun wayWithoutLiftSaysSo() {
        val plan = StationPlan(listOf(p1, u3, stairs))
        val way = plan.way(p1, u3, true)
        assertNull(way.via)
        assertTrue(way.missingConnection)
        assertFalse(StationPlan.connects(StationPlanItem("x", PlanKind.STAIRS, p1.coordinate, null, listOf(-1.0, 0.0)), -2.0, 0.0))
        assertEquals(listOf("1", "U3"), plan.platforms.map { it.label })
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit

import io.github.elija7580.publit.data.*
import java.io.File
import org.junit.Assert.*
import org.junit.Test

class DirectModeTest {
    @Test fun walkBikeAndCarFromStreetComparisonTests() {
        val fixture = File("../../Tests/Fixtures/plan_direct_modes.json").readText()
        val plan = TransitousClient().json.decodeFromString(PlanResponse.serializer(), fixture)
        val rows = StreetComparison.from(plan.direct)
        assertEquals(listOf("WALK", "BIKE", "CAR"), rows.map { it.mode })
        assertTrue(rows[2].duration < rows[1].duration)
        assertNotNull(rows[0].distance)
        assertEquals(listOf("walking", "bicycling", "driving"), rows.map { DirectionsApp.travelMode(it.mode) })
    }
}

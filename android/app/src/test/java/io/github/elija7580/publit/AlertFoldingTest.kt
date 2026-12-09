// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit

import io.github.elija7580.publit.data.Alert
import io.github.elija7580.publit.data.Alerts
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Wish #64: many alerts at a big station fold behind "Show all alerts" (as iOS AlertFoldingTests). */
class AlertFoldingTest {
    private fun alerts(n: Int) = (0 until n).map { Alert(headerText = "Alert $it") }

    @Test fun fewAlertsShowInFull() {
        assertEquals(2, Alerts.folded(alerts(2), showsAll = false).size)
        assertEquals(3, Alerts.folded(alerts(3), showsAll = false).size)
        assertFalse(Alerts.needsFolding(alerts(3)))
    }

    @Test fun manyAlertsFoldToTheFirstTwo() {
        val many = alerts(9)
        assertTrue(Alerts.needsFolding(many))
        assertEquals(listOf("Alert 0", "Alert 1"), Alerts.folded(many, showsAll = false).map { it.headerText })
        assertEquals(9, Alerts.folded(many, showsAll = true).size)
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.home

import io.github.elija7580.publit.data.StopNotice
import io.github.elija7580.publit.data.StopNoticeGroup
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HomeAlertsTest {
    private fun notice(header: String, url: String? = null) = StopNotice(header = header, description = "", url = url, ai = false)

    @Test
    fun theAlertsSectionShowsOnlyWhenASavedStopHasNotices() {
        assertFalse(HomeSection.SAVED_ALERTS in HomeRules.sections(HomeFacts()))
        val shown = HomeRules.sections(HomeFacts(savedAlerts = true))
        assertTrue(HomeSection.SAVED_ALERTS in shown)
        assertEquals(HomeSection.SAVED_ALERTS, shown.first())
        assertTrue(shown.indexOf(HomeSection.SAVED_ALERTS) < shown.indexOf(HomeSection.NEARBY))
    }

    @Test
    fun alertsComeBeforeSavedStopsAndNearby() {
        val shown = HomeRules.sections(HomeFacts(savedAlerts = true, savedStops = 1))
        assertEquals(listOf(HomeSection.SAVED_ALERTS, HomeSection.SAVED_STOPS, HomeSection.NEARBY), shown)
    }

    @Test
    fun aSecondStopOfTheSameAgencyJoinsItsGroupAndASharedNoticeShowsOnce() {
        val groups = listOf(
            StopNoticeGroup("gt-a", "Agency A", listOf(notice("Works", "https://x"), notice("Closed"))),
            StopNoticeGroup("gt-b", "Agency B", listOf(notice("Other"))),
            StopNoticeGroup("gt-a", "Agency A", listOf(notice("Works", "https://x"), notice("Detour"))),
        )
        val merged = HomeRules.byAgency(groups)
        assertEquals(listOf("gt-a", "gt-b"), merged.map { it.operatorGlobalId })
        assertEquals(listOf("Works", "Closed", "Detour"), merged.first().notices.map { it.header })
    }
}

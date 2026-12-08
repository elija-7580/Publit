// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui.home

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.StopGroup
import org.junit.Assert.assertEquals
import org.junit.Test

class HomeRulesTest {
    private fun group(id: String, distance: Double?, stopIds: List<String> = listOf(id)) =
        StopGroup(id = id, name = id, coordinate = LatLon(47.0, 15.0), stopIds = stopIds, departures = emptyList(), distance = distance)

    @Test
    fun nothingSavedAndNothingNearShowsOnlyTheFixedSections() {
        assertEquals(listOf(HomeSection.NEARBY, HomeSection.WHERE_TO, HomeSection.STOP_SEARCH), HomeRules.sections(HomeFacts()))
    }

    @Test
    fun everySectionInTheOrderOfTheTopToBottomList() {
        val all = HomeFacts(needsLocation = true, nextTrip = true, validTickets = 2, savedStops = 1, usualRoutes = true, savedOther = 3)
        assertEquals(
            listOf(HomeSection.LOCATION, HomeSection.NEXT_TRIP, HomeSection.TICKETS_NOW, HomeSection.SAVED_STOPS, HomeSection.USUAL_ROUTES,
                HomeSection.NEARBY, HomeSection.WHERE_TO, HomeSection.SAVED_OTHER, HomeSection.STOP_SEARCH),
            HomeRules.sections(all),
        )
    }

    @Test
    fun locationCardLeadsWhenLocationIsNeeded() {
        assertEquals(HomeSection.LOCATION, HomeRules.sections(HomeFacts(needsLocation = true)).first())
    }

    @Test
    fun ticketsSectionNeedsAValidTicket() {
        assertEquals(false, HomeRules.sections(HomeFacts(validTickets = 0)).contains(HomeSection.TICKETS_NOW))
        assertEquals(true, HomeRules.sections(HomeFacts(validTickets = 1)).contains(HomeSection.TICKETS_NOW))
    }

    @Test
    fun nearbyKeepsStopsWithin500MetresNearestFirstAndAtMostThree() {
        val groups = listOf(group("far", 900.0), group("b", 300.0), group("none", null), group("a", 100.0),
            group("c", 450.0), group("d", 50.0), group("saved", 20.0))
        val near = HomeRules.nearbyStops(groups, savedStopIds = setOf("saved"))
        assertEquals(listOf("d", "a", "b"), near.map { it.id })
    }

    @Test
    fun aStopWithASavedPlatformIsSaved() {
        val platform = group("g1", 80.0, stopIds = listOf("p1", "p2"))
        assertEquals(true, HomeRules.isSaved(platform, setOf("p2")))
        assertEquals(0, HomeRules.nearbyStops(listOf(platform), savedStopIds = setOf("p2")).size)
    }
}

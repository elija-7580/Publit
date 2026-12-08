// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

/**
 * The five tabs of the tab bar, in order: Home, Trips, Map, Tickets, Profile. Each id is the route of the tab's first
 * screen and is what deep links, the guided tour and the release story name a tab by.
 */
enum class PublitTab(val id: String) {
    HOME("home"), TRIPS("trips"), MAP("map"), TICKETS("tickets"), PROFILE("profile");

    companion object {
        /**
         * The tab of an id. An id from before the five tabs (nearby, plan, saved) or an unknown one is Home, because
         * Nearby, the planner's "Where to?" and Saved live on Home now.
         */
        fun of(id: String?): PublitTab = entries.firstOrNull { it.id == id } ?: HOME
    }
}

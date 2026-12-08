// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.home

import io.github.elija7580.publit.data.SavedTrip
import io.github.elija7580.publit.data.StopGroup
import io.github.elija7580.publit.data.StopNoticeGroup
import java.time.Instant

/** The sections of Home, in the order they show, top to bottom. */
enum class HomeSection { LOCATION, SAVED_ALERTS, NEXT_TRIP, TICKETS_NOW, SAVED_STOPS, USUAL_ROUTES, NEARBY, WHERE_TO, SAVED_OTHER, STOP_SEARCH }

/** What Home has to show, counted. A section that needs something only shows when that something is there. */
data class HomeFacts(
    /** Location is not allowed yet, or is switched off: the card that asks for it leads. */
    val needsLocation: Boolean = false,
    /** A saved stop has notices (their agencies are listed under Alerts for saved stops). */
    val savedAlerts: Boolean = false,
    val nextTrip: Boolean = false,
    val validTickets: Int = 0,
    val savedStops: Int = 0,
    /** Usual routes are listed, or the list could not be loaded (then the section says so). */
    val usualRoutes: Boolean = false,
    /** Saved lines, connections and places (the ones that are not stops, Home or Work). */
    val savedOther: Int = 0,
)

object HomeRules {
    /**
     * The sections to show, in order. Where to, Nearby and the stop search always show: Nearby holds its own
     * empty state (and the location and loading states) when there is nothing near.
     */
    fun sections(f: HomeFacts): List<HomeSection> = buildList {
        if (f.needsLocation) add(HomeSection.LOCATION)
        if (f.savedAlerts) add(HomeSection.SAVED_ALERTS)
        if (f.nextTrip) add(HomeSection.NEXT_TRIP)
        if (f.validTickets > 0) add(HomeSection.TICKETS_NOW)
        if (f.savedStops > 0) add(HomeSection.SAVED_STOPS)
        if (f.usualRoutes) add(HomeSection.USUAL_ROUTES)
        add(HomeSection.NEARBY)
        add(HomeSection.WHERE_TO)
        if (f.savedOther > 0) add(HomeSection.SAVED_OTHER)
        add(HomeSection.STOP_SEARCH)
    }

    /**
     * The notices of several saved stops, one group per agency: the groups of one agency are merged, and a notice that
     * two stops both give is shown once.
     */
    fun byAgency(groups: List<StopNoticeGroup>): List<StopNoticeGroup> =
        groups.groupBy { it.operatorGlobalId }.map { (agency, parts) ->
            val notices = parts.flatMap { it.notices }.distinctBy { listOf(it.header, it.description, it.url.orEmpty()) }
            StopNoticeGroup(operatorGlobalId = agency, operatorName = parts.first().operatorName, notices = notices)
        }

    /**
     * The trip Home shows: the trip being followed while it has not ended, else the soonest saved trip that has not
     * started yet.
     */
    fun nextTrip(trips: List<SavedTrip>, activeId: String?, now: Instant): SavedTrip? {
        val followed = trips.firstOrNull { it.id == activeId && it.endTime >= now }
        return followed ?: trips.filter { it.startTime > now }.minByOrNull { it.startTime }
    }

    /**
     * The stops Home lists under Nearby: within [maxMeters] of the phone, not a saved stop, nearest first, at most
     * [limit]. A stop without a distance is not near.
     */
    fun nearbyStops(groups: List<StopGroup>, savedStopIds: Set<String>, maxMeters: Double = 500.0, limit: Int = 3): List<StopGroup> =
        groups.filter { g -> g.distance != null && g.distance <= maxMeters && !isSaved(g, savedStopIds) }
            .sortedBy { it.distance }
            .take(limit)

    /** A stop is saved when its id, or one of the platform ids it groups, is a saved stop's id. */
    fun isSaved(group: StopGroup, savedStopIds: Set<String>): Boolean =
        group.id in savedStopIds || group.stopIds.any { it in savedStopIds }
}

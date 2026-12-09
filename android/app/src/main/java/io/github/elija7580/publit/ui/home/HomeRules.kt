// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.home

import io.github.elija7580.publit.data.StopGroup
import io.github.elija7580.publit.data.StopNoticeGroup

/** The sections of Home, in the order they show, top to bottom: Alerts, Saved stops, Nearby. */
enum class HomeSection { SAVED_ALERTS, SAVED_STOPS, NEARBY }

/** What Home has to show, counted. A section that needs something only shows when that something is there. */
data class HomeFacts(
    /** A saved stop has notices (their agencies are listed under Alerts for saved stops). */
    val savedAlerts: Boolean = false,
    val savedStops: Int = 0,
)

object HomeRules {
    /** The sections to show, in order. Nearby always shows: it holds its own location, loading and empty states. */
    fun sections(f: HomeFacts): List<HomeSection> = buildList {
        if (f.savedAlerts) add(HomeSection.SAVED_ALERTS)
        if (f.savedStops > 0) add(HomeSection.SAVED_STOPS)
        add(HomeSection.NEARBY)
    }

    /**
     * The notices of several saved stops, one group per agency: the groups of one agency are merged, and a notice that
     * two stops both give is shown once.
     */
    fun byAgency(groups: List<StopNoticeGroup>): List<StopNoticeGroup> =
        groups.groupBy { it.operatorGlobalId }.map { (agency, parts) ->
            val notices = io.github.elija7580.publit.data.TransitGraphMapping.distinctNotices(parts.flatMap { it.notices })
            StopNoticeGroup(operatorGlobalId = agency, operatorName = parts.first().operatorName, notices = notices)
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

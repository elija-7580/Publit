// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import java.time.Duration
import java.time.Instant

/** Where a fixed ride stands against the clock and the live data. */
enum class DueState {
    /** Not yet due, or live data is in: the live rules decide. */
    UPCOMING,
    /** Its time has passed with no live data: said at once ("was due … no live data"). */
    OVERDUE,
    /** No live data for 15 minutes past its time, or the rider has walked away from the stop. */
    MISSED,
}

/**
 * The trip tracking rules of the MAUI `JourneyMonitor`, as pure functions: a fixed ride is never replaced without the
 * rider's choice; a trip ends by position (with Undo) or 2 hours after its planned arrival ("Tracking stopped"); a fixed
 * ride with no live data is missed only 15 minutes after its time, or once the rider has walked away; the get-off
 * reminder is one per ride, sent only when the alighting stop is the next one, and only while the rider has it on.
 */
object TrackingRules {
    val TRACKING_CAP: Duration = Duration.ofHours(2)
    val MISSED_GRACE: Duration = Duration.ofMinutes(15)
    val FIXED_LEAD: Duration = Duration.ofMinutes(30)

    /** Mode names of the planner (MOTIS) that are fixed rides: trains, ferries and planes. */
    private val FIXED_MODES = setOf(
        "RAIL", "HIGHSPEED_RAIL", "LONG_DISTANCE", "NIGHT_RAIL", "REGIONAL_RAIL", "REGIONAL_FAST_RAIL", "FERRY", "AIRPLANE",
    )

    /** A train, ferry or plane is fixed; any other ride is fixed when its next departure is 30 minutes or more away. */
    fun isFixed(mode: String, departure: Instant, now: Instant): Boolean =
        mode.uppercase() in FIXED_MODES || Duration.between(now, departure) >= FIXED_LEAD

    /** A fixed ride is never replaced on the rider's behalf. */
    fun mayReplaceAutomatically(fixed: Boolean): Boolean = !fixed

    /** Tracking ends this long after the planned arrival, unless the rider arrives first or ends it. */
    fun trackingStopsAt(plannedArrival: Instant): Instant = plannedArrival.plus(TRACKING_CAP)

    fun isTrackingOver(now: Instant, plannedArrival: Instant): Boolean = !now.isBefore(trackingStopsAt(plannedArrival))

    /** The due state of a fixed ride. Live data in, or a ride not yet due, is [DueState.UPCOMING]. */
    fun dueState(due: Instant, now: Instant, hasLiveData: Boolean, walkedAway: Boolean): DueState = when {
        hasLiveData || now.isBefore(due) -> DueState.UPCOMING
        walkedAway || !now.isBefore(due.plus(MISSED_GRACE)) -> DueState.MISSED
        else -> DueState.OVERDUE
    }

    /** The get-off reminder: one per ride, only when the alighting stop is the next one, and only while it is on. */
    fun shouldSendGetOff(alightingIsNextStop: Boolean, alreadySent: Boolean, enabled: Boolean): Boolean =
        enabled && alightingIsNextStop && !alreadySent
}

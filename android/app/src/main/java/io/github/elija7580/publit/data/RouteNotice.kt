// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import java.time.Duration
import java.time.temporal.ChronoUnit

/** Travel time remaining after the actual transfer walk. A broken change takes precedence. */
data class RouteNotice(val stop: String, val buffer: Int) {
    val missed get() = buffer < 0
    val message get() = when {
        missed -> L10n.f("Change at %@ no longer works", stop)
        buffer == 0 -> L10n.f("Very tight change at %@", stop)
        else -> L10n.f("Tight change at %@ (%lld min)", stop, buffer)
    }

    companion object {
        fun first(route: Itinerary): RouteNotice? {
            var previous: Leg? = null
            var walk = 0L
            var tight: RouteNotice? = null
            for (leg in route.legs) {
                if (!leg.isTransit) { walk += leg.duration; continue }
                val incoming = previous
                if (incoming != null && !SmartRouting.isThroughRun(incoming, leg)) {
                    val left = Duration.between(incoming.endTime, leg.startTime).seconds - walk
                    val buffer = Math.floorDiv(left, 60L).toInt()
                    if (left < 0) return RouteNotice(incoming.to.name, buffer)
                    if (tight == null && buffer < 3 && incoming.realTime &&
                        incoming.endTime > incoming.scheduledEnd.plusSeconds(59)) {
                        tight = RouteNotice(incoming.to.name, buffer)
                    }
                }
                previous = leg
                walk = 0
            }
            return tight
        }

        fun days(route: Itinerary, zone: String? = route.legs.lastOrNull()?.to?.tz) =
            ChronoUnit.DAYS.between(Fmt.localDay(route.startTime, zone), Fmt.localDay(route.endTime, zone))
    }
}

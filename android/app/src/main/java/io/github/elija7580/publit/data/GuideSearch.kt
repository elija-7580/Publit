// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.LatLon
import java.time.Instant

/** A change is reachable only from the arrival stop and after the incoming vehicle arrives. */
data class GuideSearch(val from: LatLon, val time: Instant?, val name: String?) {
    companion object {
        fun start(here: LatLon?, incoming: Leg?): GuideSearch? =
            if (incoming != null) GuideSearch(incoming.to.coordinate, incoming.endTime, incoming.to.name)
            else here?.let { GuideSearch(it, null, null) }

        suspend fun routes(client: TransitousClient, origin: GuideSearch, destination: LatLon, options: RouteOptions) =
            PlanBudget.extra {
                client.plan(origin.from, destination, origin.time, false, options.maxWalkMinutes * 60, options = options).itineraries
            }
    }
}

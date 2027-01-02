// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.LatLon
import java.time.Instant
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

/** A change is reachable only from the arrival stop and after the incoming vehicle arrives. */
data class GuideSearch(val from: LatLon, val time: Instant?, val name: String?) {
    companion object {
        fun start(here: LatLon?, incoming: Leg?): GuideSearch? =
            if (incoming != null) GuideSearch(incoming.to.coordinate, incoming.endTime, incoming.to.name)
            else here?.let { GuideSearch(it, null, null) }

        /** A dropped extra must not leave the card loading. Cancelling the screen still cancels the search. */
        internal suspend fun request(load: suspend () -> List<Itinerary>): List<Itinerary> = try {
            PlanBudget.extra { load() }
        } catch (e: kotlinx.coroutines.CancellationException) {
            currentCoroutineContext().ensureActive()
            throw java.io.IOException("No allowance for an extra search", e)
        }

        suspend fun routes(client: TransitousClient, origin: GuideSearch, destination: Place, options: RouteOptions) =
            request {
                client.plan(origin.from, destination.coordinate, origin.time, false, options.maxWalkMinutes * 60,
                    options = options, toStop = destination.stopId).itineraries
            }
    }
}

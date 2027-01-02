// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.GuideStep
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.Leg

internal object GuideCamera {
    // The overview frames the whole route, but its markers and progress always come from the live stage.
    class Selection(shown: Int?, live: Int) {
        val overview = shown == null
        val picked = shown?.takeUnless { it == live }
    }

    // Match the refresh cells of LiveTripView. Include the exact destination even on the same street.
    fun detourKey(from: LatLon, to: LatLon) =
        Triple(to, Math.round(from.lat * 2000), Math.round(from.lon * 2000))

    fun frame(leg: Leg) = leg.mapPath + listOf(leg.from.coordinate, leg.to.coordinate)

    fun choose(route: Itinerary, stage: GuideStep?, live: Boolean, tracking: LatLon?, heading: Double?,
               panned: Boolean, detour: Leg? = null): MapCamera {
        if (stage == null) return MapCamera.Fit(route.legs.flatMap(::frame))
        val leg = route.legs.getOrNull(stage.legIndex) ?: return MapCamera.Fit(emptyList())
        return when (stage.kind) {
            GuideStep.Kind.ARRIVE -> MapCamera.Around(leg.to.coordinate, 300.0)
            GuideStep.Kind.WAIT -> MapCamera.Around(leg.from.coordinate, 400.0)
            GuideStep.Kind.RIDE -> MapCamera.Fit(frame(leg))
            GuideStep.Kind.WALK -> when {
                panned -> MapCamera.Hold
                !live || tracking == null -> MapCamera.Fit(frame(detour ?: leg))
                heading != null -> MapCamera.Follow(tracking, heading)
                else -> MapCamera.Around(tracking, 300.0)
            }
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.data.WalkManeuver.Kind

/** The way between two platforms, in walking order (iOS StationGuide.swift). */
internal class ChangeGuide private constructor(
    val arriving: Leg,
    val departing: Leg,
    val path: List<LatLon>,
    val walkSeconds: Int,
    val steps: List<WalkManeuver>,
) {
    val stairs = steps.count { it.kind in stairKinds }
    val isStepFree get() = stairs == 0
    val isSamePlatform get() = walkSeconds < 30 && arriving.to.coordinate.distanceTo(departing.from.coordinate) < 25
    val fromLabel get() = label(arriving.to, arriving)
    val toLabel get() = label(departing.from, departing)
    val headline get() = "$fromLabel → $toLabel"

    private fun label(stop: Place, leg: Leg) =
        TransitLabels.clean(stop.track)?.let { PlatformWord.long(it, leg.mode) } ?: stop.name

    /** Frame only the station, even while the rider is far away. At least about 250 metres. */
    val frame: Pair<LatLon, Double>? by lazy {
        val points = (path + arriving.to.coordinate + departing.from.coordinate).filter { it.isValid }
        if (points.isEmpty()) return@lazy null
        val south = points.minOf { it.lat }
        val north = points.maxOf { it.lat }
        val west = points.minOf { it.lon }
        val east = points.maxOf { it.lon }
        val center = LatLon((south + north) / 2, (west + east) / 2)
        val height = LatLon(south, center.lon).distanceTo(LatLon(north, center.lon))
        val width = LatLon(center.lat, west).distanceTo(LatLon(center.lat, east))
        center to maxOf(250.0, height * 1.8, width * 1.8)
    }

    companion object {
        const val KEY = "stationChangeGuide"
        const val DEFAULT = true
        private val stairKinds = setOf(Kind.STAIRS, Kind.STAIRS_UP, Kind.STAIRS_DOWN)
        private val stationKinds = stairKinds + setOf(Kind.ELEVATOR, Kind.LEVEL_UP, Kind.LEVEL_DOWN)

        fun before(route: Itinerary, index: Int): ChangeGuide? {
            val departing = route.legs.getOrNull(index)?.takeIf { it.isTransit } ?: return null
            val previous = (index - 1 downTo 0).firstOrNull { route.legs[it].isTransit } ?: return null
            val arriving = route.legs[previous]
            val walks = route.legs.subList(previous + 1, index)
            val routes = walks.map(::WalkRoute)
            val path = routes.flatMap { it.path }.filter { it.isValid }.takeIf { it.size >= 2 }
                ?: listOf(arriving.to.coordinate, departing.from.coordinate)
            val steps = routes.flatMap { it.maneuvers }.filter { it.kind in stationKinds || it.exitNote != null }
            return ChangeGuide(arriving, departing, path, walks.sumOf { it.duration }, steps)
        }
    }
}

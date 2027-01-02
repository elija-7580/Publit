// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.LatLon
import kotlin.math.cos

/** The pale part of the live route behind the traveller and the coloured part ahead (iOS TripTrace). */
object TripTrace {
    data class Progress(val legIndex: Int, val kind: GuideStep.Kind, val point: LatLon?)
    data class Parts(val done: List<LatLon>, val ahead: List<LatLon>)

    const val MAX_OFFSET_METERS = 300.0

    fun split(points: List<LatLon>, legIndex: Int, at: Progress): Parts {
        if (legIndex < at.legIndex || at.kind == GuideStep.Kind.ARRIVE) return Parts(points, emptyList())
        val p = at.point
        if (legIndex > at.legIndex || at.kind == GuideStep.Kind.WAIT || points.size < 2 || p == null || !p.isValid)
            return Parts(emptyList(), points)

        // Project onto each segment in local metres. Keep the first hit on a tie, including repeated
        // vertices. Interpolate directly in degrees to avoid dividing by the longitude scale at a pole.
        val mx = 111_320 * cos(Math.toRadians(p.lat))
        val my = 110_540.0
        var distance2 = Double.POSITIVE_INFINITY
        var segment = -1
        var fraction = 0.0
        for (i in 0 until points.lastIndex) {
            val a = points[i]
            val b = points[i + 1]
            val x = (a.lon - p.lon) * mx
            val y = (a.lat - p.lat) * my
            val dx = (b.lon - a.lon) * mx
            val dy = (b.lat - a.lat) * my
            val length2 = dx * dx + dy * dy
            val t = if (length2 > 0) (-(x * dx + y * dy) / length2).coerceIn(0.0, 1.0) else 0.0
            val qx = x + t * dx
            val qy = y + t * dy
            val d2 = qx * qx + qy * qy
            if (d2 < distance2) {
                segment = i
                fraction = t
                distance2 = d2
            }
        }
        if (segment < 0 || distance2 > MAX_OFFSET_METERS * MAX_OFFSET_METERS) return Parts(emptyList(), points)
        val a = points[segment]
        val b = points[segment + 1]
        val hit = LatLon(a.lat + fraction * (b.lat - a.lat), a.lon + fraction * (b.lon - a.lon))
        return Parts(points.subList(0, segment + 1) + hit, listOf(hit) + points.subList(segment + 1, points.size))
    }
}

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.LatLon
import java.util.Locale

/**
 * Walks that come up from an underground station (StationExits on iOS). The signed exit numbers ("Take exit B2") came
 * from OpenStreetMap through the public Overpass servers; Publit calls no server but ours, so they are gone and only
 * these rules stay for the boarding hint ([ExitAdvice]).
 */
object StationExits {
    /** The walk after a ride that ends underground, unless it only changes to another underground platform. */
    fun leavesUnderground(legs: List<Leg>, i: Int): Boolean {
        if (i <= 0 || i >= legs.size || legs[i].isTransit) return false
        val walk = legs[i]; val before = legs[i - 1]
        if (!before.isTransit) return false
        val levels = walk.steps.orEmpty().flatMap { listOf(it.fromLevel, it.toLevel) }.filterNotNull()
        val startsBelow = (levels.firstOrNull() ?: 0.0) < 0
        if (!startsBelow && before.mode != "SUBWAY") return false
        if (levels.isNotEmpty() && startsBelow) return levels.any { it >= 0 }
        val next = legs.getOrNull(i + 1)
        if (next != null && next.mode == "SUBWAY" && (walk.distance ?: Double.MAX_VALUE) < 250) return false
        return true
    }

    /** The station area a "Not right?" correction is kept for (about 100 m). */
    fun areaKey(p: LatLon) = String.format(Locale.ROOT, "%.3f,%.3f", p.lat, p.lon)
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import kotlin.math.abs
import kotlin.math.cos

/**
 * "Front of the train" (ExitAdvice.swift on iOS): where to ride, worked out per trip from where the walk after the
 * ride leaves the platform or, at a change, where the next train leaves. The exit numbers ("Exit B2") came from the
 * public Overpass servers and are gone (Publit calls no server but ours).
 */
data class ExitAdvice(val part: Part? = null, val forChange: Boolean = false,
                      /** The user corrected the part ("Not right?") for this station, line and direction. */
                      val partSaved: Boolean = false) {
    enum class Part(val key: String) { FRONT("front"), MIDDLE("middle"), BACK("back");
        companion object { fun of(key: String?) = entries.firstOrNull { it.key == key } } }

    /** "Board at the front": before the ride. */
    val boardText: String? get() = when (part) {
        Part.FRONT -> L10n.t("Board at the front"); Part.MIDDLE -> L10n.t("Board in the middle"); Part.BACK -> L10n.t("Board at the back"); null -> null
    }

    /** Why that part: "Closest to your next train", "Closest to the way out". */
    val reason: String? get() = when {
        part == null -> null
        forChange -> L10n.t("Closest to your next train")
        else -> L10n.t("Closest to the way out")
    }

    val isEmpty get() = part == null

    /** "Front of the train", for a line that already names the ride. */
    val partText: String? get() = when (part) {
        Part.FRONT -> L10n.t("Front of the train"); Part.MIDDLE -> L10n.t("Middle of the train"); Part.BACK -> L10n.t("Back of the train"); null -> null
    }

    /** One short line: "Front of the train". */
    val short: String? get() = partText

    companion object {
        val stationModes = setOf("SUBWAY", "METRO", "HIGHSPEED_RAIL", "LONG_DISTANCE", "REGIONAL_RAIL", "REGIONAL_FAST_RAIL", "NIGHT_RAIL", "RAIL", "SUBURBAN")
        const val END_BAND = 25.0
        const val MIDDLE_BAND = 10.0
        const val MAX_REACH = 400.0
        const val PLATFORM_REACH = 250.0

        fun applies(ride: Leg) = ride.isTransit && ride.mode in stationModes

        /** The advice for the ride at `index`, or null when there is nothing to say. `corrected`: with the user's own
         *  "Not right?" correction for this station, line and direction (false: what Publit works out). */
        fun forRide(index: Int, legs: List<Leg>, corrected: Boolean = true): ExitAdvice? {
            val ride = legs.getOrNull(index)?.takeIf(::applies) ?: return null
            var forChange = false
            var target: LatLon? = null
            val walk = legs.getOrNull(index + 1)
            if (walk != null && !walk.isTransit) {
                val route = WalkRoute(walk)
                if (!StationExits.leavesUnderground(legs, index + 1)) forChange = legs.getOrNull(index + 2)?.isTransit == true
                target = leavesPlatform(route)
                if (target == null && forChange) target = legs[index + 2].from.coordinate
            } else if (walk != null && walk.isTransit) {
                forChange = true
                target = walk.from.coordinate
            }
            var advice = ExitAdvice(target?.let { part(ride, it) }, forChange)
            if (corrected) correctionKey(index, legs)?.let(ExitAdviceCorrections::get)?.let { advice = advice.copy(part = it, partSaved = true) }
            return if (advice.isEmpty) null else advice
        }

        /** The advice for the trip's first change, for the route list. */
        fun firstChange(legs: List<Leg>): ExitAdvice? {
            for (i in legs.indices) {
                if (!legs[i].isTransit) continue
                if (legs.drop(i + 1).none { it.isTransit }) return null
                forRide(i, legs)?.takeIf { it.forChange && it.part != null }?.let { return it }
            }
            return null
        }

        /** Whether the ride at `index` is followed by a change in the station (not a walk out of it). */
        private fun changesAfter(index: Int, legs: List<Leg>): Boolean {
            val next = legs.getOrNull(index + 1) ?: return false
            if (next.isTransit) return true
            return legs.getOrNull(index + 2)?.isTransit == true && !StationExits.leavesUnderground(legs, index + 1)
        }

        /** What a correction is remembered for (ExitAdvice.correctionKey on iOS): the station (about 100 m), the line,
         *  its direction, and the next line at a change or the walk's destination (about 1 km). */
        fun correctionKey(index: Int, legs: List<Leg>): String? {
            val ride = legs.getOrNull(index)?.takeIf(::applies) ?: return null
            val next = legs.getOrNull(index + 1)
            val target = when {
                next == null -> ""
                next.isTransit -> "change:" + next.lineName
                changesAfter(index, legs) -> "change:" + legs[index + 2].lineName
                else -> String.format(java.util.Locale.ROOT, "%.2f,%.2f", next.to.coordinate.lat, next.to.coordinate.lon)
            }
            return listOf(StationExits.areaKey(ride.to.coordinate), ride.lineName, ride.headsign ?: "", target).joinToString("|")
        }

        /** Remembers the part the user says is right (null: back to Publit's suggestion), on this device only. */
        fun correct(index: Int, legs: List<Leg>, to: Part?) {
            val key = correctionKey(index, legs) ?: return
            ExitAdviceCorrections.set(key, to)
        }

        /** Where the walk leaves the platform: its first stairs, escalator or lift. Without one, nothing: which way
         *  the walk heads mostly says where the destination lies, and that made nearly every hint "at the front"
         *  (review, Dec 2026). Then only the next train counts. */
        fun leavesPlatform(route: WalkRoute): LatLon? {
            val level = setOf(WalkManeuver.Kind.STAIRS_UP, WalkManeuver.Kind.STAIRS_DOWN, WalkManeuver.Kind.STAIRS,
                WalkManeuver.Kind.ELEVATOR, WalkManeuver.Kind.LEVEL_UP, WalkManeuver.Kind.LEVEL_DOWN)
            return route.maneuvers.firstOrNull { it.kind in level }?.takeIf { it.along <= PLATFORM_REACH }?.coordinate
        }

        /** Which part of the train stops nearest `target`, along the direction of travel from the end of the ride's shape. */
        fun part(ride: Leg, target: LatLon): Part? {
            val stop = ride.to.coordinate
            val path = ride.legGeometry?.let { io.github.elija7580.publit.core.Polyline.decode(it.points, it.precision) }.orEmpty()
            if (path.size < 2) return null
            // Where the train stops on its shape, not the shape's last point: some shapes run on past the stop and
            // jump back to it, which turned front and back around (NS, Publit#289).
            val arrival = PathGeometry.firstPass(stop, path) ?: PathGeometry.length(path)
            if (arrival <= 20) return null
            val before = PathGeometry.point(maxOf(0.0, arrival - 120), path) ?: return null
            val end = PathGeometry.point(arrival, path) ?: path.last()
            if (before.distanceTo(end) <= 10) return null
            val heading = PathGeometry.bearing(before, end)
            val d = stop.distanceTo(target)
            if (d > MAX_REACH || d < MIDDLE_BAND) return null
            val ahead = d * cos(Math.toRadians(PathGeometry.turn(heading, PathGeometry.bearing(stop, target))))
            return when {
                ahead >= END_BAND -> Part.FRONT
                ahead <= -END_BAND -> Part.BACK
                abs(ahead) <= MIDDLE_BAND -> Part.MIDDLE
                else -> null
            }
        }
    }
}

/** Parts of the train the user said are right ("Not right?"), on the device only: correction key → part. */
object ExitAdviceCorrections {
    const val KEY = "correctedTrainParts"
    @Volatile var prefs: android.content.SharedPreferences? = null
    /** Without preferences (tests): kept in memory. */
    private val memory = java.util.concurrent.ConcurrentHashMap<String, String>()
    /** Bumped on every change, so screens redraw. */
    val version = kotlinx.coroutines.flow.MutableStateFlow(0)

    private fun all(): Map<String, String> = prefs?.getString(KEY, null)?.let { text ->
        runCatching { kotlinx.serialization.json.Json.parseToJsonElement(text).let { e ->
            (e as kotlinx.serialization.json.JsonObject).mapValues { (it.value as kotlinx.serialization.json.JsonPrimitive).content } } }.getOrNull()
    } ?: if (prefs == null) memory else emptyMap()

    fun get(key: String): ExitAdvice.Part? = ExitAdvice.Part.of(all()[key])

    @Synchronized fun set(key: String, part: ExitAdvice.Part?) {
        val p = prefs
        if (p == null) { if (part == null) memory.remove(key) else memory[key] = part.key }
        else {
            val next = all().toMutableMap().apply { if (part == null) remove(key) else put(key, part.key) }
            p.edit().putString(KEY, kotlinx.serialization.json.JsonObject(next.mapValues { kotlinx.serialization.json.JsonPrimitive(it.value) }).toString()).apply()
        }
        version.value += 1
    }
}

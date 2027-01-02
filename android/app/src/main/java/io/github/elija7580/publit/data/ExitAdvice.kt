// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import kotlin.math.abs
import kotlin.math.sin

/**
 * "Front of the train · Exit B2" (ExitAdvice.swift on iOS): where to ride and which way out, worked out per trip
 * from where the walk after the ride leaves the platform or, at a change, where the next train leaves.
 * The exit numbers come from OpenStreetMap (`StationExits.load`); before they arrive only the part is said.
 */
data class ExitAdvice(val part: Part? = null, val door: String? = null, val forChange: Boolean = false,
                      /** The user corrected the part ("Not right?") for this station, line and direction. */
                      val partSaved: Boolean = false,
                      /** The exit is the one the user picked for this station and destination ("Your exit"). */
                      val doorSaved: Boolean = false) {
    enum class Part(val key: String) { FRONT("front"), MIDDLE("middle"), BACK("back");
        companion object { fun of(key: String?) = entries.firstOrNull { it.key == key } } }

    /** "Board at the front": before the ride. */
    val boardText: String? get() = when (part) {
        Part.FRONT -> L10n.t("Board at the front"); Part.MIDDLE -> L10n.t("Board in the middle"); Part.BACK -> L10n.t("Board at the back"); null -> null
    }

    /** Why that part: "Closest to your next train", "Closest to exit B2", "Closest to the way out". */
    val reason: String? get() = when {
        part == null -> null
        forChange -> L10n.t("Closest to your next train")
        door != null -> L10n.f("Closest to exit %@", door)
        else -> L10n.t("Closest to the way out")
    }

    val isEmpty get() = part == null && door == null

    /** "Front of the train", for a line that already names the ride. */
    val partText: String? get() = when (part) {
        Part.FRONT -> L10n.t("Front of the train"); Part.MIDDLE -> L10n.t("Middle of the train"); Part.BACK -> L10n.t("Back of the train"); null -> null
    }

    /** One short line: "Front of the train · Exit B2". */
    val short: String? get() = listOfNotNull(partText, door?.let { L10n.f("Exit %@", it) }).takeIf { it.isNotEmpty() }?.joinToString(" · ")

    companion object {
        val stationModes = setOf("SUBWAY", "METRO", "HIGHSPEED_RAIL", "LONG_DISTANCE", "REGIONAL_RAIL", "REGIONAL_FAST_RAIL", "NIGHT_RAIL", "RAIL", "SUBURBAN")
        /** Metres along the direction of travel; for platforms that are known also as shares of half their length:
         *  the middle third is "middle", the outer quarters are "front" and "back". */
        const val END_BAND = 25.0
        const val MIDDLE_BAND = 10.0
        const val MIDDLE_SHARE = 1.0 / 3
        const val END_SHARE = 0.5
        /** A platform turned further than this from the direction of travel belongs to another line. */
        const val MAX_PLATFORM_TURN = 30.0
        /** Stairs further to the side of the platform's line than this are not its stairs. */
        const val MAX_STAIRS_ASIDE = 30.0
        const val MAX_REACH = 400.0
        const val PLATFORM_REACH = 250.0

        fun applies(ride: Leg) = ride.isTransit && ride.mode in stationModes

        /** The advice for the ride at `index`, or null when there is nothing to say. `corrected`: with the user's own
         *  "Not right?" correction for this station, line and direction (false: what Publit works out).
         *  `platforms`: where a place's platforms come from (tests). */
        fun forRide(index: Int, legs: List<Leg>, corrected: Boolean = true,
                    platforms: (Place) -> List<PlatformOutline> = StationPlatforms::outlines): ExitAdvice? {
            val ride = legs.getOrNull(index)?.takeIf(::applies) ?: return null
            var door: String? = null
            var forChange = false
            var doorSaved = false
            var target: LatLon? = null
            var stairs: LatLon? = null
            var nextTrain: Leg? = null
            val walk = legs.getOrNull(index + 1)
            if (walk != null && !walk.isTransit) {
                val route = WalkRoute(walk)
                val exitManeuver = route.maneuvers.firstOrNull { it.exitRef != null }
                if (StationExits.leavesStation(legs, index + 1)) {
                    door = exitManeuver?.exitRef
                    doorSaved = door != null && StationExits.preferred(walk)?.label == door
                } else forChange = legs.getOrNull(index + 2)?.isTransit == true
                stairs = leavesPlatform(route)
                target = stairs ?: exitManeuver?.coordinate
                if (target == null && forChange) nextTrain = legs[index + 2]
            } else if (walk != null && walk.isTransit) {
                forChange = true
                nextTrain = walk
            }
            val own = if (target != null || nextTrain != null) platforms(ride.to) else emptyList()
            val part = when {
                target != null -> if (misled(stairs, walk?.steps?.firstOrNull()?.fromLevel, own)) null else part(ride, listOf(target), own)
                // Across the platform every door is as good: only an end is worth saying.
                nextTrain != null -> part(ride, middlesOfNext(nextTrain, platforms), own).takeIf { it != Part.MIDDLE }
                else -> null
            }
            var advice = ExitAdvice(part, door, forChange, doorSaved = doorSaved)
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
            return legs.getOrNull(index + 2)?.isTransit == true && !StationExits.leavesStation(legs, index + 1)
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

        /** Remembers the part the user says is right (null: back to Publit's suggestion) and returns the anonymous
         *  report for publit.eu (JSON) when Publit had said something else. */
        fun correct(index: Int, legs: List<Leg>, to: Part?): String? {
            val key = correctionKey(index, legs) ?: return null
            val ride = legs[index]
            val said = forRide(index, legs, corrected = false)
            ExitAdviceCorrections.set(key, to)
            if (to == null || to == said?.part) return null
            fun str(v: String) = kotlinx.serialization.json.JsonPrimitive(v)
            fun round(v: Double) = kotlinx.serialization.json.JsonPrimitive(Math.round(v * 1000) / 1000.0)
            return kotlinx.serialization.json.JsonObject(mapOf(
                "station" to str(ride.to.name), "line" to str(ride.lineName), "headsign" to str(ride.headsign ?: ""),
                "mode" to str(ride.mode), "said" to str(said?.part?.key ?: ""), "right" to str(to.key),
                "change" to kotlinx.serialization.json.JsonPrimitive(said?.forChange ?: changesAfter(index, legs)),
                "lat" to round(ride.to.coordinate.lat), "lon" to round(ride.to.coordinate.lon),
                "platform" to str("android"), "app" to str(io.github.elija7580.publit.BuildConfigInfo.version))).toString()
        }

        /** Where the walk leaves the platform: its first stairs, escalator or lift. Without one, nothing: which way
         *  the walk heads mostly says where the destination lies, and that made nearly every hint "at the front"
         *  (review, Dec 2026). Then only a known exit door or the next train counts. */
        fun leavesPlatform(route: WalkRoute): LatLon? {
            val level = setOf(WalkManeuver.Kind.STAIRS_UP, WalkManeuver.Kind.STAIRS_DOWN, WalkManeuver.Kind.STAIRS,
                WalkManeuver.Kind.ELEVATOR, WalkManeuver.Kind.LEVEL_UP, WalkManeuver.Kind.LEVEL_DOWN)
            return route.maneuvers.firstOrNull { it.kind in level }?.takeIf { it.along <= PLATFORM_REACH }?.coordinate
        }

        /** Whether the walk's first stairs are not the platform's: it starts on another floor, or the stairs are beside
         *  the platform (BER RB24: the router starts above the platform and climbs a stair 54 m to its side). */
        private fun misled(stairs: LatLon?, floor: Double?, platforms: List<PlatformOutline>): Boolean = stairs != null && platforms.any { p ->
            (floor != null && p.level != null && floor != p.level) || (p.aside(stairs) ?: 0.0) > MAX_STAIRS_ASIDE
        }

        /** Whether the feed's stop point can stand for the middle of the train when the platform is not known: metro
         *  trains fill their platform, and the point lies near its middle. On a railway platform it is often at one end,
         *  more than 100 m from the middle (Heerenveen, Leeuwarden, Krems; Publit#289). */
        fun stopIsTheMiddle(ride: Leg) = ride.mode == "SUBWAY"

        /** Whether the ride's advice needs its platform from OpenStreetMap (`StationPlatforms.load`). */
        fun needsPlatform(index: Int, legs: List<Leg>): Boolean {
            val ride = legs.getOrNull(index)?.takeIf(::applies) ?: return false
            val next = legs.getOrNull(index + 1) ?: return false
            if (stopIsTheMiddle(ride)) return false
            if (changesAfter(index, legs)) return true
            val route = WalkRoute(next)
            return leavesPlatform(route) != null || route.maneuvers.any { it.exitRef != null }
        }

        /** Where the next train stands: the middle of its platform. Empty when it is a railway platform nobody mapped. */
        private fun middlesOfNext(next: Leg, platforms: (Place) -> List<PlatformOutline>): List<LatLon> {
            val known = if (applies(next)) platforms(next.from).mapNotNull { it.middle } else emptyList()
            return known.ifEmpty { if (applies(next) && !stopIsTheMiddle(next)) emptyList() else listOf(next.from.coordinate) }
        }

        /** The direction of travel where the train stops, from the last stretch of the ride's shape. */
        fun heading(ride: Leg): Double? {
            val path = ride.legGeometry?.let { io.github.elija7580.publit.core.Polyline.decode(it.points, it.precision) }.orEmpty()
            if (path.size < 2) return null
            // Where the train stops on its shape, not the shape's last point: some shapes run on past the stop and
            // jump back to it, which turned front and back around (NS, Publit#289).
            val arrival = PathGeometry.firstPass(ride.to.coordinate, path) ?: PathGeometry.length(path)
            if (arrival <= 20) return null
            val before = PathGeometry.point(maxOf(0.0, arrival - 120), path) ?: return null
            val end = PathGeometry.point(arrival, path) ?: path.last()
            return if (before.distanceTo(end) <= 10) null else PathGeometry.bearing(before, end)
        }

        /** Which part of the train stops nearest `target`, measured along the direction of travel from the middle of the
         *  platform. Without a platform only a metro's stop point is good enough; otherwise nothing is said. */
        fun part(ride: Leg, target: LatLon, platforms: List<PlatformOutline> = emptyList()): Part? = part(ride, listOf(target), platforms)

        /** With several possible targets or platforms (no track in the data) only what holds for all of them. */
        fun part(ride: Leg, targets: List<LatLon>, platforms: List<PlatformOutline>): Part? {
            if (targets.isEmpty()) return null
            val heading = heading(ride) ?: return null
            val stop = ride.to.coordinate
            val spans = platforms.mapNotNull { it.span(stop, heading) }
            if (spans.isEmpty() && !stopIsTheMiddle(ride)) return null
            val parts = targets.flatMap { target ->
                val d = stop.distanceTo(target)
                val ahead = PathGeometry.ahead(stop, heading, target)
                when {
                    d > MAX_REACH -> listOf(null)
                    // Right where the train stops: nothing worth saying.
                    spans.isEmpty() -> listOf(if (d >= MIDDLE_BAND) partFromStop(ahead) else null)
                    else -> spans.map { partOnPlatform(ahead - it.middle, it.half) }
                }
            }
            return parts.first().takeIf { first -> parts.all { it == first } }
        }

        private fun partFromStop(ahead: Double): Part? = when {
            ahead >= END_BAND -> Part.FRONT
            ahead <= -END_BAND -> Part.BACK
            abs(ahead) <= MIDDLE_BAND -> Part.MIDDLE
            else -> null
        }

        private fun partOnPlatform(ahead: Double, half: Double): Part? = when {
            abs(ahead) <= maxOf(MIDDLE_BAND, half * MIDDLE_SHARE) -> Part.MIDDLE
            abs(ahead) < maxOf(END_BAND, half * END_SHARE) -> null
            else -> if (ahead > 0) Part.FRONT else Part.BACK
        }
    }
}

/** A platform a train may stop at: the ends of its sections ("2A" and "2B" are track 2) and its floor, where mapped. */
data class PlatformOutline(val ends: List<LatLon>, val level: Double? = null) {
    data class Span(val middle: Double, val half: Double)

    /** The two ends furthest apart. */
    private val tips: Pair<LatLon, LatLon>? by lazy { PathGeometry.farthest(ends)?.takeIf { (a, b) -> a.distanceTo(b) in MIN_LENGTH..MAX_LENGTH } }

    val middle: LatLon? get() = tips?.let { (a, b) -> LatLon((a.lat + b.lat) / 2, (a.lon + b.lon) / 2) }

    /** Metres from its line (run on past both ends) to `p`. */
    fun aside(p: LatLon): Double? = tips?.let { (a, b) ->
        a.distanceTo(p) * abs(sin(Math.toRadians(PathGeometry.turn(PathGeometry.bearing(a, b), PathGeometry.bearing(a, p)))))
    }

    /** Its middle and half its length in metres along the direction of travel, seen from the stop point; null when it
     *  lies across that direction. */
    fun span(stop: LatLon, heading: Double): Span? {
        val (a, b) = tips ?: return null
        val turn = abs(PathGeometry.turn(heading, PathGeometry.bearing(a, b)))
        if (minOf(turn, 180 - turn) > ExitAdvice.MAX_PLATFORM_TURN) return null
        val x = PathGeometry.ahead(stop, heading, a)
        val y = PathGeometry.ahead(stop, heading, b)
        return Span((x + y) / 2, abs(x - y) / 2)
    }

    companion object {
        /** Shorter is a mapping fragment, longer two platforms with the same sign. */
        const val MIN_LENGTH = 40.0
        const val MAX_LENGTH = 500.0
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

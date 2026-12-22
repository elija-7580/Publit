package io.github.elija7580.publit.data

import android.content.SharedPreferences
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.sqrt

/**
 * The walk of a change (port of iOS `TransferWalk.swift`): what makes it longer than the router's
 * walking time – lifts, levels, a platform that changed after planning, a station change, big stations.
 */
@Serializable
data class TransferWalk(
    val plannedSeconds: Double,
    val levels: Double = 0.0,
    val elevators: Int = 0,
    val platformChanged: Boolean = false,
    val stationChange: Boolean = false,
    val bigStation: Boolean = false,
    /** Metres from where the router's walk ends to the platform of the track (#427, [PlatformWalk]); in [plannedSeconds]. */
    val platformMeters: Double = 0.0,
) {
    companion object {
        fun of(incoming: Leg, walks: List<Leg>, outgoing: Leg,
               platformMeters: Double = StationPlatforms.extraMeters(incoming, walks, outgoing)): TransferWalk {
            var floors = 0.0; var lifts = 0
            val seen = HashSet<Double>()
            for (s in walks.flatMap { it.steps.orEmpty() }) {
                val a = s.fromLevel; val b = s.toLevel
                if (a != null && b != null) { floors += abs(b - a); seen += a; seen += b }
                if (s.relativeDirection == "ELEVATOR") lifts++
            }
            fun moved(p: Place) = p.track != null && p.scheduledTrack != null && p.track != p.scheduledTrack
            return TransferWalk(walks.sumOf { it.duration }.toDouble() + platformMeters / PlatformWalk.SPEED, floors, lifts,
                moved(incoming.to) || moved(outgoing.from), incoming.to.stationId != outgoing.from.stationId, seen.size >= 3, platformMeters)
        }
    }
}

/** How long changes take this user; "Learn from my trips" moves it (`TripLearning`). */
@Serializable
data class WalkModel(
    val factor: Double = 1.05,
    val perLevel: Double = 10.0,
    val perElevator: Double = 30.0,
    val platformChange: Double = 60.0,
    val stationChange: Double = 30.0,
    val bigStation: Double = 30.0,
    val overhead: Double = 0.0,
    val sigma: Double = 0.10,
    val covariance: List<Double> = PRIOR_COVARIANCE,
    val observations: Int = 0,
) {
    val parameters get() = listOf(factor, perLevel, perElevator, platformChange, stationChange, bigStation, overhead)

    fun expectedSeconds(w: TransferWalk): Double = parameters.zip(features(w)).sumOf { (a, b) -> a * b }

    /** Spread for this walk: the model's own plus how unsure the model still is (x' C x). */
    fun spread(w: TransferWalk): Double {
        val x = features(w); val mid = expectedSeconds(w)
        if (mid <= 0) return sigma
        var v = 0.0
        for (i in 0 until 7) for (j in 0 until 7) v += x[i] * covariance[i * 7 + j] * x[j]
        return sqrt(sigma * sigma + max(0.0, v) / (mid * mid))
    }

    fun samples(w: TransferWalk, extraSeconds: Double = 0.0): DoubleArray {
        val mid = max(0.0, expectedSeconds(w)); val s = spread(w)
        return DoubleArray(Z.size) { mid * exp(s * Z[it]) + extraSeconds }
    }

    companion object {
        val PRIOR_SD = listOf(0.20, 10.0, 30.0, 45.0, 45.0, 30.0, 15.0)
        val PRIOR_COVARIANCE: List<Double> = List(49) { if (it % 8 == 0) PRIOR_SD[it / 7].pow(2) else 0.0 }
        val PRIOR = WalkModel()
        val Z = doubleArrayOf(-1.465, -0.792, -0.366, 0.0, 0.366, 0.792, 1.465)
        const val KEY = "smartWalkModel"
        private val json = Json { ignoreUnknownKeys = true }

        fun features(w: TransferWalk) = listOf(w.plannedSeconds, w.levels, w.elevators.toDouble(),
            if (w.platformChanged) 1.0 else 0.0, if (w.stationChange) 1.0 else 0.0, if (w.bigStation) 1.0 else 0.0, 1.0)

        fun of(p: List<Double>, sigma: Double, covariance: List<Double>, observations: Int) =
            WalkModel(p[0], p[1], p[2], p[3], p[4], p[5], p[6], sigma, covariance, observations)

        /** The learned model when "Learn from my trips" is on and has one, else the general values. */
        fun current(prefs: SharedPreferences? = SmartRouting.prefs): WalkModel {
            val p = prefs ?: return PRIOR
            if (!p.getBoolean(SmartRouting.LEARN_TRIPS, false)) return PRIOR
            return p.getString(KEY, null)?.let { runCatching { json.decodeFromString<WalkModel>(it) }.getOrNull() }
                ?.takeIf { it.covariance.size == 49 } ?: PRIOR
        }

        fun store(prefs: SharedPreferences?, m: WalkModel?) {
            prefs?.edit()?.apply { if (m == null) remove(KEY) else putString(KEY, json.encodeToString(serializer(), m)) }?.apply()
        }
    }
}

/**
 * The minimum time the router keeps for every change (MOTIS `minTransferTime`, minutes; port of iOS `TransferTime`).
 * Without it Transitous plans a change in a minute whenever the stops are close: in Vienna about a third of the
 * U-Bahn → bus changes on a morning test (10 routes, Dec 2026), U1 → 26A at Kagran with the bus leaving one timetable
 * minute after the train. Timetable minutes are rounded down (Wiener Linien plans in 15/30 s steps), so that minute is
 * often 20 s in real life, and the way down from the platform takes longer: the app offered buses one cannot catch.
 */
object TransferTime {
    const val MINIMUM_MINUTES = 2

    /**
     * The router puts its minimum into the walk itself (a 56 m walk lasting exactly 2 min). The app judges changes
     * live with the real walk instead, else a U-Bahn half a minute late would already break the change. Only walks
     * between two rides that last exactly the minimum and have a distance are shortened, to the router's own walking
     * time: distance at [speed], rounded up to whole minutes, at least one. The wait moves to the stop.
     */
    fun natural(it: Itinerary, speed: Double? = null): Itinerary {
        val pace = if ((speed ?: 0.0) > 0.3) speed!! else 1.2
        val padded = MINIMUM_MINUTES * 60
        var changed = false
        val legs = it.legs.mapIndexed { i, l ->
            val d = l.distance
            if (l.mode != "WALK" || l.duration != padded || d == null || d <= 0.0 ||
                it.legs.take(i).none { x -> x.isTransit } || it.legs.drop(i + 1).none { x -> x.isTransit }) return@mapIndexed l
            val walk = max(60, Math.ceil(d / pace / 60).toInt() * 60)
            if (walk >= padded) return@mapIndexed l
            changed = true
            val end = l.startTime.plusSeconds(walk.toLong())
            l.copy(duration = walk, endTime = end, scheduledEndTime = (l.scheduledStartTime ?: l.startTime).plusSeconds(walk.toLong()),
                   to = l.to.copy(arrival = end))
        }
        return if (changed) it.copy(legs = legs) else it
    }
}

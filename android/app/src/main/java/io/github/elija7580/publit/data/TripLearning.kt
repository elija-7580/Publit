package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import java.io.File
import java.time.Instant
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.pow
import kotlin.math.sqrt

/**
 * "Learn from my trips" (port of iOS `TripLearning.swift`), off by default, on the device only.
 * During a started trip the recorder derives per change the real walk, made or missed, the spare time
 * and both delays; location points are never stored. From these a personal walking model is
 * estimated (Bayesian, from [WalkModel.PRIOR]); changes made often also use their own success rate.
 */
object TripLearning {
    const val MAX = 300
    @Volatile var file: File? = null
    private val json = Json { ignoreUnknownKeys = true }
    private var cache: List<Observation>? = null

    val isEnabled get() = SmartRouting.prefs?.getBoolean(SmartRouting.LEARN_TRIPS, false) ?: false

    @Serializable
    data class Observation(val dateEpoch: Long, val key: String, val walk: TransferWalk, val walkSeconds: Double? = null,
                           val made: Boolean, val spareSeconds: Double? = null, val feederDelay: Double = 0.0, val connectionDelay: Double = 0.0)

    /** The time of day a change is learned for: night, weekend, peak or the rest of a working day. */
    fun timeWindow(t: Instant, zone: java.time.ZoneId = java.time.ZoneId.systemDefault()): String {
        val local = t.atZone(zone)
        val h = local.hour
        if (h >= 22 || h < 5) return "n"
        if (local.dayOfWeek == java.time.DayOfWeek.SATURDAY || local.dayOfWeek == java.time.DayOfWeek.SUNDAY) return "e"
        if (h in 6 until 9 || h in 16 until 19) return "p"
        return "w"
    }

    fun key(c: SmartRouting.Change): String {
        val zone = c.incoming.to.tz?.let { runCatching { java.time.ZoneId.of(it) }.getOrNull() } ?: java.time.ZoneId.systemDefault()
        return "${c.incoming.to.stationId}|${c.outgoing.routeId ?: c.outgoing.lineName}|${timeWindow(c.outgoing.scheduledStartTime ?: c.outgoing.startTime, zone)}"
    }

    /** walk = factor·planned + perLevel·levels + perElevator·lifts + platform + station + big station + overhead. */
    fun walkModel(observations: List<Observation>, prior: WalkModel = WalkModel.PRIOR): WalkModel {
        val measured = observations.mapNotNull { o -> o.walkSeconds?.takeIf { it > 0 && it < 3600 }?.let { WalkModel.features(o.walk) to it } }
        if (measured.isEmpty()) return prior
        val n = 7
        val mu0 = prior.parameters
        val precision = DoubleArray(49); val b = DoubleArray(n)
        for (i in 0 until n) { val p = 1 / prior.covariance[i * 8]; precision[i * 8] = p; b[i] = p * mu0[i] }
        for ((x, y) in measured) {
            val expected = maxOf(30.0, mu0.zip(x).sumOf { (a, c) -> a * c })
            val v = (0.25 * expected + 30).pow(2)
            for (i in 0 until n) { b[i] += x[i] * y / v; for (j in 0 until n) precision[i * n + j] += x[i] * x[j] / v }
        }
        val cov = invert(precision, n) ?: return prior
        val bounds = listOf(0.6..2.5, 0.0..120.0, 0.0..300.0, 0.0..300.0, 0.0..300.0, 0.0..300.0, -60.0..240.0)
        val mu = List(n) { i -> (0 until n).sumOf { cov[i * n + it] * b[it] }.coerceIn(bounds[i]) }
        var sumSq = 0.0
        for ((x, y) in measured) { val e = maxOf(30.0, mu.zip(x).sumOf { (a, c) -> a * c }); sumSq += ln(y / e).pow(2) }
        val k0 = 5.0
        val sigma = sqrt((k0 * prior.sigma * prior.sigma + sumSq) / (k0 + measured.size)).coerceIn(0.05, 0.6)
        return WalkModel.of(mu, sigma, cov.toList(), measured.size)
    }

    /** Gauss–Jordan inverse of an n × n matrix (row-major); null if singular. */
    fun invert(m: DoubleArray, n: Int): DoubleArray? {
        val a = m.copyOf(); val inv = DoubleArray(n * n) { if (it % (n + 1) == 0) 1.0 else 0.0 }
        for (col in 0 until n) {
            val pivot = (col until n).maxByOrNull { abs(a[it * n + col]) } ?: return null
            if (abs(a[pivot * n + col]) < 1e-12) return null
            if (pivot != col) for (k in 0 until n) {
                var t = a[pivot * n + k]; a[pivot * n + k] = a[col * n + k]; a[col * n + k] = t
                t = inv[pivot * n + k]; inv[pivot * n + k] = inv[col * n + k]; inv[col * n + k] = t
            }
            val d = a[col * n + col]
            for (k in 0 until n) { a[col * n + k] /= d; inv[col * n + k] /= d }
            for (r in 0 until n) if (r != col) {
                val f = a[r * n + col]
                if (f != 0.0) for (k in 0 until n) { a[r * n + k] -= f * a[col * n + k]; inv[r * n + k] -= f * inv[col * n + k] }
            }
        }
        return inv
    }

    /**
     * The rider's own record of one change, as a fact: "You made this change 4 of 5 times". Shown only from three
     * observations of the same change; below that, null.
     */
    fun ownRecordText(key: String, observations: List<Observation>): String? {
        val same = observations.filter { it.key == key }
        if (same.size < 3) return null
        return L10n.f("You made this change %lld of %lld times", same.count { it.made }, same.size)
    }

    @Synchronized fun observations(): List<Observation> {
        cache?.let { return it }
        val list = file?.let { SavedLists.load(json, Observation.serializer(), it) }.orEmpty()
        cache = list
        return list
    }

    @Synchronized fun add(new: List<Observation>) {
        if (!isEnabled || new.isEmpty()) return
        val list = (observations() + new).takeLast(MAX)
        cache = list
        file?.let { f -> runCatching { f.writeText(json.encodeToString(ListSerializer(Observation.serializer()), list)) } }
        WalkModel.store(SmartRouting.prefs, walkModel(list))
    }

    @Synchronized fun reset() {
        cache = emptyList()
        file?.delete()
        WalkModel.store(SmartRouting.prefs, null)
    }

    /** Follows one started trip through fixes; holds only a few timestamps per change, no track. */
    class Recorder {
        val reached = HashMap<Int, Instant>()
        private val done = HashSet<Int>()

        fun observe(here: LatLon, accuracy: Double, time: Instant, itinerary: Itinerary): List<Observation> {
            if (accuracy < 0 || accuracy > MAX_ACCURACY) return emptyList()
            val out = ArrayList<Observation>()
            SmartRouting.changes(itinerary, time).forEachIndexed { i, c ->
                if (i in done) return@forEachIndexed
                if (c.source == SmartRouting.Change.Source.ThroughRun) { done += i; return@forEachIndexed }
                val d = here.distanceTo(c.outgoing.from.coordinate)
                if (reached[i] == null && time >= c.incoming.endTime.minusSeconds(60) && d <= AT_STOP) reached[i] = time
                val left = c.outgoing.startTime
                val onBoard = time > left.plusSeconds(60) && d > 300 && near(here, c.outgoing, 150.0)
                val stuck = time > left.plusSeconds(300) && d <= 150
                if (!onBoard && !stuck) return@forEachIndexed
                done += i
                val r = reached[i]
                val walk = r?.let { (it.epochSecond - c.incoming.endTime.epochSecond).toDouble() }?.takeIf { it > 0 }
                out += Observation(time.epochSecond, key(c), c.walk ?: TransferWalk(c.walkSeconds.toDouble()), walk, onBoard,
                    r?.let { (left.epochSecond - it.epochSecond).toDouble() },
                    (c.incoming.endTime.epochSecond - c.incoming.scheduledEnd.epochSecond).toDouble(),
                    (c.outgoing.startTime.epochSecond - (c.outgoing.scheduledStartTime ?: c.outgoing.startTime).epochSecond).toDouble())
            }
            return out
        }

        companion object {
            const val AT_STOP = 40.0
            const val MAX_ACCURACY = 35.0

            /** Within [metres] of the leg's path (distance to each segment, flat-earth approximation). */
            fun near(p: LatLon, leg: Leg, metres: Double): Boolean {
                val path = leg.mapPath
                if (path.isEmpty()) return true
                if (path.size == 1) return path[0].distanceTo(p) <= metres
                val k = cos(Math.toRadians(p.lat)) * 111_320.0
                for (s in 0 until path.size - 1) {
                    val ax = (path[s].lon - p.lon) * k; val ay = (path[s].lat - p.lat) * 110_540
                    val bx = (path[s + 1].lon - p.lon) * k; val by = (path[s + 1].lat - p.lat) * 110_540
                    val dx = bx - ax; val dy = by - ay; val len = dx * dx + dy * dy
                    val t = if (len > 0) (-(ax * dx + ay * dy) / len).coerceIn(0.0, 1.0) else 0.0
                    val cx = ax + t * dx; val cy = ay + t * dy
                    if (sqrt(cx * cx + cy * cy) <= metres) return true
                }
                return false
            }
        }
    }
}

/**
 * When to warn about a change (port of iOS `ChangeWatch.swift`), from its facts: a change that is tight, missed or
 * cancelled is warned about once; again only when it gets worse by state (tight to missed) or 2+ minutes less.
 */
object ChangeWatch {
    const val ENABLED = "smartChangeAlerts"
    /** A warning again only when the minutes left dropped by this much more. */
    const val WORSE_MINUTES = 2.0
    private const val WARNED = "changeWatchWarned"

    /** What was last warned about one change: its state and the minutes it had left then. */
    data class Warned(val state: SmartRouting.Change.State, val spareMinutes: Double)

    val isEnabled get() = SmartRouting.prefs?.getBoolean(ENABLED, true) ?: true

    fun key(c: SmartRouting.Change) =
        "${(c.outgoing.scheduledStartTime ?: c.outgoing.startTime).epochSecond}|${c.incoming.to.stationId}|${c.outgoing.tripId ?: c.outgoing.lineName}"

    /** How bad a state is for a warning: tight below missed and cancelled. */
    private fun rank(s: SmartRouting.Change.State) = when (s) {
        SmartRouting.Change.State.Tight -> 1
        SmartRouting.Change.State.Missed, SmartRouting.Change.State.Cancelled -> 2
        else -> 0
    }

    fun due(changes: List<SmartRouting.Change>, warned: Map<String, Warned>, now: Instant) = changes.filter { c ->
        val s = c.state
        if (s == SmartRouting.Change.State.ThroughRun || s == SmartRouting.Change.State.Ok || c.outgoing.startTime <= now) return@filter false
        val last = warned[key(c)] ?: return@filter true
        rank(s) > rank(last.state) || c.spareMinutes <= last.spareMinutes - WORSE_MINUTES
    }

    /** The walk from [now] has to start inside this window (from a minute before the arriving vehicle to two after the leaving one). */
    fun onFootWindow(c: SmartRouting.Change, now: Instant) =
        now >= c.incoming.endTime.minusSeconds(60) && now < c.outgoing.startTime.plusSeconds(120)

    /**
     * On foot between the vehicles: the change measured from here at this pace (m/s), its walk and the minutes left
     * after it. Missed when the walk is longer than the time left. Null outside the walk.
     */
    fun onFoot(c: SmartRouting.Change, here: LatLon, now: Instant, speed: Double): SmartRouting.Change? {
        if (!onFootWindow(c, now) || speed <= 0.2) return null
        val seconds = here.distanceTo(c.outgoing.from.coordinate) * 1.3 / speed
        val spare = (c.outgoing.startTime.epochSecond - now.epochSecond - seconds) / 60.0
        return c.copy(walkSeconds = seconds.toInt(), spareMinutes = spare)
    }

    /**
     * The warning text, with numbers: "Change at X: 5 min to change", "Missed: arrives after the next one leaves",
     * or, on foot and missed, "2 min left for a 3 min walk". Never a chance.
     */
    fun message(c: SmartRouting.Change, onFoot: Boolean = false): String = when (c.state) {
        SmartRouting.Change.State.Cancelled -> L10n.f("Your connection at %@ is cancelled – tap for other routes", c.stopName)
        SmartRouting.Change.State.Missed ->
            if (onFoot) L10n.f("%lld min left for a %lld min walk", Math.round(c.spareMinutes + c.walkSeconds / 60.0).coerceAtLeast(0), c.walkMinutes)
            else "${c.stopName} · ${L10n.t("Missed: arrives after the next one leaves")}"
        else -> L10n.f("Change at %@: %lld min to change", c.stopName, c.minutesToChange)
    }

    /** Stored as "key=STATE:minutes"; older entries (a chance) are unreadable here and drop out. */
    fun warned(): Map<String, Warned> = SmartRouting.prefs?.getStringSet(WARNED, emptySet()).orEmpty().mapNotNull { e ->
        val parts = e.substringAfterLast('=').split(':')
        if (parts.size != 2) return@mapNotNull null
        val state = runCatching { SmartRouting.Change.State.valueOf(parts[0]) }.getOrNull() ?: return@mapNotNull null
        val spare = parts[1].toDoubleOrNull() ?: return@mapNotNull null
        e.substringBeforeLast('=') to Warned(state, spare)
    }.toMap()

    fun markWarned(c: SmartRouting.Change) {
        val w = warned().toMutableMap()
        w[key(c)] = Warned(c.state, c.spareMinutes)
        val kept = w.entries.sortedBy { it.key }.takeLast(100).map { "${it.key}=${it.value.state.name}:${it.value.spareMinutes}" }.toSet()
        SmartRouting.prefs?.edit()?.putStringSet(WARNED, kept)?.apply()
    }
}

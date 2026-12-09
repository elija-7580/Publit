package io.github.elija7580.publit.data

import android.content.SharedPreferences
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import java.time.Instant

/**
 * The changes of a route, as facts: the minutes between the two vehicles, the walk the planner gives, and whether the
 * same vehicle goes on, plus the next vehicle if one is missed. The planner sends no change facts of its own, so the
 * app reads them from the legs; it ranks nothing and learns nothing.
 */
object RouteChanges {
    @Volatile var prefs: SharedPreferences? = null

    /**
     * One change, as facts: the minutes between the two vehicles, the walk, and whether the same vehicle goes on.
     * Nothing here is a chance or a percentage; [state] is decided from the numbers and only sets warnings and colours.
     */
    data class Change(val stopName: String, val incoming: Leg, val outgoing: Leg, val outgoingIndex: Int, val walkSeconds: Int,
                      /** Minutes left after the walk (negative: the walk is longer than the time left). */
                      val spareMinutes: Double, val source: Source = Source.Planned) {
        /** The same vehicle goes on, or a change is planned. */
        enum class Source { Planned, ThroughRun }
        /** What the change says, decided from its numbers and its legs only. */
        enum class State { ThroughRun, Cancelled, Missed, Tight, Ok }

        val isCancelled get() = incoming.cancelled == true || outgoing.cancelled == true || outgoing.from.cancelled == true
        val state: State get() = when {
            source == Source.ThroughRun -> State.ThroughRun
            isCancelled -> State.Cancelled
            spareMinutes < 0 -> State.Missed
            spareMinutes < TIGHT_MINUTES -> State.Tight
            else -> State.Ok
        }
        /** Minutes from the arriving vehicle to the leaving one, the walk included (what riders read as "to change"). */
        val minutesToChange: Long get() = Math.floorDiv(outgoing.startTime.epochSecond - incoming.endTime.epochSecond, 60L).coerceAtLeast(0)
        val walkMinutes: Long get() = Math.round(walkSeconds / 60.0)
        /** What riders read on a change: its minutes, or what its state says. Never a chance or a percentage. */
        fun text(): String = when (state) {
            State.ThroughRun -> L10n.t("Stay on board")
            State.Cancelled -> L10n.t("Cancelled")
            State.Missed -> L10n.t("Missed: arrives after the next one leaves")
            State.Tight, State.Ok -> listOfNotNull(L10n.f("%lld min to change", minutesToChange),
                walkSeconds.takeIf { it > 0 }?.let { L10n.f("%lld min walk", walkMinutes) }).joinToString(" · ")
        }
    }

    /** Under this many minutes left after the walk a change is tight (its own line, not a warning of its own). */
    const val TIGHT_MINUTES = 2.0

    fun changes(it: Itinerary): List<Change> {
        val out = ArrayList<Change>(); val legs = it.legs
        var i = 0
        while (i < legs.size) {
            if (!legs[i].isTransit) { i++; continue }
            var j = i + 1; var walk = 0
            while (j < legs.size && !legs[j].isTransit) { walk += legs[j].duration; j++ }
            if (j >= legs.size) break
            val spare = spareMinutes(legs[i], legs[j], walk)
            val src = if (isThroughRun(legs[i], legs[j])) Change.Source.ThroughRun else Change.Source.Planned
            out += Change(legs[i].to.name, legs[i], legs[j], j, walk, spare, src)
            i = j
        }
        return out
    }

    /** The vehicle goes on as the next leg (same trip). */
    fun isThroughRun(a: Leg, b: Leg) = a.tripId != null && a.tripId == b.tripId

    /** Minutes left after the planner's walk. Live times on the legs (when present) move it, as the planned times do not. */
    fun spareMinutes(incoming: Leg, outgoing: Leg, walkSeconds: Int): Double =
        (outgoing.startTime.epochSecond - incoming.endTime.epochSecond - walkSeconds) / 60.0

    /** The next vehicle that can replace a leg if its change is missed (from the leg's alternatives). */
    data class Backup(val leg: Leg, val arrival: Instant)

    fun backup(leg: Leg): Backup? = leg.alternatives.orEmpty().mapNotNull { alt ->
        val ride = alt.firstOrNull { it.isTransit } ?: return@mapNotNull null
        if (ride.startTime <= leg.startTime.plusSeconds(59) || ride.cancelled == true) null else Backup(ride, alt.lastOrNull()?.endTime ?: ride.endTime)
    }.minByOrNull { it.leg.startTime }

    /**
     * A change still ahead that will not work from the facts: missed or cancelled, or tight on live times.
     * Time to look for another way.
     */
    fun changeAtRisk(it: Itinerary, now: Instant): Change? =
        changes(it).firstOrNull { c ->
            c.outgoing.startTime > now && c.incoming.endTime > now.minusSeconds(120) && when (c.state) {
                Change.State.Missed, Change.State.Cancelled -> true
                Change.State.Tight -> c.incoming.realTime || c.outgoing.realTime
                else -> false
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
    data class Warned(val state: RouteChanges.Change.State, val spareMinutes: Double)

    val isEnabled get() = RouteChanges.prefs?.getBoolean(ENABLED, true) ?: true

    fun key(c: RouteChanges.Change) =
        "${(c.outgoing.scheduledStartTime ?: c.outgoing.startTime).epochSecond}|${c.incoming.to.stationId}|${c.outgoing.tripId ?: c.outgoing.lineName}"

    /** How bad a state is for a warning: tight below missed and cancelled. */
    private fun rank(s: RouteChanges.Change.State) = when (s) {
        RouteChanges.Change.State.Tight -> 1
        RouteChanges.Change.State.Missed, RouteChanges.Change.State.Cancelled -> 2
        else -> 0
    }

    fun due(changes: List<RouteChanges.Change>, warned: Map<String, Warned>, now: Instant) = changes.filter { c ->
        val s = c.state
        if (s == RouteChanges.Change.State.ThroughRun || s == RouteChanges.Change.State.Ok || c.outgoing.startTime <= now) return@filter false
        val last = warned[key(c)] ?: return@filter true
        rank(s) > rank(last.state) || c.spareMinutes <= last.spareMinutes - WORSE_MINUTES
    }

    /** The walk from [now] has to start inside this window (from a minute before the arriving vehicle to two after the leaving one). */
    fun onFootWindow(c: RouteChanges.Change, now: Instant) =
        now >= c.incoming.endTime.minusSeconds(60) && now < c.outgoing.startTime.plusSeconds(120)

    /**
     * On foot between the vehicles: the change measured from here at this pace (m/s), its walk and the minutes left
     * after it. Missed when the walk is longer than the time left. Null outside the walk.
     */
    fun onFoot(c: RouteChanges.Change, here: LatLon, now: Instant, speed: Double): RouteChanges.Change? {
        if (!onFootWindow(c, now) || speed <= 0.2) return null
        val seconds = here.distanceTo(c.outgoing.from.coordinate) * 1.3 / speed
        val spare = (c.outgoing.startTime.epochSecond - now.epochSecond - seconds) / 60.0
        return c.copy(walkSeconds = seconds.toInt(), spareMinutes = spare)
    }

    /**
     * The warning text, with numbers: "Change at X: 5 min to change", "Missed: arrives after the next one leaves",
     * or, on foot and missed, "2 min left for a 3 min walk". Never a chance.
     */
    fun message(c: RouteChanges.Change, onFoot: Boolean = false): String = when (c.state) {
        RouteChanges.Change.State.Cancelled -> L10n.f("Your connection at %@ is cancelled – tap for other routes", c.stopName)
        RouteChanges.Change.State.Missed ->
            if (onFoot) L10n.f("%lld min left for a %lld min walk", Math.round(c.spareMinutes + c.walkSeconds / 60.0).coerceAtLeast(0), c.walkMinutes)
            else "${c.stopName} · ${L10n.t("Missed: arrives after the next one leaves")}"
        else -> L10n.f("Change at %@: %lld min to change", c.stopName, c.minutesToChange)
    }

    /** Stored as "key=STATE:minutes"; older entries (a chance) are unreadable here and drop out. */
    fun warned(): Map<String, Warned> = RouteChanges.prefs?.getStringSet(WARNED, emptySet()).orEmpty().mapNotNull { e ->
        val parts = e.substringAfterLast('=').split(':')
        if (parts.size != 2) return@mapNotNull null
        val state = runCatching { RouteChanges.Change.State.valueOf(parts[0]) }.getOrNull() ?: return@mapNotNull null
        val spare = parts[1].toDoubleOrNull() ?: return@mapNotNull null
        e.substringBeforeLast('=') to Warned(state, spare)
    }.toMap()

    fun markWarned(c: RouteChanges.Change) {
        val w = warned().toMutableMap()
        w[key(c)] = Warned(c.state, c.spareMinutes)
        val kept = w.entries.sortedBy { it.key }.takeLast(100).map { "${it.key}=${it.value.state.name}:${it.value.spareMinutes}" }.toSet()
        RouteChanges.prefs?.edit()?.putStringSet(WARNED, kept)?.apply()
    }
}

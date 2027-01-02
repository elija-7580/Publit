// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import kotlinx.serialization.Serializable
import java.time.Instant

/**
 * "U3 to Barmbek is 6 min late" (#509): decides for a saved or started trip which ride gets a delay message
 * (`DelayAlerts` shows it). Pure, the same rules as iOS `DelayWatch`: a ride still ahead counts with its
 * departure, the one under way with its arrival; live times only. One message per ride, a second one only when the
 * delay grew by the threshold again; in between the shown text follows without a sound and goes once it is not true
 * any more. A cancelled ride is not late, and a ride another message already speaks about (`taken`) gets none.
 */
object DelayWatch {
    const val KEY = "delayAlertMinutes"
    /** Minutes late from which a ride is told; 0 is off. */
    val CHOICES = listOf(0, 3, 5, 10, 15)
    const val DEFAULT_MINUTES = 5

    fun threshold(stored: Int?): Int = stored?.takeIf { it in CHOICES } ?: DEFAULT_MINUTES

    enum class Kind { DEPARTURE, ARRIVAL }

    /** What a message says; a different one means the shown text is out of date. */
    @Serializable
    data class Notice(val kind: Kind, val minutes: Int, val time: ApiInstant, val track: String? = null)

    /** Per ride: the delay the next message is measured against, and what is shown now. */
    @Serializable
    data class Told(val baseline: Int, val shown: Notice? = null)

    sealed interface Action {
        /** A new message, with sound. */
        data class Alert(val key: String, val notice: Notice) : Action
        /** The text of a message still shown, silently. */
        data class Update(val key: String, val notice: Notice) : Action
        data class Remove(val key: String) : Action
    }

    /** `memory` by `key`. */
    data class Outcome(val actions: List<Action>, val memory: Map<String, Told>)

    // Keys

    private fun prefix(tripId: String) = "delay|$tripId|"
    private fun plannedStart(leg: Leg): Instant = leg.scheduledStartTime ?: leg.startTime

    fun key(tripId: String, leg: Leg) = prefix(tripId) + "${leg.tripId ?: leg.lineName}|${leg.from.stationId}|${plannedStart(leg).epochSecond}"

    fun tripIdOf(key: String): String? = key.split("|").let { if (it.size > 2 && it[0] == "delay") it[1] else null }

    // Decision

    /**
     * `taken`: rides (leg indices) another message speaks about. `throughRuns`: rides that go on with the vehicle
     * of the ride before (nobody gets on or off in between).
     */
    fun decide(tripId: String, itinerary: Itinerary, threshold: Int, memory: Map<String, Told>,
               taken: Set<Int> = emptySet(), throughRuns: Set<Int> = emptySet(), now: Instant): Outcome {
        val mine = prefix(tripId)
        val next = memory.filterKeys { !it.startsWith(mine) }.toMutableMap()
        val left = memory.filterKeys { it.startsWith(mine) }.toMutableMap()
        val actions = ArrayList<Action>()
        val rides = itinerary.legs.indices.filter { itinerary.legs[it].isTransit }
        if (threshold > 0) rides.forEachIndexed { n, i ->
            val leg = itinerary.legs[i]
            val id = key(tripId, leg)
            val staysSeated = rides.getOrNull(n + 1)?.let { it in throughRuns } ?: false
            val (told, action) = step(left.remove(id), notice(leg, i in throughRuns, staysSeated, now), threshold, i in taken, id)
            if (told != null) next[id] = told
            if (action != null) actions += action
        }
        // Switched off, or rides the trip no longer has.
        actions += left.filterValues { it.shown != null }.keys.sorted().map { Action.Remove(it) }
        return Outcome(actions, next)
    }

    /** The delay to speak about now; null when there is nothing to claim (gone, cancelled, no live times). */
    private fun notice(leg: Leg, isThroughRun: Boolean, staysSeated: Boolean, now: Instant): Notice? {
        if (!leg.realTime || leg.cancelled == true || leg.endTime <= now) return null
        if (leg.startTime > now) {
            if (isThroughRun || leg.from.cancelled == true) return null
            return Notice(Kind.DEPARTURE, leg.delayMinutes, leg.startTime, TransitLabels.clean(leg.from.track))
        }
        if (staysSeated || leg.to.cancelled == true) return null
        val minutes = Math.round((leg.endTime.epochSecond - leg.scheduledEnd.epochSecond) / 60.0).toInt()
        return Notice(Kind.ARRIVAL, minutes, leg.endTime)
    }

    private fun step(told: Told?, notice: Notice?, threshold: Int, taken: Boolean, key: String): Pair<Told?, Action?> {
        val remove = if (told?.shown != null) Action.Remove(key) else null
        if (notice == null) return told?.copy(shown = null) to remove
        if (taken) {
            if (told == null && notice.minutes < threshold) return null to null
            return Told(maxOf(told?.baseline ?: 0, notice.minutes)) to remove
        }
        if (notice.minutes >= threshold && (told == null || notice.minutes >= told.baseline + threshold))
            return Told(notice.minutes, notice) to Action.Alert(key, notice)
        if (told == null) return null to null
        val baseline = maxOf(0, minOf(told.baseline, notice.minutes))
        if (told.shown == null || notice.minutes <= 0) return Told(baseline) to remove
        return Told(baseline, notice) to (if (told.shown == notice) null else Action.Update(key, notice))
    }

    /** Takes back everything about trips that are deleted, over or ended. */
    fun forget(except: Set<String>, memory: Map<String, Told>): Outcome {
        val (kept, gone) = memory.entries.partition { tripIdOf(it.key) in except }
        return Outcome(gone.filter { it.value.shown != null }.map { it.key }.sorted().map { Action.Remove(it) },
            kept.associate { it.key to it.value })
    }

    // Messages that come first

    /**
     * Rides another message speaks about: both rides of a change at risk or cancelled (`ChangeWatch`, when it watches
     * this trip, or a way offered for that change), all of them once another way was offered because the trip runs
     * late (`Reroute`), and the first ride of a commute already told late or cancelled (`CommuteWatch`).
     */
    fun taken(itinerary: Itinerary, changes: List<SmartRouting.Change>, changeAlerts: Boolean, offer: Reroute.Reason?,
              commutes: List<CommuteSnapshot>, now: Instant): Set<Int> {
        val rides = itinerary.legs.indices.filter { itinerary.legs[it].isTransit }
        val offeredStop = when (offer) {
            is Reroute.Reason.Late -> return rides.toSet()
            is Reroute.Reason.Cancelled -> offer.stop
            is Reroute.Reason.AtRisk -> offer.stop
            null -> null
        }
        val atRisk = changes.filter { c ->
            c.source != SmartRouting.Change.Source.ThroughRun && c.outgoing.startTime > now && (changeAlerts || offeredStop == c.stopName) &&
                (ChangeWatch.isCancelled(c) || (c.chance < ChangeWatch.THRESHOLD && ChangeWatch.gotWorse(c)))
        }.flatMap { c -> listOfNotNull(c.outgoingIndex, rides.lastOrNull { it < c.outgoingIndex }) }
        val commute = rides.firstOrNull()?.takeIf { i ->
            itinerary.legs[i].startTime > now && commutes.any { (it.toldDelay > 0 || it.toldCancelled) && CommuteWatch.sameRide(it, listOf(itinerary)) != null }
        }
        return (atRisk + listOfNotNull(commute)).toSet()
    }

    /** Rides that go on with the vehicle of the ride before. */
    fun throughRuns(changes: List<SmartRouting.Change>): Set<Int> =
        changes.filter { it.source == SmartRouting.Change.Source.ThroughRun }.map { it.outgoingIndex }.toSet()

    // When to look

    /** A saved trip is looked at from this many seconds before it begins … */
    const val LEAD = 60 * 60L
    /** … about this often while Publit is closed (the system decides) … */
    const val EVERY = 15 * 60L
    /** … and at most this many trips at a time, the soonest first. */
    const val MAX_TRIPS = 3

    /** `endedByHand`: "End trip" was tapped. */
    data class Window(val id: String, val start: Instant, val end: Instant, val endedByHand: Boolean = false) {
        /** Still to be watched: not over, and not ended by hand once under way. */
        fun isOn(now: Instant) = end > now && !(endedByHand && start <= now)
        fun isDue(now: Instant) = isOn(now) && start.minusSeconds(LEAD) <= now
    }

    fun due(windows: List<Window>, now: Instant): List<Window> = windows.filter { it.isDue(now) }.sortedBy { it.start }.take(MAX_TRIPS)

    /** The next look while Publit is closed, `last` being the one before; null without a trip ahead. */
    fun nextCheck(windows: List<Window>, last: Instant?, now: Instant): Instant? {
        val start = windows.filter { it.isOn(now) }.minOfOrNull { it.start } ?: return null
        return maxOf(start.minusSeconds(LEAD), last?.plusSeconds(EVERY) ?: now, now)
    }

    // Texts

    /** "U3 to Barmbek is 6 min late". */
    fun title(n: Notice, leg: Leg): String {
        val line = leg.directionName?.let { L10n.f("%@ to %@", leg.lineName, it) } ?: leg.lineName
        return L10n.f("%@ is %lld min late", line, n.minutes)
    }

    /** "Departs 14:38 instead of 14:32, platform 2." / "Arrives at Barmbek at 14:58 instead of 14:52." */
    fun body(n: Notice, leg: Leg): String = when (n.kind) {
        Kind.DEPARTURE -> {
            val live = Fmt.time(n.time, leg.from.tz); val planned = Fmt.time(plannedStart(leg), leg.from.tz)
            if (n.track == null) L10n.f("Departs %@ instead of %@.", live, planned)
            else PlatformWord.f(leg.mode, "Departs %@ instead of %@, platform %@.", live, planned, n.track)
        }
        Kind.ARRIVAL -> L10n.f("Arrives at %@ at %@ instead of %@.", leg.to.name, Fmt.time(n.time, leg.to.tz), Fmt.time(leg.scheduledEnd, leg.to.tz))
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.L10n
import java.time.Instant
import kotlin.math.abs
import kotlin.math.sqrt

enum class MotionState { MOVING, STATIONARY, UNKNOWN }
data class MotionSample(val time: Instant, val state: MotionState)

object MotionClassifier {
    /** Root mean square of user acceleration in g, over the last three seconds. */
    fun vibration(samples: List<Double>): Double? =
        if (samples.isEmpty()) null else sqrt(samples.sumOf { it * it } / samples.size)

    // Android's standalone sensors do not supply a vehicle classification.
    fun state(vibration: Double?, automotive: Boolean? = null, stationary: Boolean? = null) = when {
        stationary == true && (vibration ?: 0.0) < 0.025 -> MotionState.STATIONARY
        vibration != null && vibration >= 0.025 -> MotionState.MOVING
        vibration != null && vibration <= 0.012 -> MotionState.STATIONARY
        automotive == true -> MotionState.MOVING
        else -> MotionState.UNKNOWN
    }
}

object StopAndGo {
    data class Dwell(val start: Instant, val end: Instant?)

    /** A run of at least 25 seconds followed by at least 8 seconds at rest counts as one stop. */
    fun dwells(samples: List<MotionSample>, now: Instant? = null): List<Dwell> {
        val known = samples.filter { it.state != MotionState.UNKNOWN }.sortedBy { it.time }
        val events = known.filterIndexed { i, sample -> i == 0 || sample.state != known[i - 1].state }
        val out = mutableListOf<Dwell>()
        var moved = false
        for ((i, event) in events.withIndex()) {
            val next = events.getOrNull(i + 1)?.time
            val end = next ?: maxOf(known.last().time, now ?: known.last().time)
            if (event.state == MotionState.MOVING) {
                if (end >= event.time.plusSeconds(25)) moved = true
            } else if (moved && end >= event.time.plusSeconds(8)) {
                out += Dwell(event.time, next)
                moved = false
            }
        }
        return out
    }
}

/** Underground position (#237). Only a fix on the actual line can be confirmed. */
object RideEstimate {
    enum class Basis(private val text: String) {
        GPS("Position from your location."),
        MOTION("Estimated: no GPS here. Stops counted with the motion sensors and the timetable."),
        LAST_FIX("Estimated from your last location and the stop times."),
        LIVE_TIMES("Position estimated from live stop times."),
        TIMETABLE("Position estimated from the timetable.");

        val label get() = L10n.t(text)
        val mark get() = L10n.t(if (this == GPS) "Confirmed" else "Estimated")
    }

    data class Result(val progress: TripProgress, val basis: Basis) {
        val fromGps get() = basis == Basis.GPS
    }

    fun usableFix(ageSeconds: Double?, accuracy: Float, riding: Boolean): Boolean =
        ageSeconds != null && ageSeconds >= 0 && accuracy >= 0 && accuracy < 200 &&
            (if (riding) ageSeconds <= 45 else ageSeconds < 120)

    fun needsMotion(lastFix: Instant?, now: Instant) = lastFix == null || now >= lastFix.plusSeconds(8)
    fun gpsIsFresh(lastFix: Instant?, now: Instant) = lastFix != null && now <= lastFix.plusSeconds(45)

    fun estimate(stops: List<Place>, now: Instant, realTime: Boolean, gps: TripProgress?,
                 anchor: RideLead.Anchor?, samples: List<MotionSample>): Result {
        if (gps != null) return Result(gps, Basis.GPS)
        val lead = RideLead.usable(anchor, now)
        val timed = TripProgress.at(now.plusMillis((lead * 1000).toLong()), stops)
        val fallback = Result(timed, when {
            lead != 0.0 -> Basis.LAST_FIX
            realTime -> Basis.LIVE_TIMES
            else -> Basis.TIMETABLE
        })
        if (anchor == null || anchor.at > now || stops.size < 2) return fallback
        val counted = counted(stops, now, anchor, samples) ?: return fallback
        val value = counted.stopValue(stops.size)
        if (timed == TripProgress.Finished && value >= stops.size - 2)
            return Result(TripProgress.AtStop(stops.lastIndex), Basis.MOTION)
        return if (abs(value - timed.stopValue(stops.size)) <= 2) Result(counted, Basis.MOTION) else fallback
    }

    private fun counted(stops: List<Place>, now: Instant, anchor: RideLead.Anchor, samples: List<MotionSample>): TripProgress? {
        val recent = samples.filter { it.time in anchor.at..now && it.state != MotionState.UNKNOWN }
        val latest = recent.maxByOrNull { it.time } ?: return null
        if (now > latest.time.plusSeconds(90)) return null
        val dwells = StopAndGo.dwells(recent, now)
        val index = minOf(anchor.stopIndex + dwells.size, stops.lastIndex)
        if (index == stops.lastIndex) return TripProgress.AtStop(index)
        if (latest.state == MotionState.STATIONARY && (dwells.lastOrNull()?.let { it.end == null } ?: anchor.atStop))
            return TripProgress.AtStop(index)
        val left = dwells.lastOrNull()?.end ?: anchor.at
        val dep = stops[index].run { departure ?: arrival }
        val arr = stops[index + 1].run { arrival ?: departure }
        val fraction = if (dep != null && arr != null && arr > dep)
            ((now.toEpochMilli() - left.toEpochMilli()).toDouble() / (arr.toEpochMilli() - dep.toEpochMilli())).coerceIn(0.0, 0.95)
        else 0.5
        return TripProgress.Between(index, fraction)
    }
}

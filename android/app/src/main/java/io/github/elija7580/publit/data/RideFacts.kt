// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.L10n
import kotlinx.serialization.Serializable

/**
 * How full a vehicle is ([kind] "Live") or usually is at this stop and hour ([kind] "Usual"), as the map's `crowding` gives it
 * (iOS `MapCrowding`). [level] is ManySeats, FewSeats, StandingRoom, Full or NotTakingPassengers; kept as the server's word so a
 * new value never breaks reading (it is then not shown). Live names the feed it came from and when it was read; Usual names the
 * recorded days behind it. No percentage exists here: the server sends none and the app shows none.
 */
@Serializable
data class MapCrowding(
    val kind: String,
    val level: String,
    val sourceName: String = "",
    val asOf: ApiInstant? = null,
    val dayKind: String? = null,
    val localHour: Int? = null,
    val timeZone: String? = null,
    val daysRecorded: Int? = null,
    val daysWithLevel: Int? = null,
    val lookbackDays: Int? = null,
) {
    val isLive: Boolean get() = kind == LIVE
    val isUsual: Boolean get() = kind == USUAL

    companion object {
        const val LIVE = "Live"
        const val USUAL = "Usual"
    }
}

/**
 * Something said about a ride that is not a time: an operator's alert, an AI reading of a notice, a general warning (roadworks,
 * weather) or our own live-data observation. [ai] is set when an AI reading made it: it is then always shown with the AI badge,
 * "Read by AI and may be wrong" and, where there is one, the link [url] ("From this notice").
 */
@Serializable
data class RideNote(
    val kind: String,
    val title: String,
    val text: String = "",
    val ai: Boolean = false,
    val url: String? = null,
    val source: String? = null,
    /** The notice's printed day (`yyyy-MM-dd`) of a reading, when it gives one. */
    val date: String? = null,
) {
    companion object {
        const val ALERT = "alert"
        const val READING = "reading"
        const val WARNING = "warning"
        const val OBSERVATION = "observation"
    }
}

/**
 * What the map says about one ride beyond its times (from `journeys/status` for a planned or saved leg, from the vehicle's trip
 * for a ride opened from the map). Every field is a fact the answer gave; an absent one is false or empty, never assumed.
 */
@Serializable
data class LegFacts(
    val cancelReason: String? = null,
    val cancelByAi: Boolean = false,
    val reduced: Boolean = false,
    val reducedByAi: Boolean = false,
    val skippedAtBoard: Boolean = false,
    val skippedAtAlight: Boolean = false,
    val skipByAi: Boolean = false,
    /** TimetableOnly, Live, NotSeenRunning or LiveOnly (`journeys/status`); null when not said. */
    val liveState: String? = null,
    /** When the live estimate was made: an event time, shown in the viewer's zone. */
    val liveAsOf: ApiInstant? = null,
    /** The vehicle's service day was assumed (the producer sent none). */
    val dateAssumed: Boolean = false,
    /** The source has no calendar: the run may be listed on a day it does not run. */
    val daysUnconfirmed: Boolean = false,
    /** The live data is too old: the times shown are the timetable's. */
    val realtimeExpired: Boolean = false,
    /** Stops the vehicle skips (the operator's), and those an AI reading says it skips. */
    val skippedStops: List<String> = emptyList(),
    val skippedStopsByAi: List<String> = emptyList(),
    /** The server had not loaded its alerts yet: no alert shown is "not known", not "none". */
    val alertsNotLoaded: Boolean = false,
    val notes: List<RideNote> = emptyList(),
) {
    val isEmpty: Boolean get() = this == LegFacts()
}

/**
 * One change between two rides as the map read it from recorded runs (`journeys/status` → `reliability.transfers`). [fromLeg]
 * and [toLeg] are the itinerary's leg indices. Only [state] Read has [atLeastPercent], a floored lower bound; Frequent has
 * [headwayMinutes]; NoHistory and DelayNotMeasured have no chance at all. The counts are recorded runs, never predictions.
 */
@Serializable
data class TransferFact(
    val fromLeg: Int,
    val toLeg: Int,
    val state: String,
    val stopName: String? = null,
    val atLeastPercent: Int? = null,
    val risky: Boolean = false,
    val basis: String = "",
    val headwayMinutes: Int? = null,
    val inboundRoute: String? = null,
    val outboundRoute: String? = null,
    val inboundOperator: String? = null,
    val outboundOperator: String? = null,
    val inboundLateMinutes: Int? = null,
    val inboundLateCount: Long? = null,
    val inboundTotal: Long? = null,
    val outboundEarlyCount: Long? = null,
    val outboundTotal: Long? = null,
)

/** One reason behind the reliability badge: a kind and its numbers; [legIndex] is the itinerary's leg it names. */
@Serializable
data class ReliabilityReason(
    val kind: String,
    val legIndex: Int? = null,
    val routeShortName: String? = null,
    val operatorName: String? = null,
    val operatorUnnamed: Boolean = false,
    val stopName: String? = null,
    val percent: Int? = null,
    val minutes: Int? = null,
    val basis: String = "",
)

/**
 * The words for the map's facts, the same on both apps (iOS `RideWords`). Pure: no Compose, no clock. Every sentence names its
 * source; absence reads as absence ("Not enough history yet"), never as a guess, and no chance or percentage is worded here.
 */
object RideWords {

    // --- Crowding ------------------------------------------------------------------------------------------------

    /** The level's own words, or null for a level this build does not know. */
    fun crowdingLevel(level: String): String? = when (level) {
        "ManySeats" -> L10n.t("Many seats free")
        "FewSeats" -> L10n.t("Few seats free")
        "StandingRoom" -> L10n.t("Standing room only")
        "Full" -> L10n.t("Very full")
        "NotTakingPassengers" -> L10n.t("Not taking passengers")
        else -> null
    }

    /**
     * One line: "Few seats free (ZET's live data)" for Live, "Usually few seats free at this hour (12 of 20 days, ZET)" for
     * Usual. Null when nothing can be said truthfully: an unknown level, or a Usual without its day counts.
     */
    fun crowding(c: MapCrowding): String? {
        val source = c.sourceName.ifBlank { L10n.t("the operator") }
        return when {
            c.isLive -> crowdingLevel(c.level)?.let { L10n.f("%1\$@ (%2\$@'s live data)", it, source) }
            c.isUsual -> {
                val with = c.daysWithLevel ?: return null
                val recorded = c.daysRecorded ?: return null
                if (recorded <= 0) return null
                val key = when (c.level) {
                    "ManySeats" -> "Usually many seats free at this hour (%1\$lld of %2\$lld days, %3\$@)"
                    "FewSeats" -> "Usually few seats free at this hour (%1\$lld of %2\$lld days, %3\$@)"
                    "StandingRoom" -> "Usually standing room only at this hour (%1\$lld of %2\$lld days, %3\$@)"
                    "Full" -> "Usually very full at this hour (%1\$lld of %2\$lld days, %3\$@)"
                    "NotTakingPassengers" -> "Usually not taking passengers at this hour (%1\$lld of %2\$lld days, %3\$@)"
                    else -> return null
                }
                L10n.f(key, with, recorded, source)
            }
            else -> null
        }
    }

    /** How serious the level is, for its colour: 0 many seats, 1 few seats, 2 standing, full or not taking passengers. */
    fun crowdingSeverity(level: String): Int = when (level) {
        "ManySeats" -> 0
        "FewSeats" -> 1
        else -> 2
    }

    // --- Leg habits and reliability ---------------------------------------------------------------------------------

    /** An agency's name for a sentence; a placeholder agency says so. */
    fun operatorName(name: String?, unnamed: Boolean = false): String {
        val shown = name?.takeIf { it.isNotBlank() } ?: return L10n.t("the operator")
        return if (unnamed) L10n.f("%@ (company not named)", shown) else shown
    }

    /** The habit lines of one ride: its usual delay with the runs it was read from, its cancellations, and what is missing. */
    fun habit(f: LegDelayFact): List<String> {
        val op = operatorName(f.operatorName, f.operatorUnnamed)
        val lines = ArrayList<String>()
        when (f.state) {
            "NotEnoughHistory" -> lines += L10n.t("Not enough history yet")
            "DelayNotReported" -> lines += L10n.f("%@ does not report delays", op)
            "NotSeenRunningNow" -> lines += L10n.f("Not seen running in %@'s live data right now", op)
        }
        val runs = f.observations
        if (runs != null && runs > 0 && f.state != "NotEnoughHistory") {
            val low = f.minutesLow
            val high = f.minutesHigh
            when (f.delay) {
                "OnTime" -> lines += L10n.f("Usually on time (%lld runs)", runs)
                "Late" -> if (low != null) {
                    lines += if (high != null && high > low) L10n.f("Usually %1\$lld–%2\$lld min late (%3\$lld runs)", low, high, runs)
                    else L10n.f("Usually %1\$lld min late (%2\$lld runs)", low, runs)
                }
                "Early" -> if (low != null) lines += L10n.f("Usually %1\$lld min early (%2\$lld runs)", low, runs)
            }
            if (f.delayBasis == "Operator") lines += L10n.f("Delay figures are for all of %@'s lines", op)
        }
        f.cancelledOneIn?.takeIf { it > 1 }?.let { lines += L10n.f("Cancelled about 1 in %1\$lld (%2\$@'s live data)", it, op) }
        f.notRunOneIn?.takeIf { it > 1 }?.let { lines += L10n.f("About 1 in %1\$lld runs did not appear in %2\$@'s live data", it, op) }
        return lines
    }

    /**
     * The badge's words, or null when none is shown. NoData always reads "Not enough history yet" (absence is said); the
     * other badges only when the server marked the read [DelayFacts.actionable].
     */
    fun badge(r: DelayFacts): String? = when (r.badge) {
        "NoData" -> L10n.t("Not enough history yet")
        "Reliable" -> if (r.actionable) L10n.t("Usually works out") else null
        "UsuallyOk" -> if (r.actionable) L10n.t("Usually OK") else null
        "Risky" -> if (r.actionable) L10n.t("Risky") else null
        else -> null
    }

    /** The reasons worth saying (only when actionable), each a fact with its source. */
    fun reasons(r: DelayFacts): List<String> {
        if (!r.actionable) return emptyList()
        val lines = r.reasons.mapNotNull { reason(it) }.toMutableList()
        r.leaveEarlierSeconds?.takeIf { it >= 60 }?.let { lines += L10n.f("Leave %lld min earlier to be safe", (it + 59) / 60) }
        return lines.distinct()
    }

    fun reason(r: ReliabilityReason): String? {
        val op = operatorName(r.operatorName, r.operatorUnnamed)
        val line = r.routeShortName?.takeIf { it.isNotBlank() } ?: op
        val text = when (r.kind) {
            "NotSeenRunningNow" -> L10n.f("%@ is not seen running in the live data right now", line)
            "OftenNotRunning" -> L10n.f("%1\$@ is often cancelled at this hour (%2\$@)", line, op)
            "TightTransfer" -> {
                val minutes = r.minutes ?: return null
                r.stopName?.takeIf { it.isNotBlank() }?.let { L10n.f("Tight change at %1\$@ (%2\$lld min)", it, minutes) }
                    ?: L10n.f("Tight change (%lld min)", minutes)
            }
            "FrequentLine" -> r.minutes?.let { L10n.f("%1\$@ runs every %2\$lld min", line, it) }
            "RunsEarly" -> r.minutes?.let { L10n.f("%1\$@ sometimes leaves up to %2\$lld min early", line, it) }
            "ArriveByRisk" -> L10n.t("You may arrive after the time you asked for")
            "ThinData" -> L10n.t("Only a few recorded runs behind this")
            "DelayNotMeasured" -> L10n.f("%@ does not report delays", op)
            "NoHistory" -> L10n.t("Not enough history yet")
            "StatsUnavailable" -> L10n.t("History is not available right now")
            else -> null
        } ?: return null
        return if (r.basis == "Operator" && r.kind != "DelayNotMeasured") text + " · " + L10n.f("Delay figures are for all of %@'s lines", op) else text
    }

    // --- Changes ----------------------------------------------------------------------------------------------------

    /** The server's lower bound for making the change, when it read one; null means the app's own estimate stands. */
    fun measuredChance(t: TransferFact?): Double? {
        val p = t?.atLeastPercent ?: return null
        if (t.state != "Read") return null
        return (p / 100.0).coerceIn(0.01, 0.99)
    }

    /** What the map knows about a change besides its chance: the recorded runs behind it, or why there is no chance. */
    fun transfer(t: TransferFact): List<String> {
        val lines = ArrayList<String>()
        when (t.state) {
            "Frequent" -> t.headwayMinutes?.let { lines += L10n.f("Runs every %lld min: a missed one is soon followed by the next", it) }
            "NoHistory" -> lines += L10n.t("Not enough history yet")
            "DelayNotMeasured" -> lines += L10n.t("Delays are not reported for this change")
        }
        val late = t.inboundLateCount
        val inTotal = t.inboundTotal
        val minutes = t.inboundLateMinutes
        if (late != null && inTotal != null && inTotal > 0 && minutes != null) {
            lines += L10n.f("%1\$lld of %2\$lld recorded runs of %3\$@ were %4\$lld min or more late here", late, inTotal,
                t.inboundRoute?.takeIf { it.isNotBlank() } ?: operatorName(t.inboundOperator), minutes)
        }
        val early = t.outboundEarlyCount
        val outTotal = t.outboundTotal
        if (early != null && outTotal != null && outTotal > 0 && early > 0) {
            lines += L10n.f("%1\$lld of %2\$lld recorded runs of %3\$@ left early here", early, outTotal,
                t.outboundRoute?.takeIf { it.isNotBlank() } ?: operatorName(t.outboundOperator))
        }
        return lines
    }

    // --- Ride facts -------------------------------------------------------------------------------------------------

    /** One state line of a ride; [ai] when an AI reading made it (shown with the AI badge and its warning). */
    data class FactLine(val text: String, val ai: Boolean = false)

    /** The state lines of a ride: cancelled, reduced, skipped, live state, an assumed date, alerts not loaded yet. */
    fun legFacts(f: LegFacts): List<FactLine> {
        val lines = ArrayList<FactLine>()
        f.cancelReason?.takeIf { it.isNotBlank() }?.let { lines += FactLine(L10n.f("Cancelled: %@", it), f.cancelByAi) }
        if (f.reduced) lines += FactLine(L10n.t("Reduced service on this line"), f.reducedByAi)
        if (f.skippedAtBoard) lines += FactLine(L10n.t("Does not stop where you get on"), f.skipByAi)
        if (f.skippedAtAlight) lines += FactLine(L10n.t("Does not stop where you get off"), f.skipByAi)
        if (f.skippedStops.isNotEmpty()) lines += FactLine(L10n.f("Skips %@", f.skippedStops.joinToString(", ")))
        if (f.skippedStopsByAi.isNotEmpty()) lines += FactLine(L10n.f("Skips %@", f.skippedStopsByAi.joinToString(", ")), true)
        when (f.liveState) {
            "NotSeenRunning" -> lines += FactLine(L10n.t("Not seen running in the live data"))
            "LiveOnly" -> lines += FactLine(L10n.t("Only in the live data, not in the timetable"))
        }
        if (f.realtimeExpired) lines += FactLine(L10n.t("The live data is too old: times are from the timetable"))
        if (f.dateAssumed) lines += FactLine(L10n.t("Date assumed: the live data gave no date"))
        if (f.daysUnconfirmed) lines += FactLine(L10n.t("The timetable does not say on which days this runs"))
        if (f.alertsNotLoaded) lines += FactLine(L10n.t("Alerts are not loaded yet"))
        return lines
    }

    /**
     * The warning above an AI note, as the MAUI app said it: "Read by AI from ZET's notice of 30 Oct 2026, may be wrong:" for a
     * reading of a named agency's notice ([formattedDate] is the notice's day in the phone's format, or null), else
     * "Read by AI and may be wrong".
     */
    fun aiWarning(note: RideNote, formattedDate: String?): String {
        val source = note.source?.takeIf { it.isNotBlank() }
        return when {
            note.kind != RideNote.READING || source == null -> aiWarning
            formattedDate != null -> L10n.f("Read by AI from %@'s notice of %@, may be wrong:", source, formattedDate)
            else -> L10n.f("Read by AI from %@'s notice, may be wrong:", source)
        }
    }

    /** Only an https link is opened ("From this notice"); anything else is no link. */
    fun safeLink(url: String?): String? = url?.trim()?.takeIf { it.startsWith("https://", ignoreCase = true) }

    val aiBadge: String get() = L10n.t("AI")
    val aiWarning: String get() = L10n.t("Read by AI and may be wrong")
    val fromNotice: String get() = L10n.t("From this notice")
}

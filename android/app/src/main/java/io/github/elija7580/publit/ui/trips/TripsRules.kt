// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.ui.trips

import io.github.elija7580.publit.data.SavedTrip
import io.github.elija7580.publit.sherlane.JourneyDto
import java.time.Instant

/** The two lists of the Trips tab. */
enum class TripsTab { UPCOMING, PAST }

/** What a list shows: its rows, or why it has none (still loading, failed, nothing saved, nothing matches the search). */
enum class TripsListState { ROWS, LOADING, FAILED, EMPTY, NO_MATCH }

object TripsRules {
    /**
     * The trip Upcoming shows first (the Next trip card, moved from Home): the trip being followed while it has not ended,
     * else the soonest trip saved on this phone that has not started yet. Generic so the rule is tested with plain values.
     */
    fun <T> nextTrip(trips: List<T>, id: (T) -> String, start: (T) -> Instant, end: (T) -> Instant, activeId: String?, now: Instant): T? {
        val followed = trips.firstOrNull { id(it) == activeId && end(it) >= now }
        return followed ?: trips.filter { start(it) > now }.minByOrNull { start(it) }
    }

    /** The rows of Upcoming without the trip the Next trip card shows, which has its own section first. */
    fun <T> withoutNext(rows: List<T>, next: String?, id: (T) -> String?): List<T> =
        if (next == null) rows else rows.filter { id(it) != next }

    /**
     * The account's dated journeys that are not a trip saved on this phone. A journey made from a phone trip carries
     * the trip's id as its client id, so the two lists are one list without the duplicate.
     */
    fun accountOnly(journeys: List<JourneyDto>, phoneTripIds: Set<String>): List<JourneyDto> {
        val ids = phoneTripIds.map { it.lowercase() }.toSet()
        return journeys.filter { j -> j.clientId?.lowercase()?.let { it !in ids } ?: true }
    }

    /** The trip saved on this phone that a dated journey was made from (the trip's id is the journey's client id), or null. */
    fun deviceTripFor(journey: JourneyDto, trips: List<SavedTrip>): SavedTrip? {
        val id = journey.clientId?.lowercase() ?: return null
        return trips.firstOrNull { it.id.lowercase() == id }
    }

    /** A journey's start and end from the server's times; a time that is missing or cannot be read is null. */
    fun window(journey: JourneyDto): Pair<Instant?, Instant?> = parse(journey.startsAt) to parse(journey.endsAt)

    private fun parse(text: String?): Instant? = text?.let { runCatching { Instant.parse(it) }.getOrNull() }

    /** Upcoming: not ended yet. A journey with no end time counts as upcoming, so it is not lost. */
    fun isUpcoming(end: Instant?, now: Instant): Boolean = end == null || end >= now

    /** Items in time order, the earliest first, with the ones that have no time last. */
    fun <T> byStart(items: List<T>, start: (T) -> Instant?): List<T> =
        items.sortedWith(compareBy<T> { start(it) == null }.thenBy { start(it) })

    /** Past: the most recent first. */
    fun <T> pastFirst(items: List<T>, start: (T) -> Instant?): List<T> =
        items.sortedWith(compareBy<T> { start(it) == null }.thenByDescending { start(it) })

    /** Every word of the query appears in the title, ignoring case. An empty query matches everything. */
    fun matches(query: String, title: String): Boolean {
        val words = query.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }
        if (words.isEmpty()) return true
        val text = title.lowercase()
        return words.all { text.contains(it.lowercase()) }
    }

    /**
     * The state of a list: its rows when any shows, else why it is empty. [rowsBeforeSearch] counts the rows the list
     * has before the search narrows them, so a search that matches nothing reads as "no match", not as "no trips".
     */
    fun listState(loading: Boolean, failed: Boolean, rowsShown: Int, rowsBeforeSearch: Int): TripsListState = when {
        rowsShown > 0 -> TripsListState.ROWS
        rowsBeforeSearch > 0 -> TripsListState.NO_MATCH
        loading -> TripsListState.LOADING
        failed -> TripsListState.FAILED
        else -> TripsListState.EMPTY
    }
}

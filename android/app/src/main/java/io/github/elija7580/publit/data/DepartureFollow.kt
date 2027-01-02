// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import java.time.Instant

/** A departure has its own lock-screen notification. It never takes the active trip's place. */
object DepartureFollow {
    const val LEAD = 8 * 3600L
    const val AFTER_ARRIVAL = 3 * 60L

    /** Stop IDs and scheduled times distinguish consecutive calls at the same stop on a loop. */
    fun board(departure: StopTime, stops: List<Place>, station: String): Int? {
        val known = TripLive.Known(departure.place.stopId, departure.place.name,
            departure.scheduledDepartureTime ?: departure.departureTime)
        return TripLive.index(known, stops) ?: stops.indices.singleOrNull {
            StopGrouping.normalizedName(stops[it].name) == StopGrouping.normalizedName(station)
        }
    }

    fun matching(trips: List<SavedTrip>, tripId: String, board: Int, now: Instant): SavedTrip? =
        trips.firstOrNull { t ->
            t.followLive == true && t.endTime.plusSeconds(AFTER_ARRIVAL) > now &&
                OnBoardPlan.parseRide(t.itinerary.id)?.let { it.tripId == tripId && it.from == board } == true
        }

    /** Also used at boot: no dependency on the live bar's 30-minute window. */
    fun pending(state: TripStore.State, now: Instant): List<SavedTrip> =
        state.trips.filter { it.id != state.activeId && it.followLive == true &&
            it.endTime.plusSeconds(AFTER_ARRIVAL) > now && OnBoardPlan.parseRide(it.itinerary.id) != null }

    fun startsLater(trip: SavedTrip, now: Instant) = now <= trip.startTime.minusSeconds(LEAD)

    fun nextTick(trip: SavedTrip, now: Instant): Instant {
        if (startsLater(trip, now)) return trip.startTime.minusSeconds(LEAD).plusSeconds(1)
        if (now >= trip.endTime) return trip.endTime.plusSeconds(AFTER_ARRIVAL)
        val event = if (now < trip.startTime) trip.startTime else trip.endTime
        val interval = LiveRefresh.interval(trip.startTime, trip.endTime, event, now)
        return minOf(event.plusSeconds(1), now.plusSeconds(interval))
    }
}

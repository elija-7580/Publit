// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.Fmt
import io.github.elija7580.publit.core.L10n
import java.time.Instant

/** Details common to the walk, wait and ride cards of the live guide. */
object GuideDetails {
    /** A short preview of a later walk is not evidence that the traveller is at that stop. */
    fun atStop(hasRide: Boolean, hasPosition: Boolean, remaining: Double): Boolean =
        hasRide && hasPosition && remaining.isFinite() && remaining <= NearbyPrefs.AT_STOP_METERS

    fun exitWalk(legs: List<Leg>, rideIndex: Int): Leg? =
        legs.getOrNull(rideIndex + 1)?.takeIf { StationExits.leavesStation(legs, rideIndex + 1) }

    fun summary(leg: Leg, city: String?): String {
        val n = maxOf(leg.allStops.size - 1, 1)
        val count = if (n == 1) L10n.t("1 stop") else L10n.f("%lld stops", n)
        return listOf(count, Fmt.duration(leg.duration), L10n.f("Get off at %@", CityPrefix.short(leg.to.name, city))).joinToString(" · ")
    }

    /** GetOffReminder.schedule: never before boarding or after a location-based alert for this ride. */
    fun reminderTime(leg: Leg, now: Instant, delivered: Boolean): Instant? =
        maxOf(leg.endTime.minusSeconds(120), leg.startTime).takeIf { !delivered && it > now.plusSeconds(5) }

    /** Highlight the correct alighting stop even when this line visits the same stop twice. */
    fun exitIndex(stops: List<Place>, board: Int?, exit: Place?): Int? {
        exit ?: return null
        val candidates = stops.indices.filter { i ->
            i > (board ?: -1) && ((exit.stopId != null && exit.stopId == stops[i].stopId) || exit.name == stops[i].name)
        }
        val at = exit.scheduledArrival ?: exit.arrival ?: return candidates.singleOrNull()
        return candidates.minByOrNull { i ->
            val t = stops[i].scheduledArrival ?: stops[i].arrival
            if (t == null) Long.MAX_VALUE else kotlin.math.abs(t.epochSecond - at.epochSecond)
        }
    }

    /** StopTime(leg:) in TripLive.swift. Keep any correction from the departure board. */
    fun departure(leg: Leg): StopTime? {
        val id = leg.tripId?.takeIf { leg.isTransit && it.isNotBlank() } ?: return null
        return StopTime(place = leg.from, mode = leg.mode, tripId = id, realTime = leg.realTime,
            headsign = leg.headsign.orEmpty(), agencyName = leg.agencyName, routeId = leg.routeId,
            routeShortName = leg.routeShortName, displayName = leg.displayName, routeColor = leg.routeColor,
            routeTextColor = leg.routeTextColor, cancelled = leg.cancelled, liveSource = leg.liveSource)
    }
}

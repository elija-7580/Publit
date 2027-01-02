// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import java.time.Instant

data class PlatformChange(val scheduled: String, val now: String)

/** A different spelling of the same platform is not a change. */
val Place.platformChange: PlatformChange?
    get() {
        val current = TransitLabels.clean(track) ?: return null
        val planned = TransitLabels.clean(scheduledTrack) ?: return null
        if (TransitLabels.identity(current) == TransitLabels.identity(planned)) return null
        return PlatformChange(planned, current)
    }

/** Changes worth announcing on a refresh of the same journey (iOS CityGuide.TripChanges). */
object TripChanges {
    sealed interface Change {
        data class Platform(val legIndex: Int, val line: String, val change: PlatformChange) : Change
        data class Cancelled(val legIndex: Int, val line: String, val stop: String) : Change
    }

    fun between(old: Itinerary, new: Itinerary, now: Instant = Instant.now()): List<Change> {
        if (old.legs.size != new.legs.size) return emptyList()
        return new.legs.mapIndexedNotNull { i, leg ->
            if (!leg.isTransit || leg.startTime <= now) return@mapIndexedNotNull null
            val previous = old.legs[i]
            if (leg.cancelled == true && previous.cancelled != true) {
                Change.Cancelled(i, leg.lineName, leg.from.name)
            } else {
                val change = leg.from.platformChange ?: return@mapIndexedNotNull null
                val last = TransitLabels.clean(previous.from.track)?.let(TransitLabels::identity)
                if (last == TransitLabels.identity(change.now)) null else Change.Platform(i, leg.lineName, change)
            }
        }
    }
}

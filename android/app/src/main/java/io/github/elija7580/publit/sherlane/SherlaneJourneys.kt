// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import android.util.Log
import io.github.elija7580.publit.data.SavedTrip
import io.github.elija7580.publit.data.SherlaneClient
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable
import java.util.UUID

private const val TAG = "SherlaneJourneys"

/**
 * The server's `JourneyKind` and `JourneyStatus` travel as numbers: those enums carry no string converter in the
 * business API, so the app sends and reads the numbers (`Dated` = 0, `Usual` = 1; statuses `Planned` = 0 …).
 */
object JourneyKind {
    const val DATED = 0
    const val USUAL = 1
}

/** A usual route's weekly schedule (`UsualScheduleDto`): weekdays as the bitmask (Monday = 1 … Sunday = 64), "HH:mm", the lead. */
@Serializable
data class UsualSchedule(val days: Int, val leaveAt: String, val leadMinutes: Int = 60, val notify: Boolean = false)

/** `CreateJourneyRequest`. [clientId] is the saved trip's id, so a trip is pushed once. */
@Serializable
data class CreateJourney(
    val clientId: String? = null,
    val name: String,
    val notes: String? = null,
    val routeLegs: List<RouteLeg>? = null,
    val priceSnapshot: JourneyPrice? = null,
    val kind: Int? = null,
    val schedule: UsualSchedule? = null,
)

/** `UpdateJourneyRequest`: only the fields that are set change. */
@Serializable
data class UpdateJourney(
    val name: String? = null,
    val notes: String? = null,
    val schedule: UsualSchedule? = null,
    val clearSchedule: Boolean = false,
)

/** `JourneyResponse`, the fields the app reads. */
@Serializable
data class JourneyDto(
    val id: Int = 0,
    val clientId: String? = null,
    val name: String = "",
    val notes: String? = null,
    val status: Int = 0,
    val startsAt: String? = null,
    val endsAt: String? = null,
    val legCount: Int = 0,
    val routeLegs: List<RouteLeg> = emptyList(),
    val priceSnapshot: JourneyPrice? = null,
    val pricedAt: String? = null,
    val kind: Int = JourneyKind.DATED,
    val usualSchedule: UsualSchedule? = null,
    val createdAt: String = "",
    val updatedAt: String = "",
)

/** A page of journeys (`PagedResult`): `data`, `total`, `page`, `perPage`, `totalPages`, `hasNextPage`, `hasPreviousPage`. */
@Serializable
data class PagedJourneys(
    val data: List<JourneyDto> = emptyList(),
    val total: Int = 0,
    val page: Int = 1,
    val perPage: Int = 50,
    val totalPages: Int = 0,
    val hasNextPage: Boolean = false,
    val hasPreviousPage: Boolean = false,
)

/** Which local saved trips the server does not hold yet. Pure. */
object JourneySyncRules {
    /** A saved trip's id as the server's client id (a UUID in lowercase), or null when the id is not a UUID. */
    fun clientIdOf(trip: SavedTrip): String? = runCatching { UUID.fromString(trip.id).toString() }.getOrNull()

    /** The saved trips to push: each has a client id the server does not hold. A trip with no UUID is never pushed. */
    fun toPush(trips: List<SavedTrip>, serverClientIds: Set<String>): List<SavedTrip> {
        val known = serverClientIds.map { it.lowercase() }.toSet()
        return trips.filter { trip -> clientIdOf(trip)?.let { it !in known } ?: false }
    }
}

/** The journeys client: list, create, update, delete. Every call needs the signed-in account (the server answers 401 otherwise). */
object SherlaneJourneys {
    private const val MAX_PAGES = 10
    private const val PER_PAGE = 100

    /** The account's dated trips, or its usual routes (`kind=usual`). Reads pages until the server says there are no more. */
    suspend fun list(usual: Boolean): List<JourneyDto> {
        val out = ArrayList<JourneyDto>()
        var page = 1
        while (true) {
            val query = buildMap<String, String> {
                put("page", page.toString())
                put("perPage", PER_PAGE.toString())
                if (usual) put("kind", "usual")
            }
            val reply = SherlaneClient.get<PagedJourneys>("journeys", query)
            out += reply.data
            if (!reply.hasNextPage || page >= MAX_PAGES) break
            page += 1
        }
        return out
    }

    suspend fun create(body: CreateJourney): JourneyDto =
        SherlaneClient.post<CreateJourney, JourneyDto>("journeys", body)

    suspend fun update(id: Int, body: UpdateJourney): JourneyDto =
        SherlaneClient.patch<UpdateJourney, JourneyDto>("journeys/$id", body)

    /** Deletes the journey and releases its tickets (the server never deletes tickets with it). */
    suspend fun delete(id: Int) {
        SherlaneClient.delete<Unit>("journeys/$id")
    }
}

/**
 * Pushes the saved trips the server does not hold yet, one call each, after sign-in. A failed push is logged and left
 * for the next sign-in; nothing is retried in a loop and nothing is dropped locally.
 */
object SherlaneJourneySync {
    /** Returns how many trips were pushed. */
    suspend fun pushMissing(trips: List<SavedTrip>): Int {
        val serverIds = try {
            SherlaneJourneys.list(usual = false).mapNotNull { it.clientId }.toSet()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.w(TAG, "journeys not listed: ${e.javaClass.simpleName}")
            return 0
        }
        var pushed = 0
        for (trip in JourneySyncRules.toPush(trips, serverIds)) {
            try {
                SherlaneJourneys.create(
                    CreateJourney(
                        clientId = JourneySyncRules.clientIdOf(trip),
                        name = trip.title,
                        routeLegs = RouteLegs.fromLegs(trip.itinerary.legs),
                        kind = JourneyKind.DATED,
                    ),
                )
                pushed += 1
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "trip not pushed: ${e.javaClass.simpleName}")
            }
        }
        return pushed
    }
}

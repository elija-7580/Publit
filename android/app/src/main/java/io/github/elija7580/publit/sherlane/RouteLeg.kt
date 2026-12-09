// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import io.github.elija7580.publit.data.Leg
import io.github.elija7580.publit.data.apiJson
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer

/**
 * One leg as the business API reads it: `PriceLegDto`, plus the trip and stop ids, the path and the rental station of
 * `RouteLegDto`. The JSON names are the server's camelCase property names, so the map page's legs (which carry the same
 * names) and a saved trip's legs deserialize into this class unchanged. Times are ISO-8601 instants.
 */
@Serializable
data class RouteLeg(
    val operatorGlobalId: String? = null,
    val mode: String = "",
    val isTransit: Boolean = false,
    val startTime: String = "",
    val endTime: String = "",
    val fromLat: Double = 0.0,
    val fromLon: Double = 0.0,
    val toLat: Double = 0.0,
    val toLon: Double = 0.0,
    val routeShortName: String? = null,
    val routeLongName: String? = null,
    val fromName: String? = null,
    val toName: String? = null,
    val fromStopName: String? = null,
    val toStopName: String? = null,
    val fromStationGlobalId: String? = null,
    val toStationGlobalId: String? = null,
    val fromTimeZone: String? = null,
    val toTimeZone: String? = null,
    val tripShortName: String? = null,
    val scheduledStartTime: String? = null,
    val scheduledEndTime: String? = null,
    val tripId: String? = null,
    val fromStopId: String? = null,
    val toStopId: String? = null,
    val path: String? = null,
    val rentalStationId: Int? = null,
)

/** Converts the planner's legs to the business API's legs. */
object RouteLegs {
    /** The longest route the app sends in one call (the server's own limit is larger; the map's is 50). */
    const val MAX_LEGS = 50

    /**
     * A Publit leg as the price and journey calls send it. The operator's GlobalId comes from the map's plan
     * (`Leg.operatorGlobalId`), and each end's station GlobalId from the map's place (`Place.globalId`), so the server
     * can price the ride by its agency and stations. A leg without them is sent without them, and the server says so.
     */
    fun fromLeg(leg: Leg): RouteLeg = RouteLeg(
        operatorGlobalId = leg.operatorGlobalId,
        fromStationGlobalId = leg.from.globalId,
        toStationGlobalId = leg.to.globalId,
        mode = leg.mode,
        isTransit = leg.isTransit,
        startTime = leg.startTime.toString(),
        endTime = leg.endTime.toString(),
        scheduledStartTime = leg.scheduledStartTime?.toString(),
        scheduledEndTime = leg.scheduledEndTime?.toString(),
        fromLat = leg.from.lat,
        fromLon = leg.from.lon,
        toLat = leg.to.lat,
        toLon = leg.to.lon,
        routeShortName = leg.routeShortName,
        fromName = leg.from.name,
        toName = leg.to.name,
        fromStopName = leg.from.name,
        toStopName = leg.to.name,
        fromTimeZone = leg.from.tz,
        toTimeZone = leg.to.tz,
        tripShortName = leg.tripShortName,
        tripId = leg.tripId,
        fromStopId = leg.from.stopId,
        toStopId = leg.to.stopId,
    )

    fun fromLegs(legs: List<Leg>): List<RouteLeg> = legs.map { fromLeg(it) }

    /**
     * The legs the map page sends with `/__gtapp/journey`. Null when the JSON is malformed, empty or longer than
     * [MAX_LEGS]: the caller then says so, and nothing is priced.
     */
    /** The JSON [fromJson] reads back: a journey's legs as the business API keeps them, for the price screen. */
    fun toJson(legs: List<RouteLeg>): String = apiJson.encodeToString(ListSerializer(RouteLeg.serializer()), legs)

    fun fromJson(json: String): List<RouteLeg>? {
        val legs = runCatching { apiJson.decodeFromString<List<RouteLeg>>(json) }.getOrNull() ?: return null
        return legs.takeIf { it.isNotEmpty() && it.size <= MAX_LEGS }
    }
}

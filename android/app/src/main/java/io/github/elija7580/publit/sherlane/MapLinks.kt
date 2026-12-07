// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.sherlane

import io.github.elija7580.publit.ui.map.OurMapHandoffParser
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.util.Base64
import java.util.Locale

/** A point for a re-plan: where the map starts or ends, and the label it shows. */
data class PlanPoint(val lat: Double, val lon: Double, val label: String)

/**
 * What the map page should plan or select when it opens: `planfrom` / `planto` (with their labels), `planat` (the saved
 * trip's own departure, an offsetless wall time on the origin's clock) and `planpick` (the exact trips to select).
 */
data class PlanRequest(val from: PlanPoint? = null, val to: PlanPoint? = null, val at: String? = null, val picks: List<String> = emptyList())

/** Builds the query the map page (`map/public.html`, planner.js) reads. Pure. */
object MapLinks {
    /** `flagged=` (comma-separated onestop ids of the rider's favourite stops, as the map's star shows them). */
    fun flaggedQuery(onestopIds: List<String>): String {
        val ids = onestopIds.filter { it.isNotBlank() }
        return if (ids.isEmpty()) "" else "flagged=" + ids.joinToString(",") { OurMapHandoffParser.encode(it) }
    }

    /** The planning inputs. Empty when there is nothing to say. Coordinates are written with a dot, whatever the locale. */
    fun planQuery(request: PlanRequest): String {
        val parts = ArrayList<String>()
        request.from?.let { point ->
            parts += "planfrom=" + coordinate(point.lat, point.lon)
            parts += "planfromlabel=" + OurMapHandoffParser.encode(point.label)
        }
        request.to?.let { point ->
            parts += "planto=" + coordinate(point.lat, point.lon)
            parts += "plantolabel=" + OurMapHandoffParser.encode(point.label)
        }
        request.at?.takeIf { it.isNotBlank() }?.let { parts += "planat=" + OurMapHandoffParser.encode(it) }
        val picks = request.picks.filter { it.isNotBlank() }
        if (picks.isNotEmpty()) parts += "planpick=" + picks.joinToString(",") { OurMapHandoffParser.encode(it) }
        return parts.joinToString("&")
    }

    /** The flagged and plan inputs joined, for the map page's `next` path. */
    fun pageQuery(flagged: List<String>, request: PlanRequest?): String =
        listOf(flaggedQuery(flagged), request?.let { planQuery(it) }.orEmpty()).filter { it.isNotEmpty() }.joinToString("&")

    private fun coordinate(lat: Double, lon: Double): String =
        String.format(Locale.US, "%.6f,%.6f", lat, lon)
}

/**
 * The `#gttrip=` fragment that carries a saved trip's legs to "See on map" (the MAUI `SavedTripFragment`). The fragment is
 * base64url of `{"legs":[…]}` with each place as `{name, lat, lon, timeZone}`; the map page draws the trip as saved. A
 * browser never sends a fragment to a server, so it reaches the page only after the session route.
 */
object SavedTripFragment {
    const val PREFIX = "#gttrip="

    /** The fragment for these legs, or null when there are none. */
    fun build(legs: List<RouteLeg>): String? {
        if (legs.isEmpty()) return null
        val array = buildJsonArray { legs.forEach { add(legJson(it)) } }
        val json = buildJsonObject { put("legs", array) }.toString()
        return PREFIX + Base64.getUrlEncoder().withoutPadding().encodeToString(json.toByteArray(Charsets.UTF_8))
    }

    private fun legJson(leg: RouteLeg): JsonObject = buildJsonObject {
        put("mode", leg.mode)
        put("isTransit", leg.isTransit)
        put("from", placeJson(leg.fromName, leg.fromLat, leg.fromLon, leg.fromTimeZone))
        put("to", placeJson(leg.toName, leg.toLat, leg.toLon, leg.toTimeZone))
        put("start", leg.startTime)
        put("end", leg.endTime)
        put("routeShortName", leg.routeShortName)
        put("tripShortName", leg.tripShortName)
        put("routeLongName", leg.routeLongName)
        put("operatorGlobalId", leg.operatorGlobalId)
        put("fromStopName", leg.fromStopName)
        put("toStopName", leg.toStopName)
    }

    private fun placeJson(name: String?, lat: Double, lon: Double, timeZone: String?): JsonObject = buildJsonObject {
        put("name", name.orEmpty())
        put("lat", lat)
        put("lon", lon)
        put("timeZone", timeZone)
    }
}

/** The map page's URL: the web ticket entry, with the page's query and the saved trip's fragment after the session route. */
fun mapEntryUrl(ticket: String, mapBase: String, lang: String, flagged: List<String>, plan: PlanRequest?, fragment: String?): String =
    OurMapHandoffParser.entryUrl(
        ticket = ticket,
        mapBase = mapBase,
        lang = lang,
        extraQuery = MapLinks.pageQuery(flagged, plan),
        fragment = fragment.orEmpty(),
    )

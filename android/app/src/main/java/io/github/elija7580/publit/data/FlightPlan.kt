// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.LatLon
import java.net.URLEncoder
import java.text.Normalizer
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/** An airport with scheduled flights (table from OurAirports, [AirportTable]; iOS `Airport`). */
data class Airport(
    val iata: String, val name: String, val city: String, val country: String,
    val lat: Double, val lon: Double,
    /** In the Schengen area: no passport control within it. */
    val schengen: Boolean,
    val large: Boolean,
) {
    val point: LatLon get() = LatLon(lat, lon)
}

/** The flight entered for "To my flight" (iOS `FlightInfo`). */
data class FlightInfo(val departure: Instant, val from: Airport, val to: Airport?, val handLuggageOnly: Boolean) {
    val leadMinutes: Int get() = FlightPlan.leadMinutes(FlightPlan.withinSchengen(from, to), handLuggageOnly)
    val arriveBy: Instant get() = departure.minusSeconds(leadMinutes * 60L)
}

/**
 * "To my flight" (#381, iOS FlightPlan): Publit is no flight app, but it gets you to the airport in time. With an
 * airport as destination you enter when the flight leaves; Publit plans to arrive early enough (2 h within Schengen,
 * 3 h outside, 30 min less with hand luggage only). With the airport you fly to, it offers a neutral flight search
 * and, between cities close enough, the same trip by train to compare.
 */
object FlightPlan {
    val all: List<Airport> get() = AirportTable.rows
    private val byCode: Map<String, Airport> by lazy { all.associateBy { it.iata } }

    const val RADIUS_M = 3_000.0
    const val SCHENGEN_MINUTES = 120
    const val OUTSIDE_MINUTES = 180
    const val HAND_LUGGAGE_SAVES = 30
    const val TRAIN_COMPARE_KM = 900.0

    fun airport(iata: String): Airport? = byCode[iata.uppercase()]

    /** The airport a destination is at: the nearest within [RADIUS_M], or one whose name the place carries nearby. */
    fun airportAt(point: LatLon, name: String = ""): Airport? {
        all.map { it to it.point.distanceTo(point) }.filter { it.second <= RADIUS_M }.minByOrNull { it.second }?.let { return it.first }
        val words = name.uppercase().split(Regex("[^\\p{L}]+"))
        if (words.none { it in AIRPORT_WORDS }) return null
        return all.filter { it.point.distanceTo(point) <= 8_000 }.minByOrNull { it.point.distanceTo(point) }
    }

    val AIRPORT_WORDS = setOf("AIRPORT", "FLUGHAFEN", "AEROPORTO", "AÉROPORT", "AEROPORT", "AEROPUERTO", "LUCHTHAVEN",
        "LOTNISKO", "LETIŠTĚ", "LETISKO", "REPÜLŐTÉR", "ΑΕΡΟΔΡΟΜΙΟ", "ΑΕΡΟΛΙΜΆΝΑΣ", "HAVALIMANI", "АЕРОПОРТ", "ЛЕТИЩЕ", "ZRAČNA",
        "LETALIŠČE", "FLYGPLATS", "LUFTHAVN", "LENTOASEMA", "AEROPORTUL", "AIRFIELD")

    fun leadMinutes(schengen: Boolean, handLuggageOnly: Boolean): Int =
        (if (schengen) SCHENGEN_MINUTES else OUTSIDE_MINUTES) - (if (handLuggageOnly) HAND_LUGGAGE_SAVES else 0)

    /** Within Schengen only when both airports are; without the destination the departure airport decides. */
    fun withinSchengen(from: Airport, to: Airport?): Boolean = from.schengen && (to?.schengen ?: true)

    fun compareTrain(from: Airport, to: Airport): Boolean =
        from.iata != to.iata && from.city != to.city && from.point.distanceTo(to.point) / 1000 <= TRAIN_COMPARE_KM

    private fun fold(s: String): String =
        Normalizer.normalize(s, Normalizer.Form.NFD).replace(Regex("\\p{M}+"), "").lowercase()

    /** Airports for a search text: by code first, then city and name, large airports first. */
    fun search(text: String, limit: Int = 8): List<Airport> {
        val t = fold(text.trim())
        if (t.length < 2) return emptyList()
        val code = all.filter { it.iata.lowercase() == t }
        val rest = all.filter { a -> a.iata.lowercase() != t && (fold(a.city).startsWith(t) || fold(a.name).contains(t)) }
            .sortedWith(compareBy({ if (it.large) 0 else 1 }, { it.city }))
        return (code + rest).take(limit)
    }

    /** A neutral flight search for the route (no tracking, no affiliate). */
    fun searchUrl(from: Airport, to: Airport?, on: Instant, zone: ZoneId = ZoneId.systemDefault()): String {
        val day = DateTimeFormatter.ISO_LOCAL_DATE.format(on.atZone(zone))
        val q = listOfNotNull("flights", from.iata, to?.let { "to ${it.iata}" }, day).joinToString(" ")
        return "https://duckduckgo.com/?q=" + URLEncoder.encode(q, "UTF-8")
    }
}

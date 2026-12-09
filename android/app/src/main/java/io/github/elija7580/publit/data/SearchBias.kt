// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.LatLon
import java.util.Locale

/**
 * Where the place search is anchored, and the stops spelt "…str." (`SearchBias` on iOS, #112 and #227, Publit#255). The
 * map's search ranks its rows by the anchor itself, so the app keeps the server's order. Pure, unit-tested (`PlaceSearchBiasTest`).
 */
object SearchBias {
    /** Where the search is anchored: the position, else Home, Work or another saved place, so a search
     *  without location access (setting Home in onboarding) still prefers your town. */
    fun anchor(location: LatLon?, saved: List<LatLon>): LatLon? =
        location?.takeIf { it.isValid } ?: saved.firstOrNull { it.isValid }

    private val street = Regex("(stra(ß|ss)e)(?=\$|[^\\p{L}])", RegexOption.IGNORE_CASE)

    /** The query with "straße"/"strasse" written "str." as many timetables name their stops
     *  ("Friedrichstraße" → "Friedrichstr."); null when there is nothing to shorten. */
    fun abbreviated(text: String): String? {
        val short = street.replace(text, "str.")
        return if (short == text) null else short
    }

    /** One place in two answers. The router's `id` alone does not do: addresses come with an empty one
     *  and the same one can stand for two addresses, so kind, name and the spot (to about 1 m) count too. */
    private fun key(m: GeocodeMatch): String =
        m.type + "|" + m.id + "|" + m.name + "|" + String.format(Locale.ROOT, "%.5f,%.5f", m.lat, m.lon)

    /** The stops found under the short spelling after the first answer, without repeating a place. */
    fun adding(extra: List<GeocodeMatch>, to: List<GeocodeMatch>): List<GeocodeMatch> {
        val seen = to.mapTo(HashSet()) { key(it) }
        return to + extra.filter { seen.add(key(it)) }
    }
}

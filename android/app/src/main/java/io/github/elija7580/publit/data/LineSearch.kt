// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.LatLon
import java.text.Normalizer

/**
 * Lines around you by name, for the stop search in Nearby (#428, iOS `LineCatalog.byName`): "U6", "bus 13", "Linie 2".
 * Each line comes with the stop of the board closest to you, so its page (route, stops, vehicles) opens there.
 */
object LineSearch {
    private val modeWords = setOf("bus", "tram", "line", "linie", "ligne", "linea", "línea", "lijn", "linia",
        "metro", "ubahn", "sbahn", "train", "zug")

    /** Lowercased, without accents, spaces and dashes: "U 6" and "u6" are the same. */
    fun fold(s: String): String =
        Normalizer.normalize(s, Normalizer.Form.NFD).replace(Regex("\\p{M}"), "").lowercase().filter { !it.isWhitespace() && it != '-' }

    private fun folded(query: String): String {
        val words = query.split(Regex("\\s+")).filter { it.isNotEmpty() }
        val meaningful = words.filter { fold(it) !in modeWords }
        return fold((meaningful.ifEmpty { words }).joinToString(""))
    }

    /** A line found by name: the line at its stop (both directions) and where it mostly goes. */
    data class Hit(val line: SavedLine, val towards: String?)

    /** One entry per line in the departures, at its stop closest to `center`, with its most common destination. */
    fun lines(stopTimes: List<StopTime>, center: LatLon?): List<Hit> =
        stopTimes.groupBy { SavedLine.key(it) }.map { (_, list) ->
            val nearest = if (center == null) list.first() else list.minBy { it.place.coordinate.distanceTo(center) }
            val head = list.mapNotNull { it.directionName }.groupingBy { it }.eachCount().maxByOrNull { it.value }?.key
            Hit(SavedLine.of(nearest, nearest.place.stopId ?: nearest.place.stationId, nearest.place.name, nearest.place.coordinate), head)
        }

    /** Lines whose name is the search or starts with it, the exact name first, then in natural order ("2" before "10"). */
    fun byName(query: String, lines: List<Hit>, limit: Int = 4): List<Hit> {
        val q = folded(query)
        if (q.isEmpty()) return emptyList()
        return lines.filter { fold(it.line.lineName).startsWith(q) }
            .sortedWith(compareBy<Hit>({ fold(it.line.lineName) != q }, { ModeGroup.of(it.line.mode).ordinal },
                { it.line.lineName.length }, { it.line.lineName.lowercase() }))
            .take(limit)
    }
}

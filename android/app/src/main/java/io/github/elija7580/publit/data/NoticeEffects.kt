// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.LatLon
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonPrimitive

/**
 * One thing a notice changes on the map (`notices/effects`, UI rework step 9, as the web map's notice layer): a pin at a stop
 * it skips, closes, adds or otherwise touches, or the line of a trip it adds. Always from an AI reading of the notice, so its
 * [note] carries the AI badge and "may be wrong" ([RideNote.ai]).
 */
data class NoticeEffect(
    /** The pin's place, or the middle of the added trip's line (where its mark is drawn and tapped). */
    val at: LatLon,
    /** The added trip's line; empty for a pin. */
    val path: List<LatLon>,
    /** `skipped-stop`, `closed-stop`, `added-stop`, `affected-stop`, `extra-trip`, `replacement-trip`, `new-timetable-trip`. */
    val kind: String,
    /** The map's station number of a pin (opens its departures), null when the answer names none. */
    val stationId: String?,
    /** The stop's or the trip's name. */
    val name: String,
    /** A trip's kind of transport and headsign ("Bus · Airport"); null for a pin. */
    val lineText: String?,
    /** A trip whose notice gives no time at some stop (false); null for a pin, which claims no time. */
    val timeGiven: Boolean?,
    /** The source's text is switched off: the notice's words are only in the agency's notice list. */
    val textHidden: Boolean,
    val note: RideNote,
    /** The notice source's credit line, when it asks for one. */
    val credit: String? = null,
) {
    val isTrip: Boolean get() = path.size >= 2
    /** A stop the notice skips or closes: its pin has a red rim, as on the web map. */
    val closes: Boolean get() = kind == "skipped-stop" || kind == "closed-stop"
}

/** The effects around a point; [truncated] when the server cut the list (then the map says not all are shown). */
data class NoticeEffects(val items: List<NoticeEffect>, val truncated: Boolean) {
    companion object {
        internal fun of(dto: NoticeEffectsDto): NoticeEffects =
            NoticeEffects(dto.features.mapNotNull(::effect), dto.truncated)

        private fun effect(f: NoticeEffectFeatureDto): NoticeEffect? {
            val g = f.geometry ?: return null
            val p = f.properties
            val path: List<LatLon>
            val at: LatLon
            when (g.type) {
                "Point" -> { at = point(g.coordinates) ?: return null; path = emptyList() }
                "LineString" -> {
                    path = (g.coordinates as? JsonArray)?.mapNotNull(::point).orEmpty()
                    if (path.size < 2) return null
                    at = path[path.size / 2]
                }
                else -> return null
            }
            val header = p.header?.trim()?.takeIf { !p.textHidden && it.isNotEmpty() }
            val quote = p.quote?.trim()?.takeIf { !p.textHidden && it.isNotEmpty() }
            val note = RideNote(RideNote.READING, header ?: RideWords.noticeEffect(p.effect), quote?.let { "“$it”" } ?: "",
                ai = p.readByAi, url = RideWords.safeLink(p.url), source = p.operatorName?.trim()?.ifBlank { null },
                date = p.noticeDate?.takeIf { it.isNotBlank() }, timeZone = p.timeZone?.takeIf { it.isNotBlank() })
            val trip = path.isNotEmpty()
            return NoticeEffect(at, path, p.kind, if (trip) null else p.stationId?.content?.takeIf { it.isNotBlank() && it != "null" },
                p.name?.trim().orEmpty(),
                if (trip) listOfNotNull(p.lineName, p.mode, p.headsign).map { it.trim() }.filter { it.isNotEmpty() }.joinToString(" · ").ifEmpty { null } else null,
                if (trip) p.timeGiven else null, p.textHidden, note, p.credit?.trim()?.ifBlank { null })
        }

        /** `[lon, lat]` as a point; anything else is no point. */
        private fun point(e: JsonElement?): LatLon? {
            val a = e as? JsonArray ?: return null
            if (a.size < 2) return null
            val lon = runCatching { a[0].jsonPrimitive.doubleOrNull }.getOrNull() ?: return null
            val lat = runCatching { a[1].jsonPrimitive.doubleOrNull }.getOrNull() ?: return null
            if (lat !in -90.0..90.0 || lon !in -180.0..180.0) return null
            return LatLon(lat, lon)
        }
    }
}

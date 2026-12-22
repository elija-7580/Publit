// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.offline

import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.data.GeocodeMatch
import io.github.elija7580.publit.data.Itinerary
import io.github.elija7580.publit.data.MapStop
import io.github.elija7580.publit.data.PlanResponse
import io.github.elija7580.publit.data.StopTimesResponse
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import java.io.File
import java.io.IOException
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale
import java.util.concurrent.CancellationException

/** An area in the catalogue (`OfflineArea` on iOS): what the timetable file says about itself, and how to get it. */
@Serializable
data class OfflineArea(
    val id: String,
    val country: String,
    val name: String,
    val timezone: String,
    val firstDay: String,
    val days: Int,
    val validUntil: String,
    val built: String,
    val stops: Int,
    val lines: Int,
    val trips: Int,
    val sources: List<String>,
    val partial: Boolean = false,
    val box: List<Double>,
    /** File name next to the catalogue. */
    val file: String,
    val format: Int,
    /** Size of the download and of the timetable on the phone. */
    val bytes: Long,
    val unpacked: Long,
    /** Of the unpacked file. */
    val sha256: String,
) {
    val info: OfflinePack.Info
        get() = OfflinePack.Info(id, country, name, timezone, firstDay, days, validUntil, built, stops, lines, trips, sources, partial, box)

    /**
     * For this app, and named so that it stays in its folder, here and on the server: id and file name come from the
     * downloaded list and become part of a path and an address.
     */
    val isUsable: Boolean
        get() = format == OfflinePack.VERSION && Regex("[a-z][a-z0-9-]{1,15}").matches(id) && Regex("[A-Za-z0-9][A-Za-z0-9_-]*\\.pot").matches(file)

    /** The country in the user's language. */
    fun title(locale: Locale = L10n.locale): String = Locale("", country).getDisplayCountry(locale).takeIf { it.isNotEmpty() && it != country } ?: name

    /** The last day anything runs. */
    val lastDay: LocalDate? get() = runCatching { LocalDate.parse(validUntil) }.getOrNull()

    fun hasExpired(now: Instant = Instant.now()): Boolean =
        lastDay?.let { it < now.atZone(runCatching { ZoneId.of(timezone) }.getOrDefault(ZoneId.systemDefault())).toLocalDate() } ?: false
}

/**
 * The areas on this phone, and answers from them, as `OfflineLibrary.swift`. Files: `<id>.timetable` with its
 * catalogue entry `<id>.json`.
 */
class OfflineLibrary(val directory: File) {
    private var list: List<OfflineArea>? = null
    private val packs = HashMap<String, OfflinePack>()

    fun file(id: String) = File(directory, "$id.timetable")
    private fun entry(id: String) = File(directory, "$id.json")

    val installed: List<OfflineArea>
        @Synchronized get() = list ?: directory.listFiles().orEmpty().filter { it.extension == "json" }
            .mapNotNull { f -> runCatching { json.decodeFromString(OfflineArea.serializer(), f.readText()) }.getOrNull() }
            .filter { it.isUsable && file(it.id).length() == it.unpacked }.sortedBy { it.id }.also { list = it }

    @Synchronized
    private fun pack(id: String): OfflinePack? =
        packs[id] ?: installed.firstOrNull { it.id == id }?.let { runCatching { OfflinePack.open(file(id)) }.getOrNull() }?.also { packs[id] = it }

    /**
     * Puts an unpacked, checked timetable in place of the one there. It is opened first: a file the app cannot read
     * never replaces one it can. (A search still reading the old file keeps it until it is done.) `wanted` is asked
     * last, when no [remove] can come in between any more.
     */
    @Synchronized
    fun install(area: OfflineArea, from: File, wanted: () -> Boolean = { true }) {
        val pack = OfflinePack.open(from)
        if (!area.isUsable || pack.info.id != area.id) throw OfflinePack.Damaged()
        pack.check()
        if (!wanted()) throw CancellationException()
        directory.mkdirs()
        if (!from.renameTo(file(area.id))) throw IOException("could not store the timetable")
        val tmp = File(directory, area.id + ".json.tmp")
        tmp.writeText(json.encodeToString(OfflineArea.serializer(), area))
        if (!tmp.renameTo(entry(area.id))) throw IOException("could not store the timetable")
        packs.remove(area.id)
        list = null
    }

    @Synchronized
    fun remove(id: String) {
        packs.remove(id)
        list = null
        entry(id).delete()
        file(id).delete()
    }

    // Answers

    /** `value`: a response model. */
    class Answer(val value: Any, val area: OfflineArea) {
        /** As the server would have sent it, so everything behind the client's `get` stays the same. */
        @Suppress("UNCHECKED_CAST")
        fun body(kind: OfflineAnswers.Kind): String = when (kind) {
            OfflineAnswers.Kind.PLAN -> json.encodeToString(PlanResponse.serializer(), value as PlanResponse)
            OfflineAnswers.Kind.STOPTIMES -> json.encodeToString(StopTimesResponse.serializer(), value as StopTimesResponse)
            OfflineAnswers.Kind.GEOCODE -> json.encodeToString(ListSerializer(GeocodeMatch.serializer()), value as List<GeocodeMatch>)
            OfflineAnswers.Kind.STOPS -> json.encodeToString(ListSerializer(MapStop.serializer()), value as List<MapStop>)
            OfflineAnswers.Kind.TRIP, OfflineAnswers.Kind.REFRESH -> json.encodeToString(Itinerary.serializer(), value as Itinerary)
        }
    }

    /** The request, when an area on this phone may answer it. */
    fun request(url: String): OfflineAnswers.Request? =
        if (installed.isEmpty()) null else OfflineAnswers.Request.of(url)?.takeIf { it.isAnswerable }

    /** The answer of the first area that has one. A stop search asks every area. */
    fun answer(r: OfflineAnswers.Request, now: Instant = Instant.now()): Answer? {
        val areas = installed
        if (r.kind == OfflineAnswers.Kind.GEOCODE) {
            val hits = areas.mapNotNull { area ->
                (pack(area.id)?.let { OfflineAnswers(it).answer(r, now) } as? List<*>)?.let { area to it.filterIsInstance<GeocodeMatch>() }
            }
            val first = hits.firstOrNull { it.second.isNotEmpty() } ?: hits.firstOrNull() ?: return null
            // The best of each area in turn.
            val mixed = (0 until hits.maxOf { it.second.size }).flatMap { i -> hits.mapNotNull { it.second.getOrNull(i) } }
            return Answer(mixed, first.first)
        }
        // An area's box reaches into its neighbours: one that knows the places but has no route there is the last choice.
        var empty: Answer? = null
        for (area in areas) {
            val value = pack(area.id)?.let { OfflineAnswers(it).answer(r, now) } ?: continue
            val nothing = when (value) {
                is PlanResponse -> value.itineraries.isEmpty()
                is StopTimesResponse -> value.stopTimes.isEmpty()
                is List<*> -> value.isEmpty()
                else -> false
            }
            if (!nothing) return Answer(value, area)
            if (empty == null) empty = Answer(value, area)
        }
        return empty
    }

    companion object {
        internal val json = Json { ignoreUnknownKeys = true; explicitNulls = false }
    }
}

/**
 * How long a search waits for the server before a downloaded timetable answers: most answers take one to three
 * seconds. Once a connection turned out too slow, the next searches in the same valley do not wait as long again.
 */
class OfflinePatience(private val now: () -> Long = System::currentTimeMillis) {
    @Volatile private var ranOutAt: Long? = null

    val currentMs: Long get() = if (ranOutAt?.let { now() - it < REMEMBERED_MS } == true) SHORT_MS else USUAL_MS
    fun ranOut() { ranOutAt = now() }
    fun reached() { ranOutAt = null }

    companion object {
        const val USUAL_MS = 10_000L
        const val SHORT_MS = 3_000L
        const val REMEMBERED_MS = 120_000L
    }
}

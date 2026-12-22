// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.BuildConfigInfo
import io.github.elija7580.publit.core.LatLon
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

/** A platform of a station from OpenStreetMap, with the tracks it serves and its floor (iOS `StationPlatform`). */
data class StationPlatform(val refs: List<String>, val coordinate: LatLon, val level: Double? = null)

/**
 * Platform-to-platform walks (#427, iOS `PlatformWalk`). Where the feed has one point for the whole station, the
 * router's change walk ends there and not at the platform of the track; that part is added from OpenStreetMap.
 */
object PlatformWalk {
    const val MINIMUM_METERS = 60.0
    const val MAXIMUM_METERS = 600.0
    const val DETOUR = 1.25
    const val SPEED = 1.2
    private val words = listOf("GLEIS ", "GL. ", "TRACK ", "PLATFORM ", "BAHNSTEIG ", "STEIG ", "BINARIO ", "VOIE ", "SPOOR ", "PERON ", "KOLEJ ")

    fun normalize(track: String): String {
        var t = track.uppercase().trim()
        for (w in words) if (t.startsWith(w)) t = t.removePrefix(w)
        return t.substringBefore(' ')
    }

    fun refs(tags: Map<String, String>): List<String> {
        val out = mutableListOf<String>()
        for (value in listOfNotNull(tags["railway:track_ref"], tags["local_ref"], tags["ref"])) {
            for (part in value.split(';', ',', '/', '+', '-')) {
                val n = normalize(part)
                if (n.isNotEmpty() && n.length <= 5 && n !in out) out += n
            }
        }
        return out
    }

    fun platform(track: String?, near: LatLon, platforms: List<StationPlatform>): StationPlatform? {
        if (track.isNullOrEmpty()) return null
        val t = normalize(track)
        val digits = t.takeWhile { it.isDigit() }
        fun nearest(match: (StationPlatform) -> Boolean) = platforms.filter(match)
            .filter { it.coordinate.distanceTo(near) <= MAXIMUM_METERS }.minByOrNull { it.coordinate.distanceTo(near) }
        nearest { t in it.refs }?.let { return it }
        if (digits.isEmpty() || digits == t) return null
        return nearest { digits in it.refs }
    }

    fun extraMeters(at: LatLon, track: String?, platforms: List<StationPlatform>): Double {
        val p = platform(track, at, platforms) ?: return 0.0
        val d = p.coordinate.distanceTo(at)
        return if (d >= MINIMUM_METERS) d * DETOUR else 0.0
    }

    fun extraMeters(incoming: Leg, walks: List<Leg>, outgoing: Leg, platforms: List<StationPlatform>): Double {
        val start = walks.firstOrNull()?.from?.coordinate ?: incoming.to.coordinate
        val end = walks.lastOrNull()?.to?.coordinate ?: outgoing.from.coordinate
        return extraMeters(start, incoming.to.track ?: incoming.to.scheduledTrack, platforms) +
            extraMeters(end, outgoing.from.track ?: outgoing.from.scheduledTrack, platforms)
    }
}

/** Platforms around the stations where an itinerary changes trains, from Overpass, kept on disk (iOS `StationPlatforms`). */
object StationPlatforms {
    const val RADIUS = 450.0
    const val CACHE_LIFETIME = 30L * 24 * 3600 * 1000
    /** Nothing found is asked again after a day (a hiccup, or the station got mapped). */
    const val EMPTY_LIFETIME = 24L * 3600 * 1000
    const val CACHE_LIMIT = 300
    private val endpoints = listOf("https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter",
        "https://overpass.private.coffee/api/interpreter")
    private val areas = ConcurrentHashMap<String, List<StationPlatform>>()
    private val fetchedAt = ConcurrentHashMap<String, Long>()
    private val failed = ConcurrentHashMap<String, Long>()
    @Volatile var cacheFile: java.io.File? = null
        set(value) { field = value; cacheLoaded = false }
    @Volatile private var cacheLoaded = false

    fun areaKey(p: LatLon) = String.format(Locale.ROOT, "%.3f,%.3f", p.lat, p.lon)
    fun needsPlatforms(leg: Leg) = leg.mode in StationExits.stationModes

    fun platforms(near: LatLon): List<StationPlatform>? { loadCache(); return areas[areaKey(near)] }
    fun store(platforms: List<StationPlatform>, near: LatLon) { areas[areaKey(near)] = platforms; fetchedAt[areaKey(near)] = System.currentTimeMillis() }
    fun clear() { areas.clear(); fetchedAt.clear(); failed.clear(); cacheLoaded = false }

    fun extraMeters(incoming: Leg, walks: List<Leg>, outgoing: Leg): Double {
        if (!needsPlatforms(incoming) && !needsPlatforms(outgoing)) return 0.0
        val at = walks.lastOrNull()?.to?.coordinate ?: outgoing.from.coordinate
        val list = platforms(at) ?: platforms(incoming.to.coordinate) ?: return 0.0
        return PlatformWalk.extraMeters(incoming, walks, outgoing, list)
    }

    /** Looks up the stations where the itinerary changes between trains; true when new platforms arrived. */
    suspend fun load(it: Itinerary): Boolean = withContext(Dispatchers.IO) {
        loadCache()
        val legs = it.legs
        val now = System.currentTimeMillis()
        var found = false
        for (i in legs.indices) {
            if (!legs[i].isTransit) continue
            val j = (i + 1 until legs.size).firstOrNull { legs[it].isTransit } ?: break
            if (!needsPlatforms(legs[i]) && !needsPlatforms(legs[j])) continue
            if (legs[j].from.track == null && legs[j].from.scheduledTrack == null && legs[i].to.track == null) continue
            val p = legs.subList(i + 1, j).lastOrNull()?.to?.coordinate ?: legs[j].from.coordinate
            val k = areaKey(p)
            if (areas.containsKey(k) && now - (fetchedAt[k] ?: 0L) < (if (areas[k].isNullOrEmpty()) EMPTY_LIFETIME else CACHE_LIFETIME)) continue
            if ((failed[k] ?: 0L) > now - 600_000) continue
            val result = request(p)
            if (result == null) failed[k] = now else { areas[k] = result; fetchedAt[k] = now; found = found || result.isNotEmpty() }
        }
        if (found) saveCache()
        found
    }

    fun query(p: LatLon): String {
        val at = String.format(Locale.ROOT, "%d,%.6f,%.6f", RADIUS.toInt(), p.lat, p.lon)
        return "[out:json][timeout:15];(nwr(around:$at)[\"railway\"=\"platform\"];" +
            "nwr(around:$at)[\"public_transport\"=\"platform\"][\"bus\"!=\"yes\"];);out center tags;"
    }

    fun parse(text: String): List<StationPlatform> {
        val root = JSONObject(text)
        if (root.optString("remark").lowercase().contains("error")) throw java.io.IOException("overpass: " + root.optString("remark"))
        val els = root.getJSONArray("elements")
        return (0 until els.length()).mapNotNull { i ->
            val el = els.optJSONObject(i) ?: return@mapNotNull null
            val c = el.optJSONObject("center")
            val lat = if (el.has("lat")) el.getDouble("lat") else c?.optDouble("lat") ?: return@mapNotNull null
            val lon = if (el.has("lon")) el.getDouble("lon") else c?.optDouble("lon") ?: return@mapNotNull null
            val t = el.optJSONObject("tags") ?: return@mapNotNull null
            val tags = t.keys().asSequence().associateWith { t.optString(it) }
            val refs = PlatformWalk.refs(tags).takeIf { it.isNotEmpty() } ?: return@mapNotNull null
            StationPlatform(refs, LatLon(lat, lon), StationLevels.parse(tags["level"]).firstOrNull())
        }
    }

    private fun request(p: LatLon): List<StationPlatform>? {
        val body = "data=" + URLEncoder.encode(query(p), "UTF-8")
        for (e in endpoints) {
            val text = runCatching {
                val conn = (URL(e).openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"; doOutput = true; connectTimeout = 15_000; readTimeout = 15_000
                    setRequestProperty("Content-Type", "application/x-www-form-urlencoded"); setRequestProperty("User-Agent", BuildConfigInfo.userAgent)
                }
                try { conn.outputStream.use { it.write(body.toByteArray()) }; if (conn.responseCode != 200) null else conn.inputStream.bufferedReader().use { it.readText() } }
                finally { conn.disconnect() }
            }.getOrNull() ?: continue
            return runCatching { parse(text) }.getOrNull() ?: continue
        }
        return null
    }

    @Synchronized
    private fun loadCache() {
        if (cacheLoaded) return
        cacheLoaded = true
        val text = runCatching { cacheFile?.takeIf { it.exists() }?.readText() }.getOrNull() ?: return
        runCatching {
            val root = JSONObject(text)
            for (k in root.keys()) {
                if (areas.containsKey(k)) continue
                val entry = root.getJSONObject(k)
                val list = entry.getJSONArray("p")
                areas[k] = (0 until list.length()).map { i ->
                    val e = list.getJSONObject(i)
                    val r = e.getJSONArray("r")
                    StationPlatform((0 until r.length()).map { r.getString(it) }, LatLon(e.getDouble("lat"), e.getDouble("lon")),
                        if (e.has("level")) e.getDouble("level") else null)
                }
                fetchedAt[k] = entry.getLong("at")
            }
        }
    }

    @Synchronized
    private fun saveCache() {
        val file = cacheFile ?: return
        val root = JSONObject()
        for (k in areas.keys.sortedByDescending { fetchedAt[it] ?: 0L }.take(CACHE_LIMIT)) {
            val list = JSONArray()
            for (p in areas[k].orEmpty()) {
                val o = JSONObject().put("r", JSONArray(p.refs)).put("lat", p.coordinate.lat).put("lon", p.coordinate.lon)
                p.level?.let { o.put("level", it) }
                list.put(o)
            }
            root.put(k, JSONObject().put("at", fetchedAt[k] ?: System.currentTimeMillis()).put("p", list))
        }
        runCatching { val tmp = java.io.File(file.parentFile, file.name + ".tmp"); tmp.writeText(root.toString()); tmp.renameTo(file) }
    }
}

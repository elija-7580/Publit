// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.BuildConfigInfo
import io.github.elija7580.publit.core.LatLon
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

/** A platform of a station from OpenStreetMap or its edge at one track, with the tracks it serves, its floor and its
 *  two ends (iOS `StationPlatform`). Without tracks only the ends count (`ExitAdvice`). */
data class StationPlatform(val refs: List<String>, val coordinate: LatLon, val level: Double? = null,
                           /** The two points of its outline furthest apart; null for a platform mapped as a point. */
                           val ends: List<LatLon>? = null,
                           /** The edge at one track, not the whole platform. */
                           val isEdge: Boolean = false)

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
        fun nearest(match: (StationPlatform) -> Boolean) = platforms.filter { !it.isEdge && match(it) }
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

    // Where the train stands (ExitAdvice, Publit#289)

    /** A platform signed with the track is this far from the feed's stop point at most; an unsigned one is right beside it. */
    const val SIGNED_REACH = 60.0
    const val UNSIGNED_REACH = 25.0

    /** The platforms a train may stop at: the one signed with its track ("2" is "2A" and "2B" together), else every one
     *  right beside the stop point that is not signed with other tracks. One outline per track. */
    fun outlines(at: Place, platforms: List<StationPlatform>): List<PlatformOutline> {
        val track = (at.track ?: at.scheduledTrack)?.takeIf { it.isNotEmpty() }
        fun within(metres: Double) = platforms.filter { p ->
            p.ends?.let { PathGeometry.distanceToLine(at.coordinate, it.first(), it.last()) <= metres } ?: false
        }
        if (track != null) {
            // "5 D-G": a train in some sections only, and where they are is not known.
            if (hasSections(track)) return emptyList()
            val t = normalize(track)
            val near = within(SIGNED_REACH)
            var own = near.filter { t in it.refs }
            if (own.isEmpty() && t.all { it.isDigit() }) {
                // One section beside the stop point brings the others along, which may be a train's length away.
                val sections = { p: StationPlatform -> p.refs.any { isSection(it, t) } }
                if (near.any(sections)) own = within(PlatformOutline.MAX_LENGTH).filter(sections)
            }
            own = own.filter { it.isEdge }.ifEmpty { own }
            if (own.isNotEmpty()) return listOf(outline(own))
        }
        val beside = within(UNSIGNED_REACH).filter { track == null || it.refs.isEmpty() }
        // "2A" and "2B" together again.
        return beside.filter { it.refs.isNotEmpty() }
            .groupBy { p -> p.refs.map { r -> r.takeWhile { it.isDigit() }.ifEmpty { r } } }.values.map(::outline) +
            beside.filter { it.refs.isEmpty() }.map { outline(listOf(it)) }
    }

    private fun outline(sections: List<StationPlatform>) =
        PlatformOutline(sections.flatMap { it.ends.orEmpty() }, sections.firstNotNullOfOrNull { it.level })

    /** "2A" is a section of track 2. */
    private fun isSection(ref: String, track: String) =
        ref.length > track.length && ref.startsWith(track) && ref.drop(track.length).all { it.isLetter() }

    /** "Gleis 5 D-G" names sections after the track. */
    private fun hasSections(track: String): Boolean {
        val words = track.split(' ').filter { it.isNotEmpty() }
        val number = words.indexOfFirst { w -> w.any { it.isDigit() } }
        return number >= 0 && number + 1 < words.size
    }
}

/** Platforms around the stations where an itinerary changes trains, from Overpass, kept on disk (iOS `StationPlatforms`). */
object StationPlatforms {
    const val RADIUS = 450.0
    /** Platforms looked up this close by are the same station's. */
    const val SHARED_RADIUS = 200.0
    /** Bumped when new platforms arrived, so the boarding hints are worked out again. */
    val version = kotlinx.coroutines.flow.MutableStateFlow(0)
    const val CACHE_LIFETIME = 30L * 24 * 3600 * 1000
    /** Nothing found is asked again after a day (a hiccup, or the station got mapped). */
    const val EMPTY_LIFETIME = 24L * 3600 * 1000
    const val CACHE_LIMIT = 300
    private val endpoints = listOf("https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter",
        "https://overpass.private.coffee/api/interpreter")
    private val areas = ConcurrentHashMap<String, List<StationPlatform>>()
    private val centers = ConcurrentHashMap<String, LatLon>()
    private val fetchedAt = ConcurrentHashMap<String, Long>()
    private val failed = ConcurrentHashMap<String, Long>()
    @Volatile var cacheFile: java.io.File? = null
        set(value) { field = value; cacheLoaded = false }
    @Volatile private var cacheLoaded = false

    fun areaKey(p: LatLon) = String.format(Locale.ROOT, "%.3f,%.3f", p.lat, p.lon)
    fun needsPlatforms(leg: Leg) = leg.mode in StationExits.stationModes

    fun platforms(near: LatLon): List<StationPlatform>? { loadCache(); return areas[areaKey(near)] }
    /** Platforms known around `point`, also from a lookup for another point of the same station. */
    fun platformsAround(point: LatLon): List<StationPlatform>? = platforms(point) ?: centers.entries
        .filter { it.value.distanceTo(point) <= SHARED_RADIUS }.minByOrNull { it.value.distanceTo(point) }?.let { areas[it.key] }
    /** Where a train may stand at `place` (`ExitAdvice`). */
    fun outlines(place: Place): List<PlatformOutline> = platformsAround(place.coordinate)?.let { PlatformWalk.outlines(place, it) }.orEmpty()
    fun store(platforms: List<StationPlatform>, near: LatLon) = put(near, platforms, System.currentTimeMillis())
    private fun put(near: LatLon, platforms: List<StationPlatform>, at: Long) {
        val k = areaKey(near)
        areas[k] = platforms; centers[k] = near; fetchedAt[k] = at
    }
    fun clear() { areas.clear(); centers.clear(); fetchedAt.clear(); failed.clear(); cacheLoaded = false }

    fun extraMeters(incoming: Leg, walks: List<Leg>, outgoing: Leg): Double {
        if (!needsPlatforms(incoming) && !needsPlatforms(outgoing)) return 0.0
        val at = walks.lastOrNull()?.to?.coordinate ?: outgoing.from.coordinate
        val list = platforms(at) ?: platforms(incoming.to.coordinate) ?: return 0.0
        return PlatformWalk.extraMeters(incoming, walks, outgoing, list)
    }

    /** Where the itinerary needs platforms: changes between trains with a track, and rides with a boarding hint. */
    fun wanted(legs: List<Leg>): List<LatLon> {
        val out = mutableListOf<LatLon>()
        for (i in legs.indices) {
            if (!legs[i].isTransit) continue
            val j = (i + 1 until legs.size).firstOrNull { legs[it].isTransit } ?: break
            if (!needsPlatforms(legs[i]) && !needsPlatforms(legs[j])) continue
            if (legs[j].from.track == null && legs[j].from.scheduledTrack == null && legs[i].to.track == null) continue
            val p = legs.subList(i + 1, j).lastOrNull()?.to?.coordinate ?: legs[j].from.coordinate
            if (out.none { areaKey(it) == areaKey(p) }) out += p
        }
        for (i in legs.indices) {
            val p = legs[i].to.coordinate
            if (ExitAdvice.needsPlatform(i, legs) && out.none { it.distanceTo(p) <= SHARED_RADIUS }) out += p
        }
        return out
    }

    /** Looks up the stations of `wanted`; true when new platforms arrived. */
    suspend fun load(it: Itinerary): Boolean = withContext(Dispatchers.IO) {
        loadCache()
        val now = System.currentTimeMillis()
        var found = false
        for (p in wanted(it.legs)) {
            val k = areaKey(p)
            if (areas.containsKey(k) && now - (fetchedAt[k] ?: 0L) < (if (areas[k].isNullOrEmpty()) EMPTY_LIFETIME else CACHE_LIFETIME)) continue
            if ((failed[k] ?: 0L) > now - 600_000) continue
            val result = request(p)
            if (result == null) failed[k] = now else { put(p, result, now); found = found || result.isNotEmpty() }
        }
        if (found) { saveCache(); version.value += 1 }
        found
    }

    fun query(p: LatLon): String {
        val at = String.format(Locale.ROOT, "%d,%.6f,%.6f", RADIUS.toInt(), p.lat, p.lon)
        return "[out:json][timeout:15];(nwr(around:$at)[\"railway\"~\"^platform(_edge)?\$\"];" +
            "nwr(around:$at)[\"public_transport\"=\"platform\"][\"bus\"!=\"yes\"];);out geom;"
    }

    @Serializable private data class Point(val lat: Double, val lon: Double)
    @Serializable private data class Bounds(val minlat: Double, val minlon: Double, val maxlat: Double, val maxlon: Double)
    @Serializable private data class Member(val geometry: List<Point?>? = null)
    @Serializable private data class Element(val lat: Double? = null, val lon: Double? = null, val bounds: Bounds? = null,
                                             val geometry: List<Point?>? = null, val members: List<Member>? = null,
                                             val tags: Map<String, String> = emptyMap())
    @Serializable private data class Response(val elements: List<Element>, val remark: String? = null)
    private val json = Json { ignoreUnknownKeys = true }

    fun parse(text: String): List<StationPlatform> {
        val response = json.decodeFromString(Response.serializer(), text)
        // Overpass answers timeouts and overload with 200, no elements and a remark: a failure, not "nothing".
        if (response.remark?.lowercase()?.contains("error") == true) throw java.io.IOException("overpass: " + response.remark)
        return response.elements.mapNotNull { e ->
            // The middle of its bounds, as Overpass' own `center`.
            val lat = e.lat ?: e.bounds?.let { (it.minlat + it.maxlat) / 2 } ?: return@mapNotNull null
            val lon = e.lon ?: e.bounds?.let { (it.minlon + it.maxlon) / 2 } ?: return@mapNotNull null
            val refs = PlatformWalk.refs(e.tags)
            val outline = (e.geometry.orEmpty() + e.members.orEmpty().flatMap { it.geometry.orEmpty() }).filterNotNull().map { LatLon(it.lat, it.lon) }
            val ends = PathGeometry.farthest(outline)?.toList()
            if (refs.isEmpty() && ends == null) return@mapNotNull null
            StationPlatform(refs, LatLon(lat, lon), StationLevels.parse(e.tags["level"]).firstOrNull(), ends, e.tags["railway"] == "platform_edge")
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
                val platforms = (0 until list.length()).map { i ->
                    val e = list.getJSONObject(i)
                    val r = e.getJSONArray("r")
                    StationPlatform((0 until r.length()).map { r.getString(it) }, LatLon(e.getDouble("lat"), e.getDouble("lon")),
                        if (e.has("level")) e.getDouble("level") else null,
                        e.optJSONArray("e")?.let { c -> listOf(LatLon(c.getDouble(0), c.getDouble(1)), LatLon(c.getDouble(2), c.getDouble(3))) },
                        e.optBoolean("edge"))
                }
                put(LatLon(entry.getDouble("lat"), entry.getDouble("lon")), platforms, entry.getLong("at"))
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
                p.ends?.let { e -> o.put("e", JSONArray(listOf(e.first().lat, e.first().lon, e.last().lat, e.last().lon))) }
                if (p.isEdge) o.put("edge", true)
                list.put(o)
            }
            val center = centers[k] ?: continue
            root.put(k, JSONObject().put("lat", center.lat).put("lon", center.lon).put("at", fetchedAt[k] ?: System.currentTimeMillis()).put("p", list))
        }
        runCatching { val tmp = java.io.File(file.parentFile, file.name + ".tmp"); tmp.writeText(root.toString()); tmp.renameTo(file) }
    }
}

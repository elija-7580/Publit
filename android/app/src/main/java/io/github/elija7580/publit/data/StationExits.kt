package io.github.elija7580.publit.data

import io.github.elija7580.publit.BuildConfigInfo
import io.github.elija7580.publit.core.LatLon
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

/**
 * A way out of a station from OpenStreetMap (StationEntrance on iOS): signed with a number or letter in `ref`
 * ("A", "B2", "12") or with a name ("Nord", "Graben"); some have neither and only say where the door is.
 */
data class StationEntrance(val id: Long, val ref: String?, val coordinate: LatLon, val name: String? = null) {
    /** What the sign says: the number, else the name. */
    val label: String? get() = ref ?: name
}

/**
 * The best exit for walks out of a station, metro or railway: "Take exit B2" (StationExits on iOS). Read from
 * Publit's monthly file of Europe's exits ([TILE_BASE], made from OpenStreetMap), elsewhere asked from Overpass,
 * once per station, kept on disk for 30 days ([cacheFile]). The user can pick their own exit per station and
 * destination ([setPreferred]).
 */
object StationExits {
    const val RADIUS = 250.0
    const val NEAR_EXIT = 40.0
    const val NEAR_PATH = 20.0
    /** No door on the way: the signed one at most this much out of the way towards where the walk heads. */
    const val MAX_DETOUR = 150.0
    /** Where the walk heads, for that: this far along it (or its end). */
    const val HEADING_AHEAD = 300.0
    /** Exits of Europe from OpenStreetMap (publit-site tools/exits.py, ODbL): `<tile>.json` per 0.25° tile. */
    const val TILE_BASE = "https://publit.eu/exits/v1/"
    private val endpoints = listOf("https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter",
        "https://overpass.private.coffee/api/interpreter")

    private val areas = ConcurrentHashMap<String, List<StationEntrance>>()
    /** When each area was looked up, for [CACHE_LIFETIME]. */
    private val fetchedAt = ConcurrentHashMap<String, Long>()
    /** Where found entrances are kept between launches (set by the app); null: this session only (tests). */
    @Volatile var cacheFile: java.io.File? = null
        set(value) { field = value; cacheLoaded = false }
    @Volatile private var cacheLoaded = false
    /** Entrances rarely change: an area found is trusted 30 days, one with none found 3 days (iOS StationExits). */
    const val CACHE_LIFETIME = 30L * 24 * 3600 * 1000
    const val EMPTY_LIFETIME = 3L * 24 * 3600 * 1000
    const val CACHE_LIMIT = 400
    private val walks = ConcurrentHashMap<String, String>()
    private val failed = ConcurrentHashMap<String, Long>()

    /** Rides that end in a station building or underground: metro and trains (not trams and buses). */
    val stationModes = setOf("SUBWAY", "METRO", "HIGHSPEED_RAIL", "LONG_DISTANCE", "REGIONAL_RAIL",
        "REGIONAL_FAST_RAIL", "NIGHT_RAIL", "RAIL", "SUBURBAN")

    /** The walk after a ride that ends in a station (metro, train, or any ride whose walk starts below street
     *  level), unless it only changes to another platform of that station (StationExits.leavesStation on iOS). */
    fun leavesStation(legs: List<Leg>, i: Int): Boolean {
        if (i <= 0 || i >= legs.size || legs[i].isTransit) return false
        val walk = legs[i]; val before = legs[i - 1]
        if (!before.isTransit) return false
        val levels = walk.steps.orEmpty().flatMap { listOf(it.fromLevel, it.toLevel) }.filterNotNull()
        val startsBelow = (levels.firstOrNull() ?: 0.0) < 0
        if (!startsBelow && before.mode !in stationModes) return false
        // Known levels: it has to come up to the street. Unknown: a short walk to another train is a change.
        if (levels.isNotEmpty() && startsBelow) return levels.any { it >= 0 }
        val next = legs.getOrNull(i + 1)
        if (next != null && next.mode in stationModes && (walk.distance ?: Double.MAX_VALUE) < 250) return false
        return true
    }

    private fun key(p: LatLon) = String.format(Locale.ROOT, "%.5f,%.5f", p.lat, p.lon)
    fun walkKey(leg: Leg) = key(leg.from.coordinate) + ">" + key(leg.to.coordinate)
    fun areaKey(p: LatLon) = String.format(Locale.ROOT, "%.3f,%.3f", p.lat, p.lon)

    fun entrances(leg: Leg): List<StationEntrance>? { loadCache(); return walks[walkKey(leg)]?.let { areas[it] } }

    fun store(entrances: List<StationEntrance>, leg: Leg, at: Long = System.currentTimeMillis()) {
        val area = areaKey(leg.from.coordinate)
        walks[walkKey(leg)] = area; areas[area] = entrances; fetchedAt[area] = at
    }

    fun clear() { areas.clear(); walks.clear(); failed.clear(); fetchedAt.clear(); tiles.clear(); cacheLoaded = false }

    @Synchronized
    private fun loadCache() {
        if (cacheLoaded) return
        cacheLoaded = true
        val text = runCatching { cacheFile?.takeIf { it.exists() }?.readText() }.getOrNull() ?: return
        runCatching {
            val root = JSONObject(text)
            for (area in root.keys()) {
                if (areas.containsKey(area)) continue
                val entry = root.getJSONObject(area)
                val list = entry.getJSONArray("e")
                areas[area] = (0 until list.length()).map { i ->
                    val e = list.getJSONObject(i)
                    StationEntrance(e.getLong("id"), e.optString("ref").takeIf { it.isNotEmpty() },
                        LatLon(e.getDouble("lat"), e.getDouble("lon")), e.optString("name").takeIf { it.isNotEmpty() })
                }
                fetchedAt[area] = entry.getLong("at")
            }
        }
    }

    /** Writes what is known to disk (the newest [CACHE_LIMIT] stations). */
    @Synchronized
    fun saveCache() {
        val file = cacheFile ?: return
        val root = JSONObject()
        val keep = areas.keys.sortedByDescending { fetchedAt[it] ?: 0L }.take(CACHE_LIMIT)
        for (area in keep) {
            val list = org.json.JSONArray()
            for (e in areas[area].orEmpty()) list.put(JSONObject().put("id", e.id).put("ref", e.ref ?: "").put("name", e.name ?: "")
                .put("lat", e.coordinate.lat).put("lon", e.coordinate.lon))
            root.put(area, JSONObject().put("at", fetchedAt[area] ?: System.currentTimeMillis()).put("e", list))
        }
        runCatching {
            val tmp = java.io.File(file.parentFile, file.name + ".tmp")
            tmp.writeText(root.toString()); tmp.renameTo(file)
        }
    }

    /** Looks up the stations the itinerary leaves on foot; true when it has exit numbers. */
    suspend fun load(it: Itinerary): Boolean = withContext(Dispatchers.IO) {
        loadCache()
        var found = false
        var changed = false
        val now = System.currentTimeMillis()
        for (i in it.legs.indices) {
            if (!leavesStation(it.legs, i)) continue
            val leg = it.legs[i]
            val area = areaKey(leg.from.coordinate)
            walks[walkKey(leg)] = area
            val kept = areas[area]
            if (kept != null) {
                found = found || kept.isNotEmpty()
                val age = now - (fetchedAt[area] ?: now)
                if (age < (if (kept.isEmpty()) EMPTY_LIFETIME else CACHE_LIFETIME)) continue
            }
            val f = failed[area]
            if (f != null && now - f < 300_000) continue
            // Failed: what is kept from before stays in use.
            val result = requestWithRetry(leg.from.coordinate)
            if (result == null) failed[area] = now
            else { areas[area] = result; fetchedAt[area] = now; changed = true; found = found || result.isNotEmpty() }
        }
        if (changed) saveCache()
        // Also when only the disk cache was read: the walks now know their station.
        version.value += 1
        found
    }

    fun query(p: LatLon): String {
        val at = String.format(Locale.ROOT, "%d,%.6f,%.6f", RADIUS.toInt(), p.lat, p.lon)
        return "[out:json][timeout:10];" +
            "(node(around:$at)[\"railway\"~\"^(subway_entrance|train_station_entrance)$\"];" +
            "node(around:$at)[\"public_transport\"=\"entrance\"];);out;"
    }

    private fun request(p: LatLon, servers: List<String> = endpoints): List<StationEntrance>? {
        val body = "data=" + URLEncoder.encode(query(p), "UTF-8")
        for (e in servers) {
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

    /** Tile of Publit's exit file: floor(lat * 4) "_" floor(lon * 4). */
    fun tileKey(p: LatLon) = "${kotlin.math.floor(p.lat * 4).toLong()}_${kotlin.math.floor(p.lon * 4).toLong()}"

    /** Tiles loaded this session (several stations share one). */
    private val tiles = ConcurrentHashMap<String, List<StationEntrance>>()

    /** The doors of a tile file, signs cleaned like Overpass answers. */
    fun parseTile(text: String): List<StationEntrance> {
        val list = JSONObject(text).getJSONArray("entrances")
        return (0 until list.length()).mapNotNull { i ->
            val e = list.optJSONObject(i) ?: return@mapNotNull null
            if (!e.has("lat") || !e.has("lon") || !e.has("id")) return@mapNotNull null
            // optString gives "null" for an explicit JSON null: that is no sign.
            fun text(k: String) = if (e.isNull(k)) null else e.optString(k)
            StationEntrance(e.getLong("id"), text("ref")?.let(::clean), LatLon(e.getDouble("lat"), e.getDouble("lon")),
                text("name")?.let(::cleanName))
        }
    }

    /** Entrances within [RADIUS] from Publit's file; null when there is none for this place or it cannot be loaded. */
    private fun fromTile(p: LatLon): List<StationEntrance>? {
        val key = tileKey(p)
        val all = tiles[key] ?: runCatching {
            val conn = (URL("$TILE_BASE$key.json").openConnection() as HttpURLConnection).apply {
                connectTimeout = 15_000; readTimeout = 15_000; setRequestProperty("User-Agent", BuildConfigInfo.userAgent)
            }
            try { if (conn.responseCode != 200) null else parseTile(conn.inputStream.bufferedReader().use { it.readText() }) }
            finally { conn.disconnect() }
        }.getOrNull()?.also { tiles[key] = it } ?: return null
        return all.filter { it.coordinate.distanceTo(p) <= RADIUS }
    }

    /** Publit's file first. Then each Overpass server once, then the main one again after a short wait: it is often
     *  only busy for a moment (429, 504), and the other public servers are down for days at times (04.12.2026 and
     *  still 15.12.2026 both answered "200" with an error page). */
    private suspend fun requestWithRetry(p: LatLon): List<StationEntrance>? {
        fromTile(p)?.let { return it }
        request(p)?.let { return it }
        kotlinx.coroutines.delay(2_000)
        return request(p, endpoints.take(1))
    }

    fun parse(text: String): List<StationEntrance> {
        val els = JSONObject(text).getJSONArray("elements")
        return (0 until els.length()).mapNotNull { i ->
            val el = els.optJSONObject(i) ?: return@mapNotNull null
            if (!el.has("lat") || !el.has("lon")) return@mapNotNull null
            val tags = el.optJSONObject("tags")
            fun tag(k: String) = tags?.optString(k)?.takeIf { it.isNotEmpty() }
            // A closed or staff-only door is no way out.
            if (tag("access") == "private" || tag("access") == "no" || tag("entrance") == "emergency") return@mapNotNull null
            val ref = (tag("ref") ?: tag("local_ref"))?.let(::clean)
            StationEntrance(el.optLong("id"), ref, LatLon(el.getDouble("lat"), el.getDouble("lon")), tag("name")?.let(::cleanName))
        }
    }

    /** Exit numbers are short ("A", "B2", "12"); longer refs are internal codes, not signs. */
    fun clean(ref: String): String? = ref.trim().takeIf { it.isNotEmpty() && it.length <= 6 && ';' !in it }

    /** Names of exits as on the sign, without the word "exit" ("Ausgang Nord" → "Nord", "Stephansplatz, Ausgang
     *  Graben" → "Graben"), so they read in "Take exit …". Long names are descriptions, not signs. */
    fun cleanName(name: String): String? {
        var s = name.trim()
        for (word in listOf("Ausgang", "Eingang", "Zugang", "Exit", "Entrance", "Uscita", "Sortie", "Salida", "Wyjście", "Výstup")) {
            if (s.length > word.length + 1 && s.lowercase().startsWith(word.lowercase() + " ")) {
                s = s.drop(word.length + 1).trim()
            } else {
                val r = s.indexOf(" $word ", ignoreCase = true)
                if (r >= 0 && r + word.length + 2 < s.length) s = s.substring(r + word.length + 2).trim()
            }
        }
        return s.takeIf { it.isNotEmpty() && it.length <= 24 && ';' !in it }
    }

    // The user's own exit

    /** Exits the user picked, per station and destination: [preferenceKey] → "<OSM id>|<sign>". */
    const val PREFERRED_KEY = "preferredStationExits"
    @Volatile var prefs: android.content.SharedPreferences? = null
    /** Without preferences (tests): kept in memory. */
    private val preferredMemory = ConcurrentHashMap<String, String>()
    /** Bumped when exits arrive or the user picks one, so screens redraw. */
    val version = kotlinx.coroutines.flow.MutableStateFlow(0)

    /** The station (about 100 m) and where the walk goes (about 1 km): the same exit fits the same trip. */
    fun preferenceKey(walk: Leg) = areaKey(walk.from.coordinate) + ">" +
        String.format(Locale.ROOT, "%.2f,%.2f", walk.to.coordinate.lat, walk.to.coordinate.lon)

    private fun preferredAll(): Map<String, String> = prefs?.getString(PREFERRED_KEY, null)?.let { text ->
        runCatching { JSONObject(text).let { o -> o.keys().asSequence().associateWith { o.getString(it) } } }.getOrNull()
    } ?: if (prefs == null) preferredMemory else emptyMap()

    /** Signed exits of the station this walk leaves, one per sign, in sign order: the ones to choose from. */
    fun choices(walk: Leg): List<StationEntrance> {
        val seen = HashSet<String>()
        val cmp = Comparator<String> { a, b -> naturalCompare(a, b) }
        return entrances(walk).orEmpty().filter { e -> e.label?.let { seen.add(it) } ?: false }
            .sortedWith(compareBy(cmp) { it.label ?: "" })
    }

    /** "2" before "10", "A2" before "A10". */
    private fun naturalCompare(a: String, b: String): Int {
        val ra = Regex("\\d+|\\D+").findAll(a.lowercase()).map { it.value }.toList()
        val rb = Regex("\\d+|\\D+").findAll(b.lowercase()).map { it.value }.toList()
        for (i in 0 until minOf(ra.size, rb.size)) {
            val x = ra[i]; val y = rb[i]
            val c = if (x[0].isDigit() && y[0].isDigit()) (x.toBigInteger().compareTo(y.toBigInteger())) else x.compareTo(y)
            if (c != 0) return c
        }
        return ra.size - rb.size
    }

    /** The exit the user picked for this walk's station and destination, if it is still there. */
    fun preferred(walk: Leg): StationEntrance? {
        val saved = preferredAll()[preferenceKey(walk)] ?: return null
        val entrances = entrances(walk) ?: return null
        val parts = saved.split("|", limit = 2)
        parts.firstOrNull()?.toLongOrNull()?.let { id -> entrances.firstOrNull { it.id == id }?.let { return it } }
        // Same sign, another node (the map was edited).
        if (parts.size < 2) return null
        return entrances.firstOrNull { it.label == parts[1] }
    }

    /** Remembers [entrance] for this walk's station and destination; null goes back to the automatic choice. */
    @Synchronized fun setPreferred(entrance: StationEntrance?, walk: Leg) {
        val key = preferenceKey(walk)
        val value = entrance?.let { "${it.id}|${it.label ?: ""}" }
        val p = prefs
        if (p == null) { if (value == null) preferredMemory.remove(key) else preferredMemory[key] = value }
        else {
            val next = preferredAll().toMutableMap().apply { if (value == null) remove(key) else put(key, value) }
            p.edit().putString(PREFERRED_KEY, JSONObject(next as Map<*, *>).toString()).apply()
        }
        version.value += 1
    }

    /** The entrance the route passes through, else the nearest to where it reaches the street, else the first next to the path. */
    fun pick(doors: List<StationEntrance>, path: List<LatLon>, exitPoint: LatLon?, exitAlong: Double?, nodes: Set<Long>): StationEntrance? {
        if (doors.isEmpty()) return null
        // Among equally good doors a signed one (number or name) wins: minBy keeps the first of equals.
        val entrances = doors.filter { it.label != null } + doors.filter { it.label == null }
        fun along(e: StationEntrance) = PathGeometry.locate(e.coordinate, path)
        entrances.filter { it.id in nodes }.minByOrNull { along(it)?.along ?: 0.0 }?.let { return it }
        if (exitPoint != null) {
            val near = entrances.minByOrNull { it.coordinate.distanceTo(exitPoint) }
            if (near != null && near.coordinate.distanceTo(exitPoint) <= NEAR_EXIT) return near
        }
        val limit = exitAlong?.let { it + NEAR_EXIT } ?: Double.MAX_VALUE
        entrances.mapNotNull { e -> along(e)?.takeIf { it.offset <= NEAR_PATH && it.along <= limit }?.let { e to it.along } }
            .minByOrNull { it.second }?.first?.let { return it }
        // No door on the way (rough walk path): the door least out of the way towards where the walk heads.
        val start = path.firstOrNull() ?: return null
        val ahead = PathGeometry.point(minOf(PathGeometry.length(path), HEADING_AHEAD), path) ?: return null
        val straight = start.distanceTo(ahead)
        if (straight <= NEAR_EXIT) return null
        fun detour(e: StationEntrance) = start.distanceTo(e.coordinate) + e.coordinate.distanceTo(ahead) - straight
        return entrances.filter { it.label != null && detour(it) <= MAX_DETOUR }.minByOrNull { detour(it) }
    }
}

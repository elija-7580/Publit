// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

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
import kotlin.math.ceil

/*
 * Station plan (#443, iOS StationPlan.swift): platforms, entrances, lifts, escalators and stairs of a station from
 * OpenStreetMap, by floor, and the way from one platform to another (step-free: lifts only). No routing through
 * the corridors (that needs a routing server with the indoor layout): the nearest lift, escalator or stair
 * between the two floors, straight lines times the indoor detour, and the screen says so.
 */

enum class PlanKind { PLATFORM, ENTRANCE, ELEVATOR, ESCALATOR, STAIRS }

data class StationPlanItem(val id: String, val kind: PlanKind, val coordinate: LatLon, val label: String?, val levels: List<Double>) {
    val connectsLevels get() = kind == PlanKind.ELEVATOR || kind == PlanKind.ESCALATOR || kind == PlanKind.STAIRS
    /** On this floor, or not tagged with one (then shown on every floor). */
    fun isOn(level: Double?) = level == null || levels.isEmpty() || level in levels
}

data class StationPlanWay(val via: StationPlanItem?, val fromLevel: Double?, val toLevel: Double?, val meters: Double,
                          val missingConnection: Boolean) {
    val minutes: Int get() = maxOf(1, ceil(meters / PlatformWalk.SPEED / 60).toInt())
}

data class StationPlan(val items: List<StationPlanItem>) {
    val isEmpty get() = items.isEmpty()
    /** Every floor something is on, top floor first. */
    val levels: List<Double> get() = items.flatMap { it.levels }.distinct().sortedDescending()
    val platforms: List<StationPlanItem>
        get() = items.filter { it.kind == PlanKind.PLATFORM }.sortedWith(compareBy({ order(it.label).first }, { order(it.label).second }))

    fun count(kind: PlanKind) = items.count { it.kind == kind }
    fun itemsOn(level: Double?) = items.filter { it.isOn(level) }

    fun way(a: StationPlanItem, b: StationPlanItem, stepFree: Boolean): StationPlanWay {
        val la = a.levels.firstOrNull(); val lb = b.levels.firstOrNull()
        val straight = a.coordinate.distanceTo(b.coordinate) * PlatformWalk.DETOUR
        if (la == null || lb == null || la == lb) return StationPlanWay(null, la, lb, straight, false)
        fun walk(c: StationPlanItem) = (a.coordinate.distanceTo(c.coordinate) + c.coordinate.distanceTo(b.coordinate)) * PlatformWalk.DETOUR
        val best = items.filter { it.connectsLevels && (!stepFree || it.kind == PlanKind.ELEVATOR) && connects(it, la, lb) }
            .minByOrNull { walk(it) } ?: return StationPlanWay(null, la, lb, straight, true)
        return StationPlanWay(best, la, lb, walk(best), false)
    }

    companion object {
        fun order(label: String?): Pair<Int, String> {
            val l = label.orEmpty()
            return (l.takeWhile { it.isDigit() }.toIntOrNull() ?: Int.MAX_VALUE) to l
        }

        /** A lift stops at both floors; a stair or escalator spans them. */
        fun connects(item: StationPlanItem, a: Double, b: Double): Boolean {
            if (item.levels.size < 2) return false
            if (item.kind == PlanKind.ELEVATOR) return a in item.levels && b in item.levels
            return item.levels.min() <= minOf(a, b) && item.levels.max() >= maxOf(a, b)
        }
    }
}

/** OpenStreetMap's `level` tag: "0", "-1;0", "0-2", "-2--1", "1.5" (iOS `StationLevels`). */
object StationLevels {
    fun parse(raw: String?): List<Double> {
        if (raw == null) return emptyList()
        val out = mutableListOf<Double>()
        for (part in raw.split(';')) {
            val p = part.trim()
            val single = p.toDoubleOrNull()
            if (single != null) { if (sane(single)) out += single; continue }
            if (p.length < 3) continue
            val dash = p.indexOf('-', 1).takeIf { it > 0 } ?: continue
            val lo = p.substring(0, dash).toDoubleOrNull() ?: continue
            val hi = p.substring(dash + 1).toDoubleOrNull() ?: continue
            if (!sane(lo) || !sane(hi) || lo > hi || hi - lo > 20) continue
            var v = lo
            while (v <= hi) { out += v; v += 1 }
        }
        return out.distinct().sorted()
    }

    /** Real floors only: OSM text can hold "Infinity", "NaN" or "1e20" (a range of those never ends). */
    fun sane(v: Double) = v.isFinite() && kotlin.math.abs(v) <= 200

    fun name(level: Double): String = if (level == Math.rint(level)) level.toLong().toString() else level.toString()
}

/** Station plans from Overpass, once per station per app run; only the station's position is sent, when the plan is opened. */
object StationPlans {
    const val RADIUS = 300.0
    const val MAX_ITEMS = 400
    private val endpoints = listOf("https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter",
        "https://overpass.private.coffee/api/interpreter")
    private val areas = ConcurrentHashMap<String, StationPlan>()

    fun areaKey(p: LatLon) = String.format(Locale.ROOT, "%.3f,%.3f", p.lat, p.lon)

    /** The plan around a station, or null when every server failed. */
    suspend fun plan(near: LatLon): StationPlan? = withContext(Dispatchers.IO) {
        areas[areaKey(near)]?.let { return@withContext it }
        val items = request(near) ?: return@withContext null
        StationPlan(items).also { if (items.isNotEmpty()) areas[areaKey(near)] = it }
    }

    fun query(p: LatLon): String {
        val at = String.format(Locale.ROOT, "%d,%.6f,%.6f", RADIUS.toInt(), p.lat, p.lon)
        return "[out:json][timeout:20];(" +
            "nwr(around:$at)[\"railway\"=\"platform\"];" +
            "nwr(around:$at)[\"public_transport\"=\"platform\"][\"bus\"!=\"yes\"];" +
            "node(around:$at)[\"railway\"~\"^(subway|train_station)_entrance$\"];" +
            "nwr(around:$at)[\"highway\"=\"elevator\"];" +
            "way(around:$at)[\"highway\"=\"steps\"];" +
            ");out center tags;"
    }

    fun parse(text: String): List<StationPlanItem> {
        val root = JSONObject(text)
        // Overpass answers timeouts and overload with 200, no elements and a remark: a failure, not "nothing".
        if (root.optString("remark").lowercase().contains("error")) throw java.io.IOException("overpass: " + root.optString("remark"))
        val els = root.getJSONArray("elements")
        val out = mutableListOf<StationPlanItem>()
        val seen = HashSet<String>()
        for (i in 0 until els.length()) {
            val el = els.optJSONObject(i) ?: continue
            val c = el.optJSONObject("center")
            val lat = if (el.has("lat")) el.getDouble("lat") else c?.optDouble("lat") ?: continue
            val lon = if (el.has("lon")) el.getDouble("lon") else c?.optDouble("lon") ?: continue
            val t = el.optJSONObject("tags") ?: continue
            val tags = t.keys().asSequence().associateWith { t.optString(it) }
            val id = el.optString("type").take(1) + el.optLong("id")
            val item = item(id, LatLon(lat, lon), tags) ?: continue
            if (!seen.add(item.id)) continue
            out += item
            if (out.size >= MAX_ITEMS) break
        }
        return out
    }

    fun item(id: String, at: LatLon, tags: Map<String, String>): StationPlanItem? {
        var levels = StationLevels.parse(tags["level"])
        if (levels.isEmpty()) levels = StationLevels.parse(tags["repeat_on"])
        val railway = tags["railway"]
        return when {
            railway == "subway_entrance" || railway == "train_station_entrance" -> StationPlanItem(id, PlanKind.ENTRANCE, at,
                StationExits.clean(tags["ref"].orEmpty()) ?: tags["name"]?.let { StationExits.cleanName(it) }, levels)
            railway == "platform" || tags["public_transport"] == "platform" -> {
                val refs = PlatformWalk.refs(tags)
                StationPlanItem(id, PlanKind.PLATFORM, at, if (refs.isEmpty()) tags["name"] else refs.joinToString("/"), levels)
            }
            tags["highway"] == "elevator" -> StationPlanItem(id, PlanKind.ELEVATOR, at, null, levels)
            tags["highway"] == "steps" -> {
                val conveying = tags["conveying"]?.let { it != "no" } ?: false
                val inside = levels.isNotEmpty() || (tags["indoor"]?.let { it != "no" } == true) || tags["tunnel"] == "yes" || tags["covered"] == "yes"
                if (!conveying && !inside) null
                else StationPlanItem(id, if (conveying) PlanKind.ESCALATOR else PlanKind.STAIRS, at, null, levels)
            }
            else -> null
        }
    }

    private fun request(p: LatLon): List<StationPlanItem>? {
        val body = "data=" + URLEncoder.encode(query(p), "UTF-8")
        for (e in endpoints) {
            val text = runCatching {
                val conn = (URL(e).openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"; doOutput = true; connectTimeout = 20_000; readTimeout = 20_000
                    setRequestProperty("Content-Type", "application/x-www-form-urlencoded"); setRequestProperty("User-Agent", BuildConfigInfo.userAgent)
                }
                try { conn.outputStream.use { it.write(body.toByteArray()) }; if (conn.responseCode != 200) null else conn.inputStream.bufferedReader().use { it.readText() } }
                finally { conn.disconnect() }
            }.getOrNull() ?: continue
            return runCatching { parse(text) }.getOrNull() ?: continue
        }
        return null
    }
}

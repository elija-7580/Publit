// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import io.github.elija7580.publit.core.moveOver
import kotlinx.serialization.json.put
import java.io.File

/**
 * The style of the offline map. The packs hold OpenMapTiles vector tiles, the schema OpenFreeMap's styles read from their
 * source `openmaptiles`, so the online look is kept: the style the map last loaded online is saved, and offline its
 * `openmaptiles` source points at the pack's file (`pmtiles://file://…`, read by MapLibre Native's PMTiles support). Every
 * other remote source (OpenFreeMap's shaded relief) is left out with its layers, so nothing else is fetched. Fonts and
 * symbols keep their online addresses: MapLibre answers them from its own cache when it has them, else the map draws without
 * names. With no saved style (the map never opened online), a plain built-in style draws land, water, roads and buildings.
 */
object OfflineMapStyle {
    const val SOURCE = "openmaptiles"

    fun pmtilesUrl(file: File): String = "pmtiles://file://" + file.absolutePath

    /** [styleJson] with its OpenMapTiles source on [pmtilesUrl] and every other remote source and its layers removed; null if unusable. */
    fun offline(styleJson: String, pmtilesUrl: String): String? {
        val style = runCatching { apiJson.parseToJsonElement(styleJson).jsonObject }.getOrNull() ?: return null
        val sources = (style["sources"] as? JsonObject) ?: return null
        if (SOURCE !in sources) return null
        val dropped = sources.keys.filter { it != SOURCE && isRemote(sources[it]) }.toSet()
        val kept = buildJsonObject {
            for ((name, source) in sources) {
                if (name in dropped) continue
                if (name == SOURCE) put(name, buildJsonObject { put("type", "vector"); put("url", pmtilesUrl) }) else put(name, source)
            }
        }
        val layers = (style["layers"] as? JsonArray).orEmpty().filter { layer ->
            val source = ((layer as? JsonObject)?.get("source") as? JsonPrimitive)?.content
            source == null || source !in dropped
        }
        return JsonObject(style.toMutableMap().apply {
            put("sources", kept)
            put("layers", JsonArray(layers))
        }).toString()
    }

    private fun isRemote(source: JsonElement?): Boolean {
        val o = source as? JsonObject ?: return false
        if ((o["type"] as? JsonPrimitive)?.content == "geojson") return false
        val url = (o["url"] as? JsonPrimitive)?.content
        val tiles = (o["tiles"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content }.orEmpty()
        return (listOfNotNull(url) + tiles).any { it.startsWith("http://") || it.startsWith("https://") }
    }

    /** A plain style on the pack alone: no fonts or symbols to fetch, so it draws with nothing in any cache. */
    fun plain(pmtilesUrl: String, dark: Boolean): String {
        val land = if (dark) "#1B1B1D" else "#F2F1EE"
        val water = if (dark) "#22323F" else "#BFD7EA"
        val green = if (dark) "#1F2A22" else "#DDE9D6"
        val road = if (dark) "#3A3A3E" else "#FFFFFF"
        val major = if (dark) "#55555B" else "#E5E1D8"
        val building = if (dark) "#26262A" else "#E3E0DA"
        fun layer(id: String, type: String, sourceLayer: String, paint: JsonObject, filter: JsonElement? = null) = buildJsonObject {
            put("id", id); put("type", type); put("source", SOURCE); put("source-layer", sourceLayer)
            filter?.let { put("filter", it) }
            put("paint", paint)
        }
        fun classIn(vararg classes: String) = buildJsonArray {
            add(JsonPrimitive("in")); add(JsonPrimitive("class")); classes.forEach { add(JsonPrimitive(it)) }
        }
        return buildJsonObject {
            put("version", 8)
            // The online style's fonts, for the app's own labels: answered from MapLibre's cache when it has them.
            put("glyphs", "https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf")
            put("sources", buildJsonObject { put(SOURCE, buildJsonObject { put("type", "vector"); put("url", pmtilesUrl) }) })
            put("layers", buildJsonArray {
                add(buildJsonObject { put("id", "background"); put("type", "background"); put("paint", buildJsonObject { put("background-color", land) }) })
                add(layer("landcover", "fill", "landcover", buildJsonObject { put("fill-color", green) }))
                add(layer("park", "fill", "park", buildJsonObject { put("fill-color", green) }))
                add(layer("water", "fill", "water", buildJsonObject { put("fill-color", water) }))
                add(layer("waterway", "line", "waterway", buildJsonObject { put("line-color", water); put("line-width", 1.2) }))
                add(layer("building", "fill", "building", buildJsonObject { put("fill-color", building) }))
                add(layer("road-minor", "line", "transportation", buildJsonObject { put("line-color", road); put("line-width", 1.5) },
                    classIn("minor", "service", "track", "path")))
                add(layer("road-major", "line", "transportation", buildJsonObject { put("line-color", major); put("line-width", 2.5) },
                    classIn("motorway", "trunk", "primary", "secondary", "tertiary")))
                add(layer("rail", "line", "transportation", buildJsonObject { put("line-color", "#9A9A9A"); put("line-width", 1.0) },
                    classIn("rail", "transit")))
            })
        }.toString()
    }

    /** The style the map last loaded online, saved by its look ("dark", "liberty", "positron"). */
    fun saved(dir: File?, look: String): String? = dir?.let { File(it, "$look.json") }?.takeIf { it.exists() }?.let { runCatching { it.readText() }.getOrNull() }

    fun save(dir: File?, look: String, json: String) {
        val d = dir ?: return
        runCatching {
            d.mkdirs()
            val tmp = File(d, "$look.json.tmp")
            tmp.writeText(json)
            tmp.moveOver(File(d, "$look.json"))
        }
    }
}

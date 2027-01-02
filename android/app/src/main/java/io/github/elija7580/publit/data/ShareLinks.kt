package io.github.elija7580.publit.data

import android.net.Uri
import io.github.elija7580.publit.core.LatLon
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLDecoder
import java.time.Instant
import java.util.Base64
import java.util.zip.Deflater
import java.util.zip.Inflater
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/**
 * A route as a link (SharedRoute on iOS), the same format on iPhone and Android:
 * `publit://route?i=…&f=…&fl=…&t=…&tl=…&d=…`. `i` is the MOTIS itinerary ID, packed as on iOS
 * (`z` + base64url of raw DEFLATE, `b` + base64url, `s` + plain).
 */
data class SharedRoute(val itineraryId: String?, val fromName: String, val from: LatLon, val toName: String, val to: LatLon,
                       val departure: Instant, val parts: List<RoutePart>? = null) {
    val query: String get() {
        val items = ArrayList<Pair<String, String>>()
        itineraryId?.let { items += "i" to ShareLinks.pack(it) }
        items += listOf("f" to fromName, "fl" to from.apiValue, "t" to toName, "tl" to to.apiValue, "d" to departure.epochSecond.toString())
        parts?.forEachIndexed { index, p ->
            items += "p$index" to "${ShareLinks.pack(p.itineraryId)}~${p.firstLeg}~${p.legCount}"
        }
        return items.joinToString("&") { (k, v) -> k + "=" + ShareLinks.encode(v) }
    }

    /**
     * The shared connection among search results, when the link has no itinerary ID (links from the publit.eu
     * planner before 1 Dec 2026) or the ID no longer works: the route leaving at the shared time, planned or live,
     * at most two minutes off; the closest one wins (SharedRoute.match on iOS).
     */
    fun match(list: List<Itinerary>): Itinerary? {
        fun gap(it: Itinerary): Long {
            val planned = it.legs.firstOrNull()?.let { l -> l.scheduledStartTime ?: l.startTime } ?: it.startTime
            return minOf(kotlin.math.abs(planned.epochSecond - departure.epochSecond), kotlin.math.abs(it.startTime.epochSecond - departure.epochSecond))
        }
        return list.filter { gap(it) <= 120 }.minByOrNull { gap(it) }
    }

    /** Old links and expired route IDs fall back to one search, five minutes before departure. */
    internal suspend fun open(refresh: suspend (String) -> Itinerary, search: suspend (Instant) -> List<Itinerary>): Itinerary? {
        val loaded = try {
            if (parts != null) {
                val fetched = parts.map { it.itineraryId }.distinct().associateWith { refresh(it) }
                RouteBuilder.assemble(parts, fetched)
            } else itineraryId?.let { refresh(it) }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }
        return loaded ?: match(search(departure.minusSeconds(300)))
    }

    companion object {
        private const val MAX_PARTS = 6

        fun of(it: Itinerary, fromName: String, toName: String): SharedRoute {
            val start = it.legs.firstOrNull()?.from; val end = it.legs.lastOrNull()?.to
            val id = it.id.takeIf { id -> it.builtFrom == null && id.isNotEmpty() && !id.startsWith("built|") }
            val parts = it.builtFrom?.takeIf { list ->
                list.size in 1..MAX_PARTS && list.all { p -> p.itineraryId.isNotBlank() && !p.itineraryId.startsWith("built|") }
            }
            return SharedRoute(id, fromName.ifEmpty { start?.name.orEmpty() }, LatLon(start?.lat ?: 0.0, start?.lon ?: 0.0),
                toName.ifEmpty { end?.name.orEmpty() }, LatLon(end?.lat ?: 0.0, end?.lon ?: 0.0), it.legs.firstOrNull()?.scheduledStartTime ?: it.startTime, parts)
        }

        private fun readParts(v: Map<String, String>): List<RoutePart>? {
            val parts = mutableListOf<RoutePart>()
            while (parts.size < MAX_PARTS) {
                val raw = v["p${parts.size}"] ?: break
                // Plain IDs can contain '~', so only split off the last two fields.
                val last = raw.lastIndexOf('~')
                val before = raw.lastIndexOf('~', last - 1)
                if (before < 1) return null
                val first = raw.substring(before + 1, last).toIntOrNull()?.takeIf { it >= 0 } ?: return null
                val count = raw.substring(last + 1).toIntOrNull()?.takeIf { it in 1..99 } ?: return null
                val id = ShareLinks.unpack(raw.substring(0, before))?.takeIf { it.isNotBlank() } ?: return null
                parts += RoutePart(id, first, count)
            }
            return parts.takeIf { it.isNotEmpty() }
        }

        private fun latLon(s: String?): LatLon? = s?.split(",")?.takeIf { it.size == 2 }?.let { p ->
            val a = p[0].trim().toDoubleOrNull(); val b = p[1].trim().toDoubleOrNull()
            if (a != null && b != null && kotlin.math.abs(a) <= 90 && kotlin.math.abs(b) <= 180) LatLon(a, b) else null
        }

        fun parse(query: String): SharedRoute? {
            val v = HashMap<String, String>()
            query.split("&").forEach { pair ->
                val kv = pair.split("=", limit = 2)
                if (kv.size == 2) v[kv[0]] = runCatching {
                    URLDecoder.decode(kv[1].replace("+", "%2B"), "UTF-8")
                }.getOrNull() ?: return null
            }
            val from = latLon(v["fl"]) ?: return null
            val to = latLon(v["tl"]) ?: return null
            val d = v["d"]?.toDoubleOrNull()?.takeIf { it >= 0 && it < 4_102_444_800.0 } ?: return null
            return SharedRoute(v["i"]?.let(ShareLinks::unpack), v["f"].orEmpty(), from, v["t"].orEmpty(), to,
                Instant.ofEpochSecond(d.toLong()), readParts(v))
        }
    }
}

/** Links for other people: `https://publit.eu/open/#route?…` (opens Publit on iPhone and Android, else maps). */
object ShareLinks {
    const val WEB_HOST = "publit.eu"
    private const val WEB_PATH = "/open/"
    private val legacyHosts = listOf("elija-7580.github.io")
    private val legacyPaths = listOf("/publit-site/open/", "/Publit-/open/", "/Publit/open/")

    fun web(appLink: String): String = "https://$WEB_HOST$WEB_PATH#" + appLink.removePrefix("publit://")
    fun route(r: SharedRoute) = web("publit://route?" + r.query)
    /** "Edit in OpenStreetMap" at a stop (wish #60, OSMEdit on iOS): openstreetmap.org's editor, own OSM account. */
    fun osmEdit(at: LatLon): String = String.format(java.util.Locale.ROOT, "https://www.openstreetmap.org/edit#map=19/%.6f/%.6f", at.lat, at.lon)
    fun stop(id: String, name: String, at: LatLon) =
        web("publit://stop/" + encode(id) + "?name=" + encode(name) + "&lat=" + at.lat + "&lon=" + at.lon)

    /** The publit:// link inside a web share link. */
    fun appUrl(fromWeb: Uri): String? {
        if (fromWeb.scheme?.lowercase() != "https") return null
        val host = fromWeb.host?.lowercase() ?: return null
        if (host != WEB_HOST && host !in legacyHosts) return null
        val path = fromWeb.path ?: return null
        if ((listOf(WEB_PATH) + legacyPaths).none { path.startsWith(it.dropLast(1)) }) return null
        val fragment = fromWeb.encodedFragment?.takeIf { it.isNotEmpty() } ?: return null
        return "publit://$fragment"
    }

    private const val UNRESERVED = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    fun encode(s: String): String = buildString {
        s.toByteArray(Charsets.UTF_8).forEach { b ->
            val c = (b.toInt() and 0xFF)
            if (c < 128 && UNRESERVED.indexOf(c.toChar()) >= 0) append(c.toChar()) else append("%" + "%02X".format(c))
        }
    }

    fun pack(id: String): String {
        val data = runCatching { Base64.getDecoder().decode(id) }.getOrNull() ?: return "s$id"
        if (Base64.getEncoder().encodeToString(data) != id) return "s$id"
        val d = Deflater(Deflater.DEFAULT_COMPRESSION, true).apply { setInput(data); finish() }
        val out = ByteArrayOutputStream(); val buf = ByteArray(4096)
        while (!d.finished()) out.write(buf, 0, d.deflate(buf))
        d.end()
        val z = out.toByteArray()
        return if (z.size < data.size) "z" + base64url(z) else "b" + base64url(data)
    }

    fun unpack(s: String): String? {
        if (s.isEmpty()) return null
        val body = s.substring(1)
        return when (s[0]) {
            's' -> body.ifEmpty { null }
            'b' -> fromBase64url(body)?.let { Base64.getEncoder().encodeToString(it) }
            'z' -> fromBase64url(body)?.let { z ->
                runCatching {
                    val inf = Inflater(true).apply { setInput(z) }
                    val out = ByteArrayOutputStream(); val buf = ByteArray(4096)
                    while (!inf.finished()) { val n = inf.inflate(buf); if (n == 0 && (inf.needsInput() || inf.needsDictionary())) break; out.write(buf, 0, n) }
                    inf.end()
                    Base64.getEncoder().encodeToString(out.toByteArray())
                }.getOrNull()
            }
            else -> null
        }
    }

    private fun base64url(b: ByteArray) = Base64.getUrlEncoder().withoutPadding().encodeToString(b)
    private fun fromBase64url(s: String) = runCatching { Base64.getUrlDecoder().decode(s) }.getOrNull()
}

/**
 * Short links for shared routes (ShortLinks on iOS): `https://publit.eu/r/Ab3xK9q` instead of the long
 * `publit.eu/open/#route?i=…` address, with a link preview in messengers ("Spiez → Brig-Glis", day and times, picture).
 * Made by Publit's own server (Publit-core `services/links`) only when someone taps Share; it keeps the route link
 * for 30 days after the trip and forwards to publit.eu/open/. No answer within 3 seconds, or any error: the long link.
 */
object ShortLinks {
    private const val ENDPOINT = "https://${ShareLinks.WEB_HOST}/r"
    private val SHORT = Regex("^https://" + Regex.escape(ShareLinks.WEB_HOST) + "/r/[0-9A-Za-z]{7}$")

    fun isShort(url: String) = SHORT.matches(url)

    suspend fun route(r: SharedRoute, arrival: Instant?, timeZone: String?, lang: String): String {
        val long = ShareLinks.route(r)
        val link = "route?" + r.query
        val body = buildJsonObject {
            put("link", JsonPrimitive(link)); put("lang", JsonPrimitive(lang))
            put("tz", JsonPrimitive(timeZone?.takeIf { runCatching { java.time.ZoneId.of(it) }.isSuccess } ?: java.time.ZoneId.systemDefault().id))
            arrival?.let { put("arrival", JsonPrimitive(it.epochSecond)) }
        }.toString()
        val url = withTimeoutOrNull(3_000) {
            withContext(Dispatchers.IO) {
                runCatching {
                    val c = (URL(ENDPOINT).openConnection() as HttpURLConnection).apply {
                        requestMethod = "POST"; connectTimeout = 3_000; readTimeout = 3_000; useCaches = false; doOutput = true
                        setRequestProperty("Content-Type", "application/json")
                    }
                    // HttpDeadline closes the connection after 3 s in total; the timeouts above only limit silence.
                    try {
                        HttpDeadline.within(c, 3_000) {
                            c.outputStream.use { it.write(body.toByteArray()) }
                            if (c.responseCode != 201) null
                            else Json.parseToJsonElement(c.inputStream.bufferedReader().use { it.readText() })
                                .jsonObject["url"]?.jsonPrimitive?.content
                        }
                    } finally { c.disconnect() }
                }.getOrNull()
            }
        }?.takeIf(::isShort)
        // No cache: the server gives the same route the same address and updates its preview on each share.
        return url ?: long
    }
}

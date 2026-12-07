// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
package io.github.elija7580.publit.ui.map

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import java.io.ByteArrayOutputStream
import java.net.URI
import java.net.URLEncoder
import java.time.OffsetDateTime
import java.time.format.DateTimeParseException

/** Where a navigation inside the map WebView goes. See [OurMapHandoffParser.classify]. */
sealed interface MapNavigation {
    /** A handoff sentinel from the map's own origin (or the legacy `gtapp://` form). The screen acts on it. */
    data class Handoff(val handoff: OurMapHandoff) : MapNavigation

    /** A page the app loads the map from, or `about:blank`. The WebView shows it. */
    data object Internal : MapNavigation

    /** An https page of another site. It opens in the system browser; the WebView stays on the map. */
    data class External(val url: String) : MapNavigation

    /** Anything else: cleartext http from a foreign host, sentinels from a foreign page, `intent:`, `file:` and the like. */
    data object Block : MapNavigation
}

/** One map handoff, parsed and bounded. Values are already percent-decoded. */
sealed interface OurMapHandoff {
    /** `/__gtapp/journey?legs=…`: the planner's chosen itinerary, as the JSON the page sent. */
    data class Journey(val legsJson: String) : OurMapHandoff

    /**
     * `/__gtapp/prices?req=…&keys=…&itins=…`: validated. [itineraries] is the JSON array of itineraries with every
     * leg time converted to a UTC instant, exactly as the MAUI app posted them.
     */
    data class Prices(val req: String, val keys: List<Int>, val itineraries: JsonArray) : OurMapHandoff

    /** `/__gtapp/stop?…`: the station star (or a dock star when [isDock]). */
    data class Stop(val stationId: Int, val onestopId: String, val name: String, val isDock: Boolean) : OurMapHandoff

    /** `/__gtapp/filters?state=…`: the page's filter snapshot, to remember. */
    data class Filters(val state: String) : OurMapHandoff

    /** `/__gtapp/compare?itins=…`: a comparison request. The compare page is removed in MAUI; the screen passes it on. */
    data class Compare(val itinerariesJson: String) : OurMapHandoff

    /** `/__gtapp/offlineboard?id=…`: the station's offline schedule was asked for. This app has none. */
    data class OfflineBoard(val stationId: Int) : OurMapHandoff

    /** `/__gtapp/report?id=…&onestop=…&name=…`: the feedback handoff for a station. */
    data class Report(val stationId: Int, val onestopId: String?, val name: String?) : OurMapHandoff

    /** `/__gtapp/session?reason=expired`: the page's data was refused for want of a session. */
    data object Session : OurMapHandoff

    /** `/__gtapp/location?reason=denied`: the locate button asks for location. */
    data object Location : OurMapHandoff

    /** A payload over its size cap, or a filter snapshot over its cap. Nothing is opened. [kind] names the handoff. */
    data class Refused(val kind: String) : OurMapHandoff

    /** A sentinel this build does not know, or one with missing or malformed values. Cancelled; nothing happens. */
    data object Ignored : OurMapHandoff
}

/** One price request's card answer, as the planner reads it from the server (camelCase JSON). */
@Serializable
data class PriceTotalPart(val currency: String = "", val amount: Double = 0.0)

@Serializable
data class PriceTicketPart(val priceState: String = "")

/** One route's `fares/price` answer. Only the fields the map page needs are read. */
@Serializable
data class JourneyPricePart(
    val totals: List<PriceTotalPart> = emptyList(),
    val tickets: List<PriceTicketPart> = emptyList(),
    val unknownPriceCount: Int = 0,
)

/**
 * The map WebView's handoffs, as pure functions: no Android types, so the unit tests run on the JVM.
 * Mirrors MAUI's `MapHandoffMatcher`, `MapNavigationPolicy`, `RoutePricesRequest` and `RoutePrices`.
 */
object OurMapHandoffParser {
    const val MAX_PAYLOAD_CHARS = 256 * 1024
    const val MAX_FILTER_CHARS = 16 * 1024
    const val MAX_LEGS = 50
    const val MAX_ITINERARIES = 20
    const val MAX_KEY = 19

    private const val LEGACY_PREFIX = "gtapp://"
    private const val MARKER = "/__gtapp/"
    private const val LOOKUP_FAILED = "LookupFailed"
    private val requestIdPattern = Regex("[a-z0-9-]{1,40}")
    private val keyPattern = Regex("[0-9]{1,2}")
    private val idPattern = Regex("[0-9]{1,9}")
    private val currencyPattern = Regex("[A-Z]{3}")
    private val timeFields = listOf("startTime", "endTime", "scheduledStartTime", "scheduledEndTime")

    /**
     * Where a navigation in the map WebView goes. A sentinel is trusted only from [mapBase]'s origin (scheme, host
     * and port). A sentinel from any other page is blocked, as is a foreign http page. A foreign https page is
     * [MapNavigation.External]: it opens in the browser, and the WebView keeps the map.
     */
    fun classify(url: String?, mapBase: String): MapNavigation {
        if (url.isNullOrBlank()) return MapNavigation.Block

        // The legacy scheme has no origin to check. Only a cached copy of the page can emit it.
        if (url.startsWith(LEGACY_PREFIX, ignoreCase = true)) {
            val kind = pathOf(url).substring(LEGACY_PREFIX.length).trimEnd('/')
            return MapNavigation.Handoff(parseHandoff(kind, queryOf(url)))
        }

        if (url.trim().equals("about:blank", ignoreCase = true)) return MapNavigation.Internal

        val uri = try {
            URI(url)
        } catch (e: Exception) {
            return MapNavigation.Block
        }
        val scheme = uri.scheme?.lowercase() ?: return MapNavigation.Block
        val sentinel = pathOf(url).contains(MARKER, ignoreCase = true)

        if (sameOrigin(uri, mapBase)) {
            return if (sentinel) MapNavigation.Handoff(parseSentinel(url)) else MapNavigation.Internal
        }
        if (sentinel) return MapNavigation.Block
        return if (scheme == "https") MapNavigation.External(url) else MapNavigation.Block
    }

    /** The handoff for a `/__gtapp/{kind}?…` URL that the screen already trusts. */
    fun parseSentinel(url: String): OurMapHandoff {
        val path = pathOf(url)
        val at = path.indexOf(MARKER, ignoreCase = true)
        if (at < 0) return OurMapHandoff.Ignored
        val kind = path.substring(at + MARKER.length).trimEnd('/')
        return parseHandoff(kind, queryOf(url))
    }

    /** Parses one handoff by its kind and its (still encoded) query. */
    fun parseHandoff(kind: String, query: String): OurMapHandoff {
        val p = queryParams(query)
        return when (kind.lowercase()) {
            "journey" -> journey(p["legs"])
            "prices" -> prices(p["req"], p["keys"], p["itins"])
            "stop" -> stop(p)
            "filters" -> filters(p["state"])
            "compare" -> compare(p["itins"])
            "offlineboard" -> intId(p["id"])?.let { OurMapHandoff.OfflineBoard(it) } ?: OurMapHandoff.Ignored
            "report" -> report(p)
            "session" -> OurMapHandoff.Session
            "location" -> OurMapHandoff.Location
            else -> OurMapHandoff.Ignored
        }
    }

    /** The entry URL the WebView loads: a web ticket, and the map page as `next`, as MAUI builds it. */
    fun entryUrl(ticket: String, mapBase: String, lang: String, extraQuery: String = "", fragment: String = ""): String {
        val next = "/map/public.html?lang=${encode(lang)}&host=app&askloc=1&prices=1" +
            (if (extraQuery.isEmpty()) "" else "&$extraQuery")
        // The fragment (a saved trip's #gttrip=) goes after the session route, so the redirect keeps it.
        return "${mapBase.trimEnd('/')}/app/session/web?ticket=${encode(ticket)}&next=${encode(next)}$fragment"
    }

    /** Query-string escaping for a value: spaces as %20, never `+`. */
    fun encode(value: String): String = URLEncoder.encode(value, "UTF-8").replace("+", "%20")

    /**
     * Reads the itineraries of a price request and converts every leg time to a UTC instant (MAUI's
     * `JourneyHandoff.NormaliseTimes`). Null when the JSON is malformed or outside the shape the page sends.
     */
    fun normaliseItineraries(json: String): JsonArray? {
        val root = try {
            Json.parseToJsonElement(json)
        } catch (e: Exception) {
            return null
        }
        val itineraries = root as? JsonArray ?: return null
        if (itineraries.isEmpty() || itineraries.size > MAX_ITINERARIES) return null

        val out = ArrayList<JsonElement>(itineraries.size)
        for (itinerary in itineraries) {
            val legs = itinerary as? JsonArray ?: return null
            if (legs.isEmpty() || legs.size > MAX_LEGS) return null
            val legsOut = ArrayList<JsonElement>(legs.size)
            for (leg in legs) {
                val obj = leg as? JsonObject ?: return null
                legsOut.add(normaliseLeg(obj) ?: return null)
            }
            out.add(JsonArray(legsOut))
        }
        return JsonArray(out)
    }

    /** The keys of a price request: distinct integers from 0 to [MAX_KEY], comma-separated. Null when malformed. */
    fun parseKeys(keys: String): List<Int>? {
        val out = ArrayList<Int>()
        val seen = HashSet<Int>()
        for (part in keys.split(',')) {
            if (!keyPattern.matches(part)) return null
            val key = part.toInt()
            if (key > MAX_KEY || !seen.add(key)) return null
            out.add(key)
        }
        return out
    }

    /** One card's answer: the totals (valid currencies only), unknown parts, unchecked tickets. A failed lookup is not unknown. */
    fun summarize(key: Int, price: JourneyPricePart): JsonObject {
        val unchecked = price.tickets.count { it.priceState == LOOKUP_FAILED }
        val unknown = maxOf(0, price.unknownPriceCount - unchecked)
        val totals = price.totals.filter { it.currency.matches(currencyPattern) && it.amount.isFinite() }
        return priceItem(key, totals, unknown, unchecked, failed = false)
    }

    /** A card whose whole request failed: no totals, and `failed` set so the page offers Retry. */
    fun failedItem(key: Int): JsonObject = priceItem(key, emptyList(), 0, 0, failed = true)

    /**
     * The one script the app runs in the page. Only the request id, the card items and their numbers go in; the
     * request id is already checked against [requestIdPattern] by the parser, and every number is written by the
     * JSON builder.
     */
    fun answerScript(req: String, items: List<JsonObject>): String {
        val answer = buildJsonObject {
            put("req", req)
            putJsonArray("results") {
                for (item in items) add(item)
            }
        }
        return "window.gtSetPrices&&window.gtSetPrices($answer)"
    }

    /** The session guard: at most [max] renewals in [windowMillis]. Past that the screen shows its error with Retry. */
    class SessionRenewLimiter(private val windowMillis: Long = 60_000L, private val max: Int = 2) {
        private val starts = ArrayDeque<Long>()

        @Synchronized
        fun tryBegin(nowMillis: Long): Boolean {
            while (starts.isNotEmpty() && nowMillis - starts.first() >= windowMillis) starts.removeFirst()
            if (starts.size >= max) return false
            starts.addLast(nowMillis)
            return true
        }
    }

    internal fun decode(value: String): String {
        if (value.indexOf('%') < 0) return value
        val out = ByteArrayOutputStream(value.length)
        var i = 0
        while (i < value.length) {
            val c = value[i]
            if (c == '%' && i + 2 < value.length && isHex(value[i + 1]) && isHex(value[i + 2])) {
                out.write(value.substring(i + 1, i + 3).toInt(16))
                i += 3
            } else {
                val cp = value.codePointAt(i)
                out.write(String(Character.toChars(cp)).toByteArray(Charsets.UTF_8))
                i += Character.charCount(cp)
            }
        }
        return out.toString("UTF-8")
    }

    internal fun queryParams(query: String): Map<String, String> {
        val out = LinkedHashMap<String, String>()
        for (part in query.split('&')) {
            val eq = part.indexOf('=')
            if (eq <= 0) continue
            val key = decode(part.substring(0, eq))
            if (!out.containsKey(key)) out[key] = decode(part.substring(eq + 1))
        }
        return out
    }

    private fun journey(legs: String?): OurMapHandoff {
        if (legs.isNullOrEmpty()) return OurMapHandoff.Ignored
        if (legs.length > MAX_PAYLOAD_CHARS) return OurMapHandoff.Refused("journey")
        return OurMapHandoff.Journey(legs)
    }

    private fun prices(req: String?, keys: String?, itins: String?): OurMapHandoff {
        if (itins.isNullOrEmpty() || itins.length > MAX_PAYLOAD_CHARS) return OurMapHandoff.Ignored
        if (req == null || !requestIdPattern.matches(req)) return OurMapHandoff.Ignored
        if (keys == null) return OurMapHandoff.Ignored
        val keyList = parseKeys(keys) ?: return OurMapHandoff.Ignored
        val itineraries = normaliseItineraries(itins) ?: return OurMapHandoff.Ignored
        if (itineraries.size != keyList.size) return OurMapHandoff.Ignored
        return OurMapHandoff.Prices(req, keyList, itineraries)
    }

    private fun stop(p: Map<String, String>): OurMapHandoff {
        val id = intId(p["id"]) ?: return OurMapHandoff.Ignored
        val onestop = p["onestop"]?.takeIf { it.isNotBlank() } ?: return OurMapHandoff.Ignored
        val name = p["name"]?.takeIf { it.isNotBlank() } ?: return OurMapHandoff.Ignored
        // A dock is sent as kind=dock with its key starting "dock:"; anything else is a stop.
        val isDock = p["kind"].equals("dock", ignoreCase = true)
        if (isDock && !onestop.startsWith("dock:")) return OurMapHandoff.Ignored
        return OurMapHandoff.Stop(id, onestop, name, isDock)
    }

    private fun filters(state: String?): OurMapHandoff {
        if (state.isNullOrEmpty()) return OurMapHandoff.Ignored
        if (state.length > MAX_FILTER_CHARS) return OurMapHandoff.Refused("filters")
        return OurMapHandoff.Filters(state)
    }

    private fun compare(itins: String?): OurMapHandoff {
        if (itins.isNullOrEmpty()) return OurMapHandoff.Ignored
        if (itins.length > MAX_PAYLOAD_CHARS) return OurMapHandoff.Refused("compare")
        return OurMapHandoff.Compare(itins)
    }

    private fun report(p: Map<String, String>): OurMapHandoff {
        val id = intId(p["id"]) ?: return OurMapHandoff.Ignored
        return OurMapHandoff.Report(
            stationId = id,
            onestopId = p["onestop"]?.takeIf { it.isNotBlank() },
            name = p["name"]?.takeIf { it.isNotBlank() },
        )
    }

    private fun intId(value: String?): Int? =
        value?.takeIf { idPattern.matches(it) }?.toInt()?.takeIf { it > 0 }

    private fun normaliseLeg(leg: JsonObject): JsonObject? {
        val changed = LinkedHashMap<String, JsonElement>()
        for (field in timeFields) {
            val value = leg[field] ?: continue
            if (value is JsonNull) continue
            val text = (value as? JsonPrimitive)?.takeIf { it.isString }?.content ?: return null
            val utc = try {
                OffsetDateTime.parse(text).toInstant().toString()
            } catch (e: DateTimeParseException) {
                return null
            }
            changed[field] = JsonPrimitive(utc)
        }
        return if (changed.isEmpty()) leg else JsonObject(leg + changed)
    }

    private fun priceItem(key: Int, totals: List<PriceTotalPart>, unknown: Int, unchecked: Int, failed: Boolean): JsonObject =
        buildJsonObject {
            put("key", key)
            putJsonArray("totals") {
                for (total in totals) {
                    addJsonObject {
                        put("currency", total.currency)
                        put("amount", total.amount)
                    }
                }
            }
            put("unknown", unknown)
            put("unchecked", unchecked)
            put("failed", failed)
        }

    private fun sameOrigin(uri: URI, base: String): Boolean {
        val baseUri = try {
            URI(base.trim())
        } catch (e: Exception) {
            return false
        }
        val scheme = uri.scheme ?: return false
        val host = uri.host ?: return false
        val baseScheme = baseUri.scheme ?: return false
        val baseHost = baseUri.host ?: return false
        return scheme.equals(baseScheme, ignoreCase = true) &&
            host.equals(baseHost, ignoreCase = true) &&
            effectivePort(uri) == effectivePort(baseUri)
    }

    private fun effectivePort(uri: URI): Int {
        if (uri.port != -1) return uri.port
        return when (uri.scheme?.lowercase()) {
            "https" -> 443
            "http" -> 80
            else -> -1
        }
    }

    /** The URL up to its query or fragment. */
    private fun pathOf(url: String): String {
        val end = url.indexOfFirst { it == '?' || it == '#' }
        return if (end < 0) url else url.substring(0, end)
    }

    /** The query of a URL, without its fragment. */
    private fun queryOf(url: String): String {
        val q = url.indexOf('?')
        if (q < 0) return ""
        val hash = url.indexOf('#', q)
        return if (hash < 0) url.substring(q + 1) else url.substring(q + 1, hash)
    }

    private fun isHex(c: Char): Boolean = c in '0'..'9' || c in 'a'..'f' || c in 'A'..'F'
}

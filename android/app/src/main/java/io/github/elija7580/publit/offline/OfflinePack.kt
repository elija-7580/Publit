// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.offline

import io.github.elija7580.publit.core.LatLon
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.IntBuffer
import java.nio.ShortBuffer
import java.nio.channels.FileChannel
import java.text.Normalizer
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.Locale
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.max

/**
 * The timetable of an area (a country) as one file on the phone (docs/offline-timetables.md), written by
 * `tools/offline/build_packs.py`; the same file as on iOS (`OfflinePack.swift`). It stays on disk and is mapped into
 * memory: opening it costs next to nothing, and Android keeps only the parts in use.
 */
class OfflinePack(source: ByteBuffer) {
    class Damaged : IOException("damaged timetable")
    class NewerFormat : IOException("timetable of a newer format")

    /** What the file says about itself; the catalogue on the server carries the same fields. */
    @Serializable
    data class Info(
        val id: String,
        val country: String,
        val name: String,
        val timezone: String,
        /** First service day packed ("2026-12-20") and how many follow. */
        val firstDay: String,
        val days: Int,
        /** The last day anything runs. */
        val validUntil: String,
        val built: String,
        val stops: Int,
        val lines: Int,
        val trips: Int,
        /** Who the timetable is from, with the licence, to name in the app. */
        val sources: List<String>,
        /** Larger operators are missing: their timetable may not be passed on. */
        val partial: Boolean = false,
        /** South, west, north, east. */
        val box: List<Double>,
    ) {
        fun covers(p: LatLon, margin: Double = 0.1): Boolean =
            box.size == 4 && p.lat >= box[0] - margin && p.lon >= box[1] - margin && p.lat <= box[2] + margin && p.lon <= box[3] + margin
    }

    /** One column of the file, by the kind of its numbers. */
    class Ints(private val b: IntBuffer) { val count = b.limit(); operator fun get(i: Int): Int = b.get(i) }
    class Shorts(private val b: ShortBuffer) { val count = b.limit(); operator fun get(i: Int): Int = b.get(i).toInt() and 0xFFFF }
    class Bytes(private val b: ByteBuffer) { val count = b.limit(); operator fun get(i: Int): Int = b.get(i).toInt() and 0xFF }

    val info: Info
    val zone: ZoneId
    private val firstDate: LocalDate
    val lastServiceDay: Int

    val stopLat: Ints; val stopLon: Ints; val stopName: Ints; val stopPlatform: Ints; val stopId: Ints; val stopParent: Ints
    val routeShort: Ints; val routeLong: Ints; val routeMode: Bytes; val routeColor: Ints; val routeTextColor: Ints; val routeAgency: Ints
    val patternRoute: Ints; val patternHeadsign: Ints; val patternStops: Ints; val patternTrips: Ints; val callStop: Ints; val callFlags: Bytes
    val tripStart: Ints; val tripProfile: Ints; val tripService: Ints; val tripName: Ints
    val profiles: Shorts
    val serviceBits: Bytes
    private val serviceBytes: Int
    val stopCalls: Ints; val atPattern: Ints; val atPosition: Shorts
    val transferStart: Ints; val transferStop: Ints; val transferMetres: Shorts
    /** Search results: stops of one name near each other, sorted by the folded name (`fold`). */
    val placeName: Ints; val placeStop: Ints; val placeCalls: Ints
    private val text: Bytes
    private val textStart: Ints

    val stopCount: Int get() = stopLat.count
    val patternCount: Int get() = patternRoute.count

    init {
        val data = source.duplicate().order(ByteOrder.LITTLE_ENDIAN)
        val size = data.limit()
        if (size < 16 || MAGIC.indices.any { data.get(it) != MAGIC[it].code.toByte() }) throw Damaged()
        if (data.getInt(8) != VERSION) throw NewerFormat()
        val count = data.getInt(12)
        if (count !in 0..199 || 16 + 12 * count > size) throw Damaged()
        val sections = HashMap<Int, ByteBuffer>()
        for (i in 0 until count) {
            val at = 16 + 12 * i
            val offset = data.getInt(at + 4)
            val bytes = data.getInt(at + 8)
            if (offset < 0 || bytes < 0 || offset % 8 != 0 || offset.toLong() + bytes > size) throw Damaged()
            val part = data.duplicate()
            part.position(offset)
            part.limit(offset + bytes)
            sections[data.getInt(at)] = part.slice().order(ByteOrder.LITTLE_ENDIAN)
        }
        fun part(id: Int, stride: Int): ByteBuffer = sections[id]?.takeIf { it.limit() % stride == 0 } ?: throw Damaged()
        fun ints(id: Int) = Ints(part(id, 4).asIntBuffer())
        fun shorts(id: Int) = Shorts(part(id, 2).asShortBuffer())
        fun bytes(id: Int) = Bytes(part(id, 1))

        val meta = part(1, 1).let { b -> ByteArray(b.limit()).also { b.duplicate().get(it) } }
        try {
            info = json.decodeFromString(Info.serializer(), meta.toString(Charsets.UTF_8))
            zone = ZoneId.of(info.timezone)
            firstDate = LocalDate.parse(info.firstDay)
            lastServiceDay = minOf(info.days - 1, ChronoUnit.DAYS.between(firstDate, LocalDate.parse(info.validUntil)).toInt())
        } catch (e: IllegalArgumentException) { throw Damaged() } catch (e: java.time.DateTimeException) { throw Damaged() }
        if (info.days <= 0) throw Damaged()
        text = bytes(2); textStart = ints(3)
        stopLat = ints(10); stopLon = ints(11); stopName = ints(12); stopPlatform = ints(13); stopId = ints(14); stopParent = ints(15)
        routeShort = ints(20); routeLong = ints(21); routeMode = bytes(22); routeColor = ints(23); routeTextColor = ints(24); routeAgency = ints(25)
        patternRoute = ints(30); patternHeadsign = ints(31); patternStops = ints(32); patternTrips = ints(33)
        callStop = ints(34); callFlags = bytes(35)
        tripStart = ints(40); tripProfile = ints(41); tripService = ints(42); tripName = ints(43)
        profiles = shorts(44)
        serviceBits = bytes(50)
        serviceBytes = (info.days + 7) / 8
        stopCalls = ints(60); atPattern = ints(61); atPosition = shorts(62)
        transferStart = ints(70); transferStop = ints(71); transferMetres = shorts(72)
        placeName = ints(80); placeStop = ints(81); placeCalls = ints(82)
        // The columns belong together: a file that passed its checksum always fits, a cut one must not crash later.
        val n = stopLat.count; val trips = tripStart.count; val routes = routeShort.count; val patterns = patternRoute.count
        val fits = listOf(stopLon, stopName, stopPlatform, stopId, stopParent).all { it.count == n } &&
            stopCalls.count == n + 1 && transferStart.count == n + 1 && transferStop.count == transferMetres.count &&
            atPattern.count == atPosition.count && atPattern.count == callStop.count && callFlags.count == callStop.count &&
            patternHeadsign.count == patterns && patternStops.count == patterns + 1 && patternTrips.count == patterns + 1 &&
            patternStops[patterns] == callStop.count && patternTrips[patterns] == trips &&
            tripProfile.count == trips && tripService.count == trips && tripName.count == trips &&
            placeStop.count == placeName.count && placeCalls.count == placeName.count &&
            listOf(routeLong, routeColor, routeTextColor, routeAgency).all { it.count == routes } && routeMode.count == routes &&
            textStart.count > 0 && textStart[textStart.count - 1] == text.count
        if (!fits) throw Damaged()
    }

    /**
     * Looks at every number that points somewhere else in the file. Reading does not check them again, so a file goes
     * through this once, before it is installed.
     */
    fun check() {
        /** Each entry begins where the one before ends, the last one at the end of what they cut into pieces. */
        fun cuts(c: Ints, count: Int): Boolean {
            if (c.count == 0 || c[0] != 0 || c[c.count - 1] != count) return false
            for (i in 1 until c.count) if (c[i - 1] > c[i]) return false
            return true
        }
        fun below(c: Ints, limit: Int): Boolean {
            for (i in 0 until c.count) if (c[i] !in 0 until limit) return false
            return true
        }
        if (!(cuts(textStart, text.count) && cuts(patternStops, callStop.count) && cuts(patternTrips, tripStart.count) &&
                cuts(stopCalls, atPattern.count) && cuts(transferStart, transferStop.count) &&
                below(patternRoute, routeShort.count) && below(callStop, stopCount) && below(atPattern, patternCount) &&
                below(transferStop, stopCount) && below(placeStop, stopCount) && below(tripService, serviceBits.count / serviceBytes))) throw Damaged()
        for (i in 0 until routeMode.count) if (routeMode[i] >= MODES.size) throw Damaged()
        for (i in 0 until atPattern.count) {
            val p = atPattern[i]
            if (atPosition[i] >= patternStops[p + 1] - patternStops[p]) throw Damaged()
        }
        for (p in 0 until patternCount) {
            val last = profiles.count - 2 * (patternStops[p + 1] - patternStops[p])
            for (t in patternTrips[p] until patternTrips[p + 1]) if (tripProfile[t] !in 0..last) throw Damaged()
        }
    }

    fun string(i: Int): String {
        if (i <= 0 || i + 1 >= textStart.count) return ""
        val a = textStart[i]
        val b = textStart[i + 1]
        if (a < 0 || a > b || b > text.count) return ""
        return ByteArray(b - a) { text[a + it].toByte() }.toString(Charsets.UTF_8)
    }

    /** Empty text is stored as string 0. */
    fun optional(i: Int): String? = if (i == 0) null else string(i)

    fun coordinate(stop: Int) = LatLon(stopLat[stop] / 1e6, stopLon[stop] / 1e6)

    /** Whether the service runs on the given packed day. */
    fun runs(service: Int, day: Int): Boolean =
        day >= 0 && day < info.days && serviceBits[service * serviceBytes + (day shr 3)] and (1 shl (day and 7)) != 0

    // Days

    // Within a pattern the last trip's last arrival bounds all others. Derive the
    // maximum civil-day spill once, without scanning profiles when merely opening a file.
    val previousServiceDays: Int by lazy { computeSpan() }

    private fun computeSpan(): Int {
        var latest = 0L
        for (p in 0 until patternCount) {
            val t = patternTrips[p + 1] - 1
            val last = patternStops[p + 1] - patternStops[p] - 1
            if (last < 0 || t !in patternTrips[p] until tripStart.count) continue
            val at = tripProfile[t] + 2 * last
            if (at !in 0 until profiles.count) continue
            latest = maxOf(latest, tripStart[t].toLong() + profiles[at] * UNIT)
        }
        var days = 2
        if (latest >= 70 * 3600) {
            for (d in 0..lastServiceDay) days = max(days, day(startOfDay(d) + latest) - d)
        }
        return days
    }

    /** The packed day a time (seconds since 1970) falls on in the area (may lie outside the file). */
    fun day(seconds: Long): Int = ChronoUnit.DAYS.between(firstDate, Instant.ofEpochSecond(seconds).atZone(zone).toLocalDate()).toInt()

    /** When a packed day's times start: noon minus twelve hours, as GTFS counts (right on days with a clock change). */
    fun startOfDay(day: Int): Long = firstDate.plusDays(day.toLong()).atTime(12, 0).atZone(zone).toEpochSecond() - 43_200

    fun covers(day: Int): Boolean = day in 0..lastServiceDay

    /** The pattern a trip belongs to. */
    fun patternOfTrip(trip: Int): Int {
        var low = 0
        var high = patternCount
        while (low < high) {
            val mid = (low + high) / 2
            if (patternTrips[mid + 1] <= trip) low = mid + 1 else high = mid
        }
        return low
    }

    // Stops

    class Near(val stop: Int, val metres: Double)

    // Round outwards to hundredths of a degree. Cache only the candidates for these
    // windows in this immutable pack, never the final distances from a GPS position.
    private data class Window(val south: Long, val north: Long, val west: Long, val east: Long)
    private val windows = LinkedHashMap<Window, IntArray>()
    private val platforms = LinkedHashMap<String, List<Int>>()

    /** Stops within metres of a point, nearest first. */
    fun stopsNear(p: LatLon, metres: Double): List<Near> {
        val dy = (metres / 0.111).toLong().coerceAtMost(360_000_000L)
        val dx = (metres / 0.111 / max(0.05, cos(Math.toRadians(p.lat)))).toLong().coerceAtMost(360_000_000L)
        val lat = (p.lat * 1e6).toLong()
        val lon = (p.lon * 1e6).toLong()
        fun floorGrid(v: Long) = Math.floorDiv(v, 10000L) * 10000L
        val box = Window(floorGrid(lat - dy), -floorGrid(-lat - dy), floorGrid(lon - dx), -floorGrid(-lon - dx))
        val found = ArrayList<Near>()
        fun consider(i: Int) {
            if (abs(stopLat[i] - lat) > dy || abs(stopLon[i] - lon) > dx) return
            val d = coordinate(i).distanceTo(p)
            if (d <= metres) found += Near(i, d)
        }
        val cached = synchronized(windows) { windows[box] }
        if (cached != null) {
            for (i in cached) consider(i)
        } else {
            val candidates = ArrayList<Int>()
            for (i in 0 until stopCount) {
                val y = stopLat[i]
                if (y < box.south || y > box.north) continue
                val x = stopLon[i]
                if (x < box.west || x > box.east) continue
                if (candidates.size <= 2048) candidates.add(i)
                consider(i)
            }
            // Never reuse a truncated list. Keep the scan outside the lock.
            if (candidates.size <= 2048) synchronized(windows) {
                if (windows.size >= 8) windows.remove(windows.keys.first())
                windows[box] = candidates.toIntArray()
            }
        }
        return found.sortedBy { it.metres }
    }

    /** The stops with this ID, or the platforms of the station with it. */
    fun stops(id: String): List<Int> {
        synchronized(platforms) { platforms[id]?.let { return it } }
        val n = textIndex(id) ?: return emptyList()
        val result = (0 until stopCount).filter { stopId[it] == n || stopParent[it] == n }
        if (id.length <= 512 && result.size <= 256) synchronized(platforms) {
            if (platforms.size >= 16) platforms.remove(platforms.keys.first())
            platforms[id] = java.util.Collections.unmodifiableList(result)
        }
        return result
    }

    /** Where a text stands in the table (stop IDs are looked up rarely: a walk through the bytes is quick enough). */
    private fun textIndex(s: String): Int? {
        val wanted = s.toByteArray()
        if (wanted.isEmpty()) return null
        for (i in 1 until textStart.count - 1) {
            val a = textStart[i]
            if (textStart[i + 1] - a != wanted.size) continue
            // From the end: IDs of one operator all begin alike.
            var k = wanted.size - 1
            while (k >= 0 && text[a + k].toByte() == wanted[k]) k--
            if (k < 0) return i
        }
        return null
    }

    // Search by name

    class PlaceHit(val place: Int, val score: Double)

    /**
     * Places whose name has every word typed at the start of one of its words, the best first: names starting
     * with the text, then busy and near ones.
     */
    fun places(query: String, near: LatLon?, limit: Int): List<PlaceHit> {
        val folded = fold(query)
        val words = folded.split(' ').filter { it.isNotEmpty() }.map { it.toByteArray() }
        if (words.isEmpty()) return emptyList()
        val whole = folded.toByteArray()
        val found = ArrayList<PlaceHit>()
        for (i in 0 until placeName.count) {
            val n = placeName[i]
            if (n + 1 >= textStart.count) continue
            val from = textStart[n]
            val to = textStart[n + 1]
            if (!words.all { hasWord(from, to, it) }) continue
            var score = log10(placeCalls[i] + 1.0)
            if (startsWith(from, to, whole)) score += if (to - from == whole.size) 3 else 1
            if (near != null) score += 3 / (1 + coordinate(placeStop[i]).distanceTo(near) / 20_000)
            found += PlaceHit(i, score)
        }
        return found.sortedWith(compareByDescending<PlaceHit> { it.score }.thenBy { it.place }).take(limit)
    }

    private fun startsWith(from: Int, to: Int, word: ByteArray): Boolean {
        if (from + word.size > to) return false
        for (k in word.indices) if (text[from + k].toByte() != word[k]) return false
        return true
    }

    private fun hasWord(from: Int, to: Int, word: ByteArray): Boolean {
        for (i in from..to - word.size) if ((i == from || text[i - 1] == 32) && startsWith(i, to, word)) return true
        return false
    }

    companion object {
        private const val MAGIC = "PUBLITOT"
        const val VERSION = 1
        val MODES = listOf("WALK", "TRAM", "SUBWAY", "RAIL", "BUS", "FERRY", "CABLE_CAR", "AERIAL_LIFT", "FUNICULAR", "HIGHSPEED_RAIL",
            "LONG_DISTANCE", "NIGHT_RAIL", "REGIONAL_RAIL", "SUBURBAN", "COACH", "AIRPLANE", "OTHER")
        /** No colour (0xFFFFFFFF in the file). */
        const val NONE = -1
        /** Seconds per step of the running times. */
        const val UNIT = 10

        private val json = Json { ignoreUnknownKeys = true }

        fun open(file: File): OfflinePack =
            RandomAccessFile(file, "r").use { f -> OfflinePack(f.channel.map(FileChannel.MapMode.READ_ONLY, 0, f.length())) }

        /** Letters that do not come apart into a base letter and an accent. */
        private val special = mapOf('ß' to "ss", 'ł' to "l", 'ø' to "o", 'đ' to "d", 'ð' to "d", 'æ' to "ae", 'œ' to "oe", 'ı' to "i", 'þ' to "th")

        /**
         * A name as it is searched: lower case, without accents, only letters and digits, "straße" as "str".
         * The names in the file went through the same (`fold` in tools/offline/build_packs.py).
         */
        fun fold(s: String): String {
            val plain = buildString { for (c in s.lowercase(Locale.ROOT)) { val other = special[c]; if (other != null) append(other) else append(c) } }
            val out = StringBuilder()
            Normalizer.normalize(plain, Normalizer.Form.NFD).codePoints().forEach { c ->
                val type = Character.getType(c)
                when {
                    type == Character.NON_SPACING_MARK.toInt() -> {}
                    Character.isLetterOrDigit(c) || type == Character.LETTER_NUMBER.toInt() || type == Character.OTHER_NUMBER.toInt() -> out.appendCodePoint(c)
                    else -> out.append(' ')
                }
            }
            return out.split(' ').filter { it.isNotEmpty() }.joinToString(" ") { if (it.endsWith("strasse")) it.dropLast(4) else it }
        }
    }
}

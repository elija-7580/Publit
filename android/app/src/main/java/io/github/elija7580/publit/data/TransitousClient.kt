package io.github.elija7580.publit.data

import io.github.elija7580.publit.BuildConfigInfo
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import io.github.elija7580.publit.offline.OfflineAnswers
import io.github.elija7580.publit.offline.OfflineArea
import io.github.elija7580.publit.offline.OfflineLibrary
import io.github.elija7580.publit.offline.OfflinePatience
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.concurrent.ConcurrentHashMap

class ApiException(message: String) : IOException(message)

/**
 * Transitous (MOTIS) API, as TransitousClient in the iOS app. Usage policy: open source,
 * non-commercial, identifying User-Agent, visible attribution.
 */
class TransitousClient(
    private val base: String = "https://api.transitous.org",
    private val cacheDir: File? = null,
    /** Overall limit for one whole request, however slowly its answer arrives (Publit#218). */
    private val deadlineMs: Long = HttpDeadline.ROUTER_MS,
    /** Downloaded timetables: they answer when the server cannot be reached (docs/offline-timetables.md). */
    private val offline: OfflineLibrary? = null,
) {
    val json = Json { ignoreUnknownKeys = true; explicitNulls = false; coerceInputValues = true }

    @Serializable
    private data class Entry(val url: String, val body: String, val at: Long, val nearby: NearbyQuery? = null)
    private val memory = ConcurrentHashMap<String, Entry>()

    /** Departures around a point; `modes` from ModeFilter.apiValue, null for all. */
    /** `overlay` false: without the extra live sources; the caller adds them with LiveOverlay.applyStopTimesInStages. */
    suspend fun departures(near: LatLon, radius: Int, count: Int, modes: String? = null, overlay: Boolean = true): StopTimesResponse {
        val q = mutableListOf("center" to near.apiValue, "withAlerts" to "true", "radius" to radius.toString(), "n" to count.toString())
        q += "fetchStops" to "true"
        modes?.let { q += "mode" to it }
        val body = get("/api/v6/stoptimes", q, maxAgeSeconds = 20,
            nearby = NearbyQuery(near.apiValue, radius, count, modes))
        return off {
            val res = json.decodeFromString(StopTimesResponse.serializer(), body)
            if (!overlay || res.isFromOfflineTimetable) res else res.copy(stopTimes = io.github.elija7580.publit.live.LiveOverlay.applyStopTimes(res.stopTimes))
        }
    }

    /** Departures at a stop; `radius` also includes the other platforms of the station. */
    suspend fun departures(stopId: String, count: Int, radius: Int? = null, modes: String? = null,
                           time: java.time.Instant? = null, window: Int? = null, maxAge: Long = 15, overlay: Boolean = true): StopTimesResponse {
        val q = mutableListOf("stopId" to stopId, "n" to count.toString(), "withAlerts" to "true")
        if (time == null && window == null) q += "fetchStops" to "true"
        time?.let { q += "time" to it.toString() }
        window?.let { q += "window" to it.toString() }
        radius?.let { q += "radius" to it.toString() }
        modes?.let { q += "mode" to it }
        val body = get("/api/v6/stoptimes", q, maxAgeSeconds = maxAge)
        return off {
            val res = json.decodeFromString(StopTimesResponse.serializer(), body)
            if (!overlay || res.isFromOfflineTimetable) res else res.copy(stopTimes = io.github.elija7580.publit.live.LiveOverlay.applyStopTimes(res.stopTimes))
        }
    }

    /** Places and stops for a search text, nearby ones first. `type` asks for one kind only ("STOP"). */
    suspend fun geocode(text: String, near: LatLon?, language: String, type: String? = null): List<GeocodeMatch> {
        val q = mutableListOf("text" to text, "numResults" to "15", "language" to language)
        type?.let { q += "type" to it }
        near?.let { q += "place" to LatLon.format(it.lat, 2) + "," + LatLon.format(it.lon, 2); q += "placeBias" to "5" }
        val body = get("/api/v1/geocode", q, 3600)
        return off { json.decodeFromString(kotlinx.serialization.builtins.ListSerializer(GeocodeMatch.serializer()), body) }
    }

    /** `found` with the stops round the corner on top when a bare word ("Campus") brought none of them:
     *  asked again with the town's name (wish #75, Publit#453). The extra answers may fail. */
    suspend fun withTownStops(found: List<GeocodeMatch>, text: String, near: LatLon?, language: String): List<GeocodeMatch> {
        if (near == null || !SearchBias.needsTownSearch(text, found, near)) return found
        return try {
            val here = reverseGeocode(LatLon(Math.round(near.lat * 100) / 100.0, Math.round(near.lon * 100) / 100.0), language)
            val town = SearchBias.town(here, text) ?: return found
            SearchBias.addingTownStops(geocode("$text $town", near, language, "STOP"), found, text, near)
        } catch (e: kotlinx.coroutines.CancellationException) { throw e } catch (e: Exception) { found }
    }

    /** What lies at a point (ChooseOnMapView on iOS): nearest addresses and places first. */
    suspend fun reverseGeocode(at: LatLon, language: String): List<GeocodeMatch> {
        val body = get("/api/v1/reverse-geocode",
            listOf("place" to LatLon.format(at.lat, 5) + "," + LatLon.format(at.lon, 5), "language" to language), 86_400)
        return off { json.decodeFromString(kotlinx.serialization.builtins.ListSerializer(GeocodeMatch.serializer()), body) }
    }

    /** Routes; `maxWalk` (s) to the first and from the last stop. `time` null = now. */
    suspend fun plan(from: LatLon, to: LatLon, time: java.time.Instant?, arriveBy: Boolean, maxWalk: Int = 1800,
                     pageCursor: String? = null, options: RouteOptions = RouteOptions(), fromStop: String? = null,
                     vias: List<PlanVia> = emptyList(), area: AreaPlan.StreetLegs? = null,
                     legAlternatives: Boolean = wantsLegAlternatives(time), overlay: Boolean = true,
                     toStop: String? = null): PlanResponse {
        var q = mutableListOf(
            // A stop ID starts at the stop itself (planning from a vehicle: the router can board it there again).
            "fromPlace" to planPlace(from, fromStop), "toPlace" to planPlace(to, toStop), "arriveBy" to arriveBy.toString(),
            "useRoutedTransfers" to "true", "maxPreTransitTime" to maxWalk.toString(), "withFares" to "true",
            // At least two minutes for every change (TransferTime): no bus one timetable minute after the U-Bahn.
            "minTransferTime" to TransferTime.MINIMUM_MINUTES.toString(),
            "maxPostTransitTime" to maxWalk.toString(), "maxDirectTime" to "3600", "directModes" to "WALK",
        )
        if (options.preTransitModes != listOf("WALK")) q += "preTransitModes" to options.preTransitModes.joinToString(",")
        if (options.postTransitModes != listOf("WALK")) q += "postTransitModes" to options.postTransitModes.joinToString(",")
        options.transitModesValue?.let { q += "transitModes" to it }
        options.maxTransfers?.let { q += "maxTransfers" to it.toString() }
        if (options.wheelchair) q += "pedestrianProfile" to "WHEELCHAIR"
        // Own bike on board: only rides that carry bikes.
        if (options.bikeAlong) q += "requireBikeTransport" to "true"
        time?.let { q += "time" to it.toString() }
        pageCursor?.let { q += "pageCursor" to it }
        // Stops in between (wish #35), in order: only routes through them, staying at least that long at each
        // (0 = riding through); at most two, what the server takes.
        q += PlanVia.query(vias)
        // "Arrive by" without slower direct rides: with them the server adds routes from the destination to the start
        // (Publit#188); `facing` below stays as a safety net.
        q += SmartRouting.queryItems(arriveBy, legAlternatives)
        // "Anywhere nearby" (Publit#223): the area ends' street legs in place of the usual walk.
        area?.let { q = AreaPlan.query(q, it).toMutableList() }
        val body = get("/api/v6/plan", q, if (time == null) 20 else 60, if (options.isSlowSearch || area != null) 45_000 else 20_000)
        val res = off { json.decodeFromString(PlanResponse.serializer(), body).facing(from, to) }
        // Own tickets: rides they do not cover (an IC filed as plain RAIL, a train abroad) come out here;
        // so do long-distance trains by name with "Without long-distance trains".
        val covered = if (!options.filtersRides) res.itineraries else res.itineraries.filter(options::allows)
        // The line of each ride without the server's detours over other tracks (LegShape, Publit#114).
        // Not asked for the next vehicles per ride: the server still sends an empty list each, which would read as
        // "no backup". Null says "not asked"; the live refresh fills them in.
        val speed = SmartRouting.ownWalkSpeed()
        val tidy = off { covered.map { TransferTime.natural(LegShape.tidy(if (legAlternatives) it else it.copy(legs = it.legs.map { l -> l.copy(alternatives = null) })), speed) } }
        // overlay = false: the caller adds the extra live sources once the routes are on screen (PlanViewModel), so
        // a slow source (ÖBB, Wiener Linien …) no longer holds the whole list back for up to 4 s.
        val isOffline = res.itineraries.any { OfflineAnswers.isOffline(it.id) }
        return res.copy(itineraries = if (overlay && !isOffline) io.github.elija7580.publit.live.LiveOverlay.apply(tidy) else tidy)
    }

    /** Cycling or driving the whole way, for the comparison under the routes (reused for 15 min). */
    suspend fun streetRoutes(from: LatLon, to: LatLon, time: java.time.Instant?, arriveBy: Boolean, mode: String): List<Itinerary> {
        val q = mutableListOf("fromPlace" to from.apiValue, "toPlace" to to.apiValue, "arriveBy" to arriveBy.toString(),
            "transitModes" to "", "directModes" to mode, "maxDirectTime" to "21600")
        time?.let { q += "time" to it.toString() }
        // "Use my cycling speed": the bike comparison at your own pace.
        if (mode == "BIKE") SmartRouting.ownCyclingSpeed()?.let { q += "cyclingSpeed" to it.toString() }
        var direct = off { json.decodeFromString(PlanResponse.serializer(), get("/api/v6/plan", q, 900)).direct }
        // An answer that cannot be true (tester feedback 12.12.2026: 1 min by car for a 15 min drive, right
        // again half an hour later) is asked once more past the cache, and never shown.
        if (direct.any { !plausibleStreetRoute(it.duration, from, to, mode) }) {
            direct = off { json.decodeFromString(PlanResponse.serializer(), get("/api/v6/plan", q, 0)).direct }
        }
        return direct.filter { plausibleStreetRoute(it.duration, from, to, mode) }
    }

    /**
     * No street route is faster door to door than this in a straight line (m/s): 160 km/h by car, 54 km/h by
     * bike, 14 km/h on foot. Under a kilometre anything goes (rounding, a start snapped to the road).
     */
    fun plausibleStreetRoute(durationSeconds: Int, from: LatLon, to: LatLon, mode: String): Boolean {
        val metres = from.distanceTo(to)
        if (metres <= 1_000) return true
        val top = when (mode) { "CAR" -> 45.0; "BIKE" -> 15.0; else -> 4.0 }
        return durationSeconds >= metres / top
    }

    /** Stops in a box, for the station map. */
    suspend fun mapStops(min: LatLon, max: LatLon, zoom: Int): List<MapStop> {
        val body = get("/api/v6/map/stops", listOf("min" to min.apiValue, "max" to max.apiValue, "zoom" to zoom.toString()), 3600)
        return off { json.decodeFromString(kotlinx.serialization.builtins.ListSerializer(MapStop.serializer()), body) }
    }

    /** Vehicle segments in a box and time window, for the live map. */
    suspend fun mapTrips(min: LatLon, max: LatLon, zoom: Int, start: java.time.Instant, end: java.time.Instant): List<TripSegment> =
        try { mapTripsOnce(min, max, zoom, start, end) } catch (e: ApiException) {
            // A busy area: the server refuses more vehicles than it counts in one answer ("too many trips", HTTP 422,
            // iOS diagnostics Dec 2026). Half the time ahead has about half of them, still longer than the next refresh.
            if (e.message?.lowercase()?.contains("too many trips") != true) throw e
            mapTripsOnce(min, max, zoom, start, start.plusMillis(java.time.Duration.between(start, end).toMillis() / 2))
        }

    private suspend fun mapTripsOnce(min: LatLon, max: LatLon, zoom: Int, start: java.time.Instant, end: java.time.Instant): List<TripSegment> {
        val body = get("/api/v6/map/trips", listOf(
            "min" to min.apiValue, "max" to max.apiValue, "zoom" to zoom.toString(), "startTime" to start.toString(), "endTime" to end.toString(),
            "precision" to if (zoom >= 14) "5" else "4"), 15)
        // Zoomed out over several countries the answer is about 1 MB: never parsed on the main thread.
        return off { json.decodeFromString(kotlinx.serialization.builtins.ListSerializer(TripSegment.serializer()), body) }
    }

    /** Bike and scooter sharing stations and free vehicles in a box. */
    suspend fun rentals(min: LatLon, max: LatLon): RentalsResponse {
        val body = get("/api/v1/rentals", listOf(
            "min" to min.apiValue, "max" to max.apiValue, "withProviders" to "false", "withStations" to "true", "withVehicles" to "true", "withZones" to "false"), 60)
        return off { json.decodeFromString(RentalsResponse.serializer(), body) }
    }

    /** A combined route has no server ID of its own. Refresh its planned parts (#437). */
    suspend fun refresh(route: Itinerary): Itinerary = RouteBuilder.refresh(route) { refresh(it) }

    /** New live times for a planned route (refresh-itinerary). */
    suspend fun refresh(itineraryId: String): Itinerary {
        // A departure followed from a board is a slice of /trip, not an itinerary ID on the server.
        OnBoardPlan.parseRide(itineraryId)?.let { ref ->
            val fresh = TripLive.withExtraSources(trip(ref.tripId))
            return OnBoardPlan.refreshed(itineraryId, fresh) ?: throw IllegalStateException("ride no longer found")
        }
        // A route planned from a vehicle (OnBoardPlan): the ride from the vehicle's trip, the rest from its planned route.
        OnBoardPlan.decodeId(itineraryId)?.let { ref ->
            val rest = ref.rest?.let { refreshPlanned(it) }
            // Where Transitous has no live times (Austria), the extra sources' delay (late train, 09.12.2026).
            return OnBoardPlan.refreshed(ref, TripLive.withExtraSources(trip(ref.tripId)), rest) ?: throw IllegalStateException("ride no longer found")
        }
        return refreshPlanned(itineraryId)
    }

    private suspend fun refreshPlanned(itineraryId: String): Itinerary {
        require(itineraryId.isNotBlank() && !itineraryId.startsWith("built|")) { "Missing source route" }
        val body = get("/api/v6/refresh-itinerary", refreshQuery(itineraryId, SmartRouting.isEnabled), 0)
        val tidy = off { TransferTime.natural(LegShape.tidy(json.decodeFromString(Itinerary.serializer(), body)), SmartRouting.ownWalkSpeed()) }
        return if (OfflineAnswers.isOffline(itineraryId)) tidy else io.github.elija7580.publit.live.LiveOverlay.apply(tidy, budget = 3000)
    }

    /** One vehicle's whole trip, with live stop times. */
    suspend fun trip(id: String): Itinerary {
        val body = get("/api/v6/trip", listOf("tripId" to id), 15)
        return off { LegShape.tidy(json.decodeFromString(Itinerary.serializer(), body)) }
    }

    /**
     * Parsing and shaping answers off the main thread. `get` only moved the download to IO: the
     * JSON (a route list, a live map of several countries, about 1 MB) was then parsed on the caller's
     * thread, which for screens is the main thread, and the app froze for a moment on every refresh.
     */
    private suspend fun <T> off(block: suspend () -> T): T = withContext(Dispatchers.Default) { block() }

    /** One slot per filter. A GPS refinement may reuse a fresh board only for the same query. */
    @Serializable
    internal data class NearbyQuery(val center: String, val radius: Int, val count: Int, val modes: String?) {
        fun matches(saved: NearbyQuery?, offline: Boolean): Boolean {
            if (saved == null || modes != saved.modes) return false
            if (!offline && (radius != saved.radius || count != saved.count)) return false
            val a = LatLon.fromApi(center) ?: return false
            val b = LatLon.fromApi(saved.center) ?: return false
            return a.distanceTo(b) < if (offline) 400.0 else 150.0
        }
    }

    private fun nearbyKey(modes: String?) = "$base/nearby|${modes.orEmpty()}"

    /** The last Nearby board (shown at once while GPS and network start). Never re-date a fallback. */
    suspend fun lastNearby(maxAgeSeconds: Long, modes: String?): Pair<StopTimesResponse, LatLon>? = withContext(Dispatchers.IO) {
        val key = nearbyKey(modes)
        val last = memory[key] ?: diskCopy(key, nearby = true) ?: return@withContext null
        if (System.currentTimeMillis() - last.at !in 0L until maxAgeSeconds * 1000) return@withContext null
        val center = last.nearby?.takeIf { it.modes == modes }?.center?.let { LatLon.fromApi(it) } ?: return@withContext null
        runCatching { json.decodeFromString(StopTimesResponse.serializer(), last.body) to center }.getOrNull()
    }

    private fun diskCopy(key: String, nearby: Boolean): Entry? {
        val file = diskDir?.let { File(it, fileName(key)) }?.takeIf { it.isFile } ?: return null
        return runCatching {
            // Exact URLs keep the existing on-disk format. Shared Nearby slots also store the original request.
            if (nearby) json.decodeFromString(Entry.serializer(), file.readText())
            else Entry(key, file.readText(), file.lastModified())
        }.getOrNull()
    }

    /** Set while screens show a disk copy because the network failed (OfflineNote). */
    val offlineFrom = kotlinx.coroutines.flow.MutableStateFlow<Long?>(null)
    /** Set while screens show times worked out on the phone from a downloaded timetable: its area. */
    val offlineArea = kotlinx.coroutines.flow.MutableStateFlow<OfflineArea?>(null)
    private val patience = OfflinePatience()

    private val diskDir: File? = cacheDir?.let { File(it, "responses").apply { mkdirs() } }
    private val diskWritten = ConcurrentHashMap<String, Long>()

    /** Stable short file name for a key (FNV-1a, 64 bit), as ResponseCache on iOS. */
    private fun fileName(key: String): String {
        var h = -0x340d631b7bdddcdbL
        for (b in key.toByteArray()) { h = h xor (b.toLong() and 0xff); h *= 0x100000001b3L }
        return java.lang.Long.toHexString(h)
    }

    /** Disk copies older than a week go, and the oldest above 60 MB (called at launch). */
    fun pruneDisk() {
        val files = diskDir?.listFiles()?.sortedByDescending { it.lastModified() } ?: return
        var total = 0L
        val weekAgo = System.currentTimeMillis() - 7 * 24 * 3600_000L
        for (f in files) { total += f.length(); if (total > 60L * 1024 * 1024 || f.lastModified() < weekAgo) f.delete() }
    }

    /** Identical requests that overlap share one download (two screens, a quick reload; RequestCoalescer on iOS). */
    private val running = ConcurrentHashMap<String, kotlinx.coroutines.Deferred<String>>()
    private val scope = kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.SupervisorJob() + Dispatchers.IO)

    private suspend fun get(path: String, query: List<Pair<String, String>>, maxAgeSeconds: Long, readTimeoutMs: Int = 20_000,
                            nearby: NearbyQuery? = null): String {
        val qs = query.joinToString("&") { (k, v) -> k + "=" + URLEncoder.encode(v, "UTF-8") }
        val url = "$base$path?$qs"
        val timetable = offline?.request(url)
        // Routes and vehicles from a downloaded timetable, and the pages after them: only the phone knows them.
        if (OfflineAnswers.Request.of(url)?.offlineId != null) {
            return timetable?.let { fromTimetable(it, note = false) }
                ?: throw ApiException(L10n.t("The offline timetable was updated or deleted. Search again."))
        }
        val cacheKey = if (nearby == null) url else nearbyKey(nearby.modes)
        memory[cacheKey]?.let {
            if (System.currentTimeMillis() - it.at in 0L until maxAgeSeconds * 1000 &&
                (it.url == url || nearby?.matches(it.nearby, offline = false) == true)) return it.body
        }
        val extra = PlanBudget.isExtra()
        // The shared download runs in the client's own scope, so one caller leaving does not cancel it for the others.
        // An extra never shares its download with the person's search: an extra may wait for allowance (up to 20 s).
        val key = if (extra && PlanBudget.isLimited(url)) "$url#extra" else url
        val job = running.computeIfAbsent(key) {
            scope.async(start = kotlinx.coroutines.CoroutineStart.LAZY) {
                try { download(url, maxAgeSeconds, readTimeoutMs, extra, timetable, cacheKey, nearby) } finally { running.remove(key) }
            }
        }
        job.start()
        // Where a downloaded timetable knows the area and the connection is too slow to be of use (one bar in a
        // valley), the timetable answers after `patience`. An extra may wait for allowance: nobody is waiting for it.
        if (timetable != null && !extra) {
            kotlinx.coroutines.withTimeoutOrNull(patience.currentMs) { job.await() }?.let { return it }
            fromTimetable(timetable, note = true)?.let { patience.ranOut(); return it }
        }
        return job.await()
    }

    private suspend fun fromTimetable(request: OfflineAnswers.Request, note: Boolean): String? = withContext(Dispatchers.Default) {
        val answer = offline?.answer(request) ?: return@withContext null
        val body = answer.body(request.kind)
        if (note) { offlineFrom.value = null; offlineArea.value = answer.area }
        body
    }

    /**
     * Without the server: times come from the downloaded timetable first (an old copy of a board shows what has
     * left), names and places from the copy, which also knows addresses.
     */
    private suspend fun withoutServer(timetable: OfflineAnswers.Request?, copy: () -> String?): String? {
        val copyFirst = timetable == null || timetable.kind == OfflineAnswers.Kind.GEOCODE || timetable.kind == OfflineAnswers.Kind.STOPS
        if (copyFirst) copy()?.let { return it }
        timetable?.let { fromTimetable(it, note = true) }?.let { return it }
        return if (copyFirst) null else copy()
    }

    private suspend fun download(url: String, maxAgeSeconds: Long, readTimeoutMs: Int, extra: Boolean,
                                 timetable: OfflineAnswers.Request?, cacheKey: String, nearby: NearbyQuery?): String {
        fun offlineCopy(): String? {
            if (maxAgeSeconds <= 0) return null
            val hit = memory[cacheKey] ?: diskCopy(cacheKey, nearby != null) ?: return null
            if (!canServeOffline(maxAgeSeconds, System.currentTimeMillis() - hit.at)) return null
            if (hit.url != url && nearby?.matches(hit.nearby, offline = true) != true) return null
            offlineFrom.value = hit.at
            offlineArea.value = null
            return hit.body
        }
        // Route searches and map vehicles: Transitous' allowance per IP (PlanBudget).
        val limited = PlanBudget.isLimited(url)
        val (status, body) = try {
            withRetry {
                if (limited) PlanBudget.shared.enter(extra)
                var answer: Int? = null
                try { gate.withPermit { fetch(url, readTimeoutMs) }.also { answer = it.first } }
                finally { if (limited) PlanBudget.shared.leave(answer) }
            }
        } catch (e: IOException) {
            if (!isOffline(e)) throw e
            return withoutServer(timetable, ::offlineCopy) ?: throw e
        }
        if (status !in 200..299) {
            if (status >= 500) withoutServer(timetable, ::offlineCopy)?.let { return it }
            if (status == 429) throw ApiException(L10n.t("Transitous is busy right now. Try again in a moment."))
            val message = runCatching { json.decodeFromString(ServerError.serializer(), body).error }.getOrNull()
            // A date the server has no timetable for (it keeps about a year): in words, not the server's English (as iOS).
            if (message != null && message.lowercase().contains("outside of loaded timetable")) {
                throw ApiException(L10n.t("There is no timetable for this date. Choose a date closer to today."))
            }
            throw ApiException(message ?: L10n.f("Server error (HTTP %lld).", status))
        }
        if (memory.size > 40) memory.clear()
        val now = System.currentTimeMillis()
        val entry = Entry(url, body, now, nearby)
        if (maxAgeSeconds > 0) memory[cacheKey] = entry
        patience.reached()
        offlineFrom.value = null
        offlineArea.value = null
        // Offline copy, at most every 2 min per request (live boards change every few seconds).
        val disk = diskDir?.takeIf { maxAgeSeconds > 0 }?.let { File(it, fileName(cacheKey)) }
        if (disk != null && now - (diskWritten[cacheKey] ?: 0) > 120_000) {
            runCatching {
                val tmp = File.createTempFile("response", ".tmp", disk.parentFile)
                tmp.writeText(if (nearby == null) body else json.encodeToString(Entry.serializer(), entry))
                if (tmp.renameTo(disk)) diskWritten[cacheKey] = now else tmp.delete()
            }
        }
        return body
    }

    /** One request; the status and body, whatever the status. */
    private fun fetch(url: String, readTimeoutMs: Int): Pair<Int, String> {
        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
            connectTimeout = 15_000
            readTimeout = readTimeoutMs
            setRequestProperty("User-Agent", BuildConfigInfo.userAgent)
            setRequestProperty("Accept", "application/json")
        }
        try {
            return HttpDeadline.within(conn, deadlineMs) {
                val code = conn.responseCode
                val stream = if (code in 200..299) conn.inputStream else conn.errorStream
                code to (stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() } ?: "")
            }
        } finally {
            conn.disconnect()
        }
    }

    @Serializable private data class ServerError(val error: String)

    companion object {
        internal fun planPlace(point: LatLon, stopId: String?) = stopId?.takeIf { it.isNotBlank() } ?: point.apiValue

        /**
         * At most this many requests to Transitous at once from the whole app (Nearby, map, widgets, route search):
         * bursts of parallel requests were answered with HTTP 429 and Nearby stayed empty.
         */
        const val MAX_PARALLEL = 6

        /**
         * Dec 2026, "requests time out, planning got slow": the next vehicles per ride (numLegAlternatives) made every
         * answer nearly three times as large, and Plan in sections asks several at once. They serve the live trip (a
         * missed change: the next one), so only a search leaving within this window asks for them (as iOS).
         */
        const val LEG_ALTERNATIVES_WINDOW_SECONDS = 2 * 3600L

        fun wantsLegAlternatives(time: java.time.Instant?, now: java.time.Instant = java.time.Instant.now()): Boolean =
            time == null || time.isBefore(now.plusSeconds(LEG_ALTERNATIVES_WINDOW_SECONDS))

        /**
         * A saved route's live refresh. With smart routing the next vehicles per ride come with it (far-ahead searches
         * and Plan in sections leave them out), so a missed change still shows its backup; before, the first refresh
         * dropped them. About 85 instead of 26 KB compressed for a route with one change.
         */
        fun refreshQuery(itineraryId: String, smart: Boolean): List<Pair<String, String>> =
            listOf("itineraryId" to itineraryId, "withFares" to "false") + (if (smart) listOf("numLegAlternatives" to "2") else emptyList())
        private val gate = kotlinx.coroutines.sync.Semaphore(MAX_PARALLEL)

        /** Pause before the one retry: longer for a busy server (429), as `withRetry` on iOS. */
        const val RETRY_MS = 800L
        const val BUSY_RETRY_MS = 2_000L

        /** One retry for a busy server (429), a gateway error (502–504) or a dropped connection. */
        suspend fun withRetry(op: suspend () -> Pair<Int, String>): Pair<Int, String> {
            var wait = RETRY_MS
            try {
                val r = op()
                if (r.first == 429) wait = BUSY_RETRY_MS else if (r.first !in setOf(502, 503, 504)) return r
            } catch (e: java.net.SocketTimeoutException) {
                throw e // already waited long enough
            } catch (e: ApiException) {
                throw e
            } catch (e: IOException) {
                if (!isOffline(e)) throw e
                // A dropped or refused connection: once more.
            }
            kotlinx.coroutines.delay(wait)
            return op()
        }

        /** The request never reached the server (no network, or it broke off), as opposed to the server saying no. */
        fun isOffline(e: Throwable): Boolean = e is IOException && e !is ApiException &&
            e !is javax.net.ssl.SSLException && e !is java.net.ProtocolException &&
            (e !is java.io.InterruptedIOException || e is java.net.SocketTimeoutException)

        internal fun canServeOffline(maxAgeSeconds: Long, ageMillis: Long): Boolean =
            maxAgeSeconds > 0 && ageMillis in 0L..((if (maxAgeSeconds >= 3600) 7L else 1L) * 86_400_000L)

        /** Words for the screen: the server's own message, otherwise [fallback] (never a bare "timeout" or class name). */
        fun message(e: Throwable, fallback: String): String = when (e) {
            is ApiException -> e.message ?: fallback
            else -> fallback
        }
    }
}

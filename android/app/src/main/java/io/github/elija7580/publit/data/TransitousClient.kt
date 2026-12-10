package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.moveOver
import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import java.io.File
import java.io.IOException
import java.time.Instant
import java.util.concurrent.ConcurrentHashMap

class ApiException(message: String) : IOException(message)

/**
 * The one way this client asks the map. The app uses [TransitGraphTransport]; the tests put their own in.
 */
interface GraphTransport {
    suspend fun get(path: String, query: List<Pair<String, String>>): ApiAnswer
    suspend fun post(path: String, json: String): ApiAnswer
}

/** The app's transport: TransitGraph through [TransitGraphClient]. */
object TransitGraphTransport : GraphTransport {
    override suspend fun get(path: String, query: List<Pair<String, String>>): ApiAnswer = TransitGraphClient.getAnswer(path, query)
    override suspend fun post(path: String, json: String): ApiAnswer = TransitGraphClient.postAnswer(path, json)
}

/**
 * The app's data client, backed by TransitGraph (the map's API) only. Every call goes to one of the map's routes, and no
 * Transitous server is called any more (09.12.2026). The name is kept so the screens keep compiling.
 *
 * Where a screen asks for something no route of ours gives, the call throws an [ApiException] that says so. It never answers
 * "nothing found" in its place.
 */
class TransitousClient(
    private val cacheDir: File? = null,
    private val transport: GraphTransport = TransitGraphTransport,
    /** The downloaded offline timetables, asked only when a board got no answer and the phone is really offline. */
    private val offline: OfflineBoards? = null,
) {
    val json: Json = apiJson

    private class Entry(val answer: ApiAnswer, val at: Long)
    private val memory = ConcurrentHashMap<String, Entry>()
    /** Stations the app has seen in a map answer, by their permanent id. */
    private val knownStations = ConcurrentHashMap<String, StationRef>()
    /** The same stations by the number the map gives them: a stop id in the app is that number (as text). */
    private val knownStationsById = ConcurrentHashMap<String, StationRef>()
    /** Routes planned in this run, by id: a refresh finds the route it is asked about here. */
    private val knownRoutes = ConcurrentHashMap<String, Itinerary>()

    /** Set while screens show a disk copy because the network failed (OfflineNote). */
    val offlineFrom = kotlinx.coroutines.flow.MutableStateFlow<Long?>(null)
    private val diskDir: File? = cacheDir?.let { File(it, "responses").apply { mkdirs() } }
    private val diskWritten = ConcurrentHashMap<String, Long>()

    /**
     * Departures from the stations around a point (`stations`, then `stations/departures/batch`). `radius` is metres.
     * `modes` is a comma list of the app's mode names, null for all.
     */
    suspend fun departures(near: LatLon, radius: Int, count: Int, modes: String? = null): StopTimesResponse =
        try {
            liveNearby(near, radius, count, modes)
        } catch (e: IOException) {
            offlineBoard(e) { it.nearby(near, radius, count) }.let { it.copy(stopTimes = onlyModes(it.stopTimes, modes)) }
        }

    private suspend fun liveNearby(near: LatLon, radius: Int, count: Int, modes: String?): StopTimesResponse {
        val found = nearStations(near, radius).take(MAX_BOARDS)
        if (found.isEmpty()) return StopTimesResponse(stopTimes = emptyList())
        // Every station is listed, also one whose board is empty: that is the stop's own state, said on its card.
        val stations = found.map { Place(name = it.name, stopId = it.id.toString(), globalId = it.globalId, lat = it.lat, lon = it.lon) }
        // Each station's own board, in parallel: the batch call took over 30 s for 16 stations (Dec 2026) and names no
        // station's permanent id. A board that fails leaves its station out (not shown as "no departures"); all failing is an error.
        val per = count.coerceIn(1, 100).toString()
        val boards = coroutineScope {
            found.map { station ->
                async {
                    runCatching {
                        val answer = get("stations/${station.id}/departures", listOf("count" to per, AI_ACTS), maxAgeSeconds = 20, persist = false)
                        val rows = apiJson.decodeFromString(ListSerializer(DepartureDto.serializer()), answer.body.decodeToString())
                        val zone = answer.headers["x-board-timezone"]?.takeIf { it.isNotBlank() }
                        station to rows.mapNotNull { TransitGraphMapping.stopTime(it, station, zone) }
                    }
                }
            }.awaitAll()
        }
        boards.firstOrNull { it.isFailure }?.takeIf { boards.all { b -> b.isFailure } }?.exceptionOrNull()?.let { throw it }
        val read = boards.mapNotNull { it.getOrNull() }
        val readIds = read.map { it.first.id }.toSet()
        val times = read.flatMap { it.second }
        val result = StopTimesResponse(stopTimes = onlyModes(times, modes).sortedBy { it.departureTime }, stations = stations.filter { (it.stopId?.toIntOrNull() ?: -1) in readIds })
        saveLastNearby(result, near, modes)
        return result
    }

    /**
     * The departures of one station, by its permanent id (`stations/{id}/departures`, the board's own zone). The board already
     * holds every platform of the station, so [radius] is not sent. A station not seen in this run is read from the map first
     * (`stations/{id}` takes the number or the permanent id).
     */
    suspend fun departures(stopId: String, count: Int, radius: Int? = null, modes: String? = null,
                           time: Instant? = null, window: Int? = null, maxAge: Long = 15): StopTimesResponse =
        try {
            liveDepartures(stopId, count, modes, time, window, maxAge)
        } catch (e: IOException) {
            // The station's number, where this run has seen the station: the pack knows stations by it.
            val key = knownStations[stopId]?.id?.toString() ?: stopId
            offlineBoard(e) { it.board(key, time ?: Instant.now(), count, window) }.let { it.copy(stopTimes = onlyModes(it.stopTimes, modes)) }
        }

    /**
     * A board from the downloaded timetables after [failure], a request with no answer. Only when the phone is really offline
     * ([OfflineDecision]): otherwise the failure itself is thrown, and the screen shows it with Retry. Offline, a stop no pack
     * holds says so, never an empty list.
     */
    private suspend fun offlineBoard(failure: IOException, read: suspend (OfflineBoards) -> StopTimesResponse?): StopTimesResponse {
        val boards = offline
        if (failure is ApiException || boards == null) throw failure
        val deviceOffline = boards.deviceOffline()
        if (OfflineDecision.board(true, deviceOffline, true) == OfflineDecision.Board.SHOW_ERROR) throw failure
        val answer = read(boards)
        return when (OfflineDecision.board(true, deviceOffline, answer != null)) {
            OfflineDecision.Board.USE_PACK -> answer!!
            OfflineDecision.Board.NO_PACK -> throw ApiException(L10n.t("No offline map for this area. Download one in Settings → Data → Offline maps."))
            OfflineDecision.Board.SHOW_ERROR -> throw failure
        }
    }

    private suspend fun liveDepartures(stopId: String, count: Int, modes: String?, time: Instant?, window: Int?, maxAge: Long): StopTimesResponse {
        val station = resolveStation(stopId)
        val query = mutableListOf("count" to count.coerceIn(1, 100).toString(), AI_ACTS)
        time?.let { query += "from" to it.toString() }
        window?.let { query += "to" to (time ?: Instant.now()).plusSeconds(it.toLong()).toString() }
        val answer = get("stations/${station.id}/departures", query, maxAge, persist = false)
        val rows = apiJson.decodeFromString(ListSerializer(DepartureDto.serializer()), answer.body.decodeToString())
        // The board's zone travels in the header; without it the times are shown in the viewer's zone, labelled, not guessed.
        val zone = answer.headers["x-board-timezone"]?.takeIf { it.isNotBlank() }
        return StopTimesResponse(stopTimes = onlyModes(rows.mapNotNull { TransitGraphMapping.stopTime(it, station, zone) }, modes))
    }

    /**
     * Places and stops for a search text (`search`), nearest first when [near] is given. `type` "STOP" keeps only stations.
     * The app's language and result count are not sent: the server answers in its own order.
     */
    suspend fun geocode(text: String, near: LatLon?, language: String, type: String? = null): List<GeocodeMatch> {
        val query = mutableListOf("q" to text)
        near?.let { query += "lat" to fmt(it.lat); query += "lon" to fmt(it.lon) }
        val answer = get("search", query, maxAgeSeconds = 3600)
        val res = apiJson.decodeFromString(SearchResponseDto.serializer(), answer.body.decodeToString())
        for (row in res.results) TransitGraphMapping.searchStations(row).forEach { remember(it) }
        return res.results.mapNotNull { TransitGraphMapping.geocodeMatch(it) }
            .filter { type == null || (type == "STOP" && it.isStop) || it.type == type }
    }

    /**
     * A rider's pick of a search row (`POST search/pick`), so the map's search learns which place a text means.
     * Fire-and-forget: the map answers 204 whether or not it counted anything; nothing waits for it, it is never retried,
     * and a failure is ignored. The body is [SearchPick]: the typed text, the place, and this run's caller only.
     */
    fun sendSearchPick(pick: SearchPick) {
        val body = runCatching { encodeJson(pick) }.getOrNull() ?: return
        fireAndForget { runCatching { transport.post("search/pick", body) } }
    }

    /** What lies at a point (ChooseOnMapView on iOS). Our map has no reverse lookup route, so this says so. */
    suspend fun reverseGeocode(at: LatLon, language: String): List<GeocodeMatch> {
        throw ApiException(L10n.t("Choosing a place on the map is not available yet."))
    }

    /**
     * Routes (`POST plan`). `maxWalk` and `language` are not sent: the server decides its own walks. `fromStop` is not sent
     * either: the route starts at the coordinates given. Stops in between, "anywhere nearby", bike on board and park and ride
     * have no route of ours yet; asking for them throws. The "most changes" limit is applied here, after the answer.
     */
    suspend fun plan(from: LatLon, to: LatLon, time: Instant?, arriveBy: Boolean, maxWalk: Int = 1800,
                     pageCursor: String? = null, options: RouteOptions = RouteOptions(), fromStop: String? = null,
                     vias: List<PlanVia> = emptyList(), area: AreaPlan.StreetLegs? = null): PlanResponse {
        if (pageCursor != null) throw ApiException(L10n.t("No more routes to show."))
        if (vias.isNotEmpty()) throw ApiException(L10n.t("Stops in between are not available yet."))
        if (area != null) throw ApiException(L10n.t("Routes from anywhere nearby are not available yet."))
        if (options.bikeAlong) throw ApiException(L10n.t("Bike on board is not available yet."))
        if (options.firstMile != FirstMile.WALK) throw ApiException(L10n.t("Park and ride is not available yet."))
        val body = encodeJson(TransitGraphMapping.planRequest(from, to, time, arriveBy, options))
        val answer = cached("POST plan $body", if (time == null) 20 else 60) { call { transport.post(PLAN_PATH, body) } }
        val res = off { TransitGraphMapping.planAnswer(answer.body.decodeToString(), answer.headers) }.facing(from, to)
        // Long-distance trains by name come out here with "Without long-distance trains" (an IC filed as plain RAIL),
        // and coaches with "No coaches".
        val covered = if (!options.filtersRides) res.itineraries else res.itineraries.filter(options::allows)
        val withinChanges = options.maxTransfers?.let { max -> covered.filter { it.transfers <= max } } ?: covered
        // The line of each ride without the detours over other tracks (LegShape, Publit#114).
        val tidy = off { withinChanges.map { LegShape.tidy(withBoards(it)) } }
        tidy.forEach { remember(it) }
        return res.copy(itineraries = tidy)
    }

    /** Cycling or driving the whole way. No route of ours gives it, so this says so. */
    suspend fun streetRoutes(from: LatLon, to: LatLon, time: Instant?, arriveBy: Boolean, mode: String): List<Itinerary> {
        throw ApiException(L10n.t("Cycling and driving routes are not available yet."))
    }

    /**
     * Stations in a box, for the station map: `stations?format=geojson` around the box's centre (the map page's own list,
     * with each station's route types and station type, up to the server's 5,000), kept inside the box. `zoom` is not sent.
     * The paged list sent 50 stations and no kinds of transport, so every stop was a white dot (until 09.12.2026).
     */
    suspend fun mapStops(min: LatLon, max: LatLon, zoom: Int): List<MapStop> {
        val (center, radiusKm) = box(min, max)
        // The server answers around the centre rounded to two decimals (up to about 0.7 km off): the radius covers that too.
        val answer = get("stations", listOf("format" to "geojson", "lat" to fmt(center.lat), "lon" to fmt(center.lon), "radiusKm" to fmt(radiusKm + GEOJSON_CENTRE_SLACK_KM)), maxAgeSeconds = 3600)
        val collection = apiJson.decodeFromString(StationsGeoJsonDto.serializer(), answer.body.decodeToString())
        return collection.features.mapNotNull { feature ->
            val (station, stop) = TransitGraphMapping.mapStation(feature) ?: return@mapNotNull null
            remember(station)
            if (!inBox(station.lat, station.lon, min, max)) return@mapNotNull null
            stop
        }
    }

    /**
     * The live vehicles in a box (`realtime/vehicles`, the four bounds rounded to two decimals as the map rounds them). Each
     * vehicle is one track held at its reported position from [start] to [end]; see [TransitGraphMapping.vehicleTrack].
     */
    suspend fun mapTrips(min: LatLon, max: LatLon, start: Instant, end: Instant): List<VehicleTrack> {
        val answer = get("realtime/vehicles", listOf(
            "minLat" to coarse(minOf(min.lat, max.lat)),
            "minLon" to coarse(minOf(min.lon, max.lon)),
            "maxLat" to coarse(maxOf(min.lat, max.lat)),
            "maxLon" to coarse(maxOf(min.lon, max.lon)),
        ), maxAgeSeconds = 15)
        val vehicles = apiJson.decodeFromString(ListSerializer(VehicleResponseDto.serializer()), answer.body.decodeToString())
        return off { vehicles.mapNotNull { TransitGraphMapping.vehicleTrack(it, start, end) } }
    }

    /** Bike and scooter stations and free vehicles in a box (`mobility/stations`, `mobility/vehicles`). */
    suspend fun rentals(min: LatLon, max: LatLon): RentalsResponse {
        val (center, radiusKm) = box(min, max)
        val around = listOf("lat" to fmt(center.lat), "lon" to fmt(center.lon), "radiusKm" to fmt(radiusKm))
        val stationsAnswer = get("mobility/stations", around, maxAgeSeconds = 60)
        val stations = apiJson.decodeFromString(PagedMobilityDto.serializer(), stationsAnswer.body.decodeToString()).data
        // Free vehicles are a second call: its failure leaves the docks standing (10.12.2026; one failing call dropped both).
        val vehicles = try {
            val vehiclesAnswer = get("mobility/vehicles", around, maxAgeSeconds = 60)
            apiJson.decodeFromString(ListSerializer(MobilityVehicleDto.serializer()), vehiclesAnswer.body.decodeToString())
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            android.util.Log.w("TransitousClient", "free vehicles not loaded: ${e.message}")
            emptyList()
        }
        return TransitGraphMapping.rentals(
            stations = stations.filter { inBox(it.latitude, it.longitude, min, max) },
            vehicles = vehicles.filter { inBox(it.latitude, it.longitude, min, max) },
        )
    }

    /**
     * The live counts of saved docks by their durable keys (`mobility/stations/live`, 1 to 50 keys), one answer per key. Asked
     * straight from the map every time: no memory or disk copy stands in for a live count (10.12.2026, saved docks).
     */
    suspend fun dockLive(keys: List<String>): List<DockLiveDto> {
        // A 404 here is a missing route, not a missing dock: it is a failure, never "gone".
        val answer = direct("mobility/stations/live", listOf("keys" to keys.joinToString(","))) ?: throw ApiException(L10n.t("Couldn't load this dock."))
        return apiJson.decodeFromString(ListSerializer(DockLiveDto.serializer()), answer.body.decodeToString())
    }

    /** A dock's recorded history (`mobility/stations/{id}/history`), or null when the map has no such dock (404). */
    suspend fun dockHistory(id: Int): DockHistoryDto? {
        val answer = direct("mobility/stations/$id/history", emptyList()) ?: return null
        return apiJson.decodeFromString(DockHistoryDto.serializer(), answer.body.decodeToString())
    }

    /**
     * The durable key of a dock tapped on the station map, which the box list does not carry: the area's docks as the map
     * page reads them (`mobility/stations?format=geojson`, 2 km round the dock, which covers the server's rounded centre),
     * matched by the dock's GBFS id and, when two operators share it, its name. Null when no single dock fits.
     */
    suspend fun dockKeyAt(stationId: String, name: String, at: LatLon): String? {
        val answer = direct("mobility/stations", listOf("format" to "geojson", "lat" to fmt(at.lat), "lon" to fmt(at.lon), "radiusKm" to "2"))
            ?: return null
        val collection = apiJson.decodeFromString(DocksGeoJsonDto.serializer(), answer.body.decodeToString())
        return DockKeys.match(collection.features, stationId, name)?.dockKey
    }

    /** One GET to the map without the response cache; null for a 404, any other refusal as the rider's words. */
    private suspend fun direct(path: String, query: List<Pair<String, String>>): ApiAnswer? = withContext(Dispatchers.IO) {
        try {
            transport.get(path, query)
        } catch (p: ApiProblem) {
            if (p.status == 404) null else throw ApiException(problemMessage(p))
        }
    }

    /**
     * New live times for a planned route (`POST journeys/status`). The route is found by the id a plan gave it, in this run; a
     * route from before a restart says so. Legs with no operator, or whose status is unknown, keep the times the plan gave.
     */
    suspend fun refresh(itineraryId: String): Itinerary {
        // A route from a vehicle: the vehicle's trip read again (its live times, crowding and facts), the ride cut from it as
        // before, and the planned rest refreshed by its own id. A rest that cannot be refreshed is an error, never dropped.
        OnBoardPlan.decodeId(itineraryId)?.let { ref ->
            val trip = trip(ref.tripId)
            val rest = ref.rest?.let { refresh(it) }
            return OnBoardPlan.refreshed(ref, trip, rest)?.also { remember(it) }
                ?: throw ApiException(L10n.t("This route is no longer known. Plan it again."))
        }
        val planned = knownRoutes[itineraryId] ?: throw ApiException(L10n.t("This route is no longer known. Plan it again."))
        val (request, indices) = TransitGraphMapping.journeyStatusRequest(planned)
        if (indices.isEmpty()) return planned
        val answer = call { transport.post(STATUS_PATH, encodeJson(request)) }
        val status = apiJson.decodeFromString(JourneyStatusResponseDto.serializer(), answer.body.decodeToString())
        return off { LegShape.tidy(TransitGraphMapping.applyJourneyStatus(planned, indices, status)) }.also { remember(it) }
    }

    /**
     * The delay facts of a planned route (`POST journeys/status`, its reliability read): the usual departure delay of each
     * transit leg with its recorded runs, quoted as the server gives them. Nothing is computed here, and no chance is read.
     * A route with no operator leg asks nothing and has no facts.
     */
    suspend fun delayFacts(itinerary: Itinerary): DelayFacts {
        val (request, indices) = TransitGraphMapping.journeyStatusRequest(itinerary)
        if (indices.isEmpty()) return DelayFacts(badge = null, legs = emptyList())
        val answer = call { transport.post(STATUS_PATH, encodeJson(request)) }
        val status = apiJson.decodeFromString(JourneyStatusResponseDto.serializer(), answer.body.decodeToString())
        return off { TransitGraphMapping.delayFacts(status, indices) }
    }

    /**
     * The notices of a station by agency and source (`stations/{id}/notices`, kept two minutes in memory, never on disk: a
     * failure is thrown for the screen to say, never an old copy). A station the app has not seen is read from the map first,
     * as the departures are. Empty when no agency has anything to say there.
     */
    suspend fun stopNotices(stopId: String): List<NoticeGroup> {
        val station = resolveStation(stopId)
        val answer = get("stations/${station.id}/notices", emptyList(), maxAgeSeconds = 120, persist = false)
        val groups = apiJson.decodeFromString(ListSerializer(AgencyNoticesDto.serializer()), answer.body.decodeToString())
        return off { TransitGraphMapping.stopNotices(groups) }
    }

    /** An agency's whole notice list (`operator-notices/{operatorGlobalId}`, iOS `agencyNotices`). */
    suspend fun agencyNotices(operatorGlobalId: String): AgencyNoticeList {
        val answer = get("operator-notices/${pathSegment(operatorGlobalId)}", emptyList(), maxAgeSeconds = 120, persist = false)
        val list = apiJson.decodeFromString(AgencyNoticeListDto.serializer(), answer.body.decodeToString())
        return off { TransitGraphMapping.agencyNoticeList(list, operatorGlobalId) }
    }

    /**
     * The general events (roadworks, rail works, weather, airports, ports) within [radiusKm] of a point (`general-events`, 1 to
     * 50 km). Warnings only: nothing here changes a departure.
     */
    suspend fun generalEvents(at: LatLon, radiusKm: Double): List<RideNote> {
        val radius = radiusKm.coerceIn(1.0, 50.0)
        val query = listOf("lat" to LatLon.format(at.lat, 5), "lon" to LatLon.format(at.lon, 5), "radiusKm" to LatLon.format(radius, 1))
        val answer = get("general-events", query, maxAgeSeconds = 300, persist = false)
        val events = apiJson.decodeFromString(GeneralEventsDto.serializer(), answer.body.decodeToString())
        return off { TransitGraphMapping.generalEventNotes(events) }
    }

    /**
     * What the notices change within [radiusKm] of a point (`notices/effects`, 1 to 50 km; the map's notice layer, UI rework
     * step 9): a pin for each stop a notice changes and the line of each trip it adds, as AI readings give them. Kept 30 s in
     * memory, never on disk: a failure is thrown for the map to say, never an old copy (an undone notice goes at the next move).
     */
    suspend fun noticeEffects(at: LatLon, radiusKm: Double): NoticeEffects {
        val radius = radiusKm.coerceIn(1.0, 50.0)
        val query = listOf("lat" to LatLon.format(at.lat, 5), "lon" to LatLon.format(at.lon, 5), "radiusKm" to LatLon.format(radius, 1))
        val answer = get("notices/effects", query, maxAgeSeconds = 30, persist = false)
        val dto = apiJson.decodeFromString(NoticeEffectsDto.serializer(), answer.body.decodeToString())
        return off { NoticeEffects.of(dto) }
    }

    /**
     * A ride's whole trip: a live vehicle by its key `veh:{feedId}:{vehicleId}` (`realtime/vehicles/{feedId}/{vehicleId}/trip`),
     * or a planned leg by its MOTIS trip id (`realtime/rides?tripId=`). Any other id is refused; a timetable that no longer
     * holds the trip says so. The planned route itself is refreshed by [refresh].
     */
    suspend fun trip(id: String): Itinerary {
        if (id.startsWith(VEHICLE_KEY)) return vehicleTrip(id)
        if (!TransitGraphMapping.isMotisTripId(id)) {
            throw ApiException(L10n.t("This ride can't be followed by its old id. Start it again."))
        }
        val answer = get("realtime/rides", listOf("tripId" to id, AI_ACTS), maxAgeSeconds = 15)
        return tripFrom(answer, id, L10n.t("This ride's stops are not available right now."))
    }

    private suspend fun vehicleTrip(id: String): Itinerary {
        val body = id.removePrefix(VEHICLE_KEY)
        val colon = body.indexOf(':')
        if (colon <= 0 || colon == body.length - 1) {
            throw ApiException(L10n.t("This ride can't be followed by its old id. Start it again."))
        }
        val feedId = body.substring(0, colon)
        val vehicleId = body.substring(colon + 1)
        val path = "realtime/vehicles/${pathSegment(feedId)}/${pathSegment(vehicleId)}/trip"
        val answer = get(path, listOf(AI_ACTS), maxAgeSeconds = 15)
        return tripFrom(answer, id, L10n.t("This vehicle's trip is not available right now."))
    }

    /** One VehicleTripResponse as a ride. [unavailable] is the message when its stops cannot be shown. */
    private suspend fun tripFrom(answer: ApiAnswer, key: String, unavailable: String): Itinerary {
        val dto = apiJson.decodeFromString(VehicleTripDto.serializer(), answer.body.decodeToString())
        if (!dto.found && dto.reason == "TripNotInTimetable") {
            throw ApiException(L10n.t("The timetable changed. Plan this trip again."))
        }
        resolveStations(dto)
        val itinerary = off { TransitGraphMapping.vehicleTrip(dto, key, knownStationsById) }
            ?: throw ApiException(unavailable)
        return off { LegShape.tidy(itinerary) }
    }

    /** The stops' stations this run has not seen are read from the map (their numbers, in parallel), so each stop can be placed. */
    private suspend fun resolveStations(dto: VehicleTripDto) {
        val unseen = dto.stops.filter { !it.skipped }.mapNotNull { it.stationId }.distinct()
            .filter { knownStationsById[it.toString()] == null }
        if (unseen.isEmpty()) return
        coroutineScope { unseen.map { async { resolveStation(it.toString()) } }.awaitAll() }
    }

    /**
     * A stop id of the app: the map's station number or its permanent id (`gt-…`). One not seen in this run is read from the map
     * (`stations/{id}`, which takes either). Any other id is an old Transitous id: refused, never read as another station.
     */
    private suspend fun resolveStation(stopId: String): StationRef {
        knownStationsById[stopId]?.let { return it }
        knownStations[stopId]?.let { return it }
        val key = when {
            isMapStationKey(stopId) -> stopId
            // The map's star and the account's favourite stops carry the station's OnestopId (`s-…`): the map says
            // which permanent station it names now (following a merge), and that one is read.
            isOnestopId(stopId) -> globalIdOf(stopId)
            else -> throw ApiException(L10n.t("This saved stop comes from an older routing service. Choose the stop again."))
        }
        val answer = get("stations/${pathSegment(key)}", emptyList(), 300)
        val dto = apiJson.decodeFromString(StationDto.serializer(), answer.body.decodeToString())
        val station = TransitGraphMapping.station(dto)
            ?: throw ApiException(L10n.t("This stop's timetable is not available right now."))
        remember(station)
        return station
    }

    /** Gives each place of [itinerary] its board number, where the station has been seen in this run (the board then opens). */
    private fun withBoards(itinerary: Itinerary): Itinerary {
        fun board(place: Place): Place {
            val station = place.globalId?.let { knownStations[it] } ?: return place
            return place.copy(parentId = station.id.toString())
        }
        return itinerary.copy(legs = itinerary.legs.map { leg ->
            leg.copy(from = board(leg.from), to = board(leg.to), intermediateStops = leg.intermediateStops?.map { board(it) })
        })
    }

    /** A station's OnestopId as the map gives it (`s-{geohash}-{name}~{kind}`). */
    internal fun isOnestopId(id: String): Boolean = id.startsWith("s-") && id.length > 3

    /** The permanent id an OnestopId names now (`stations/resolve`). A station that is gone or unknown is said, never guessed. */
    private suspend fun globalIdOf(onestopId: String): String {
        val answer = get("stations/resolve", listOf("ids" to onestopId), 3600)
        val rows = apiJson.decodeFromString(ListSerializer(StationIdAnswerDto.serializer()), answer.body.decodeToString())
        val row = rows.firstOrNull { it.id == onestopId }
        return row?.globalId?.takeIf { row.status == "Active" || row.status == "Replaced" }
            ?: throw ApiException(L10n.t("This stop is no longer on the map. Search for it again."))
    }

    /** The station number (a whole number above 0) or a permanent station id (`gt-` and lower-case letters, digits, hyphens). */
    internal fun isMapStationKey(id: String): Boolean =
        (id.toIntOrNull()?.let { it > 0 } ?: false) || Regex("^gt-[a-z0-9]+(-[a-z0-9]+)*$").matches(id)

    private fun pathSegment(text: String): String = java.net.URLEncoder.encode(text, "UTF-8").replace("+", "%20")

    /** A coordinate as the map page sends it in a box: rounded to two decimals. */
    private fun coarse(value: Double): String = LatLon.format(Math.round(value * 100) / 100.0, 2)

    /**
     * Parsing and shaping answers off the main thread. `get` only moved the download to IO: the
     * JSON (a route list, about 1 MB) was then parsed on the caller's thread, which for screens is the main thread.
     */
    private suspend fun <T> off(block: suspend () -> T): T = withContext(Dispatchers.Default) { block() }

    private class LastNearby(val center: LatLon, val modes: String?, val at: Long, val result: StopTimesResponse)
    @Volatile private var lastBoard: LastNearby? = null

    /**
     * The last Nearby board of this run (shown at once when the screen comes back while GPS and network start). Kept in
     * memory only: the offline timetables replaced the copy on disk (10.12.2026).
     */
    fun lastNearby(maxAgeSeconds: Long, modes: String?): Pair<StopTimesResponse, LatLon>? {
        val last = lastBoard ?: return null
        if (last.modes != modes || System.currentTimeMillis() - last.at > maxAgeSeconds * 1000) return null
        return last.result to last.center
    }

    private fun saveLastNearby(result: StopTimesResponse, center: LatLon, modes: String?) {
        // A board read offline is not kept: it is shown with its own note, and never comes back as a live one.
        if (result.offlinePack != null) return
        lastBoard = LastNearby(center, modes, System.currentTimeMillis(), result)
    }

    /**
     * Disk copies older than a week go, and the oldest above 60 MB (called at launch). The old Nearby copy on disk, replaced
     * by the offline timetables (10.12.2026), goes too.
     */
    fun pruneDisk() {
        cacheDir?.let { File(it, "last-nearby.json").delete() }
        val files = diskDir?.listFiles()?.sortedByDescending { it.lastModified() } ?: return
        var total = 0L
        val weekAgo = System.currentTimeMillis() - 7 * 24 * 3600_000L
        for (f in files) { total += f.length(); if (total > 60L * 1024 * 1024 || f.lastModified() < weekAgo) f.delete() }
    }

    /**
     * The stations within [radius] metres of [near], in the map's order (its `stations` list). Not kept on disk: offline, the
     * nearby board comes from the downloaded timetables, never an old answer.
     */
    private suspend fun nearStations(near: LatLon, radius: Int): List<StationRef> {
        val answer = get("stations", listOf("lat" to fmt(near.lat), "lon" to fmt(near.lon), "radiusKm" to fmt(radius / 1000.0)), maxAgeSeconds = 300, persist = false)
        val page = apiJson.decodeFromString(PagedStationsDto.serializer(), answer.body.decodeToString())
        return page.data.mapNotNull { dto -> TransitGraphMapping.station(dto)?.also { remember(it) } }
    }

    /**
     * A GET through the cache: memory first, the answer, then the disk copy when the network failed (with its note). A
     * departure board is not [persist]ed: offline, its times come from the downloaded timetables, never an old answer.
     */
    private suspend fun get(path: String, query: List<Pair<String, String>>, maxAgeSeconds: Long, persist: Boolean = true): ApiAnswer {
        val key = "GET " + path + "?" + query.joinToString("&") { (k, v) -> "$k=$v" }
        return cached(key, maxAgeSeconds, persist) { call { transport.get(path, query) } }
    }

    private suspend fun cached(key: String, maxAgeSeconds: Long, persist: Boolean = true, load: suspend () -> ApiAnswer): ApiAnswer = withContext(Dispatchers.IO) {
        memory[key]?.let { if (System.currentTimeMillis() - it.at < maxAgeSeconds * 1000) return@withContext it.answer }
        val disk = diskDir?.takeIf { maxAgeSeconds > 0 && persist }?.let { File(it, TransitGraphMapping.stableKey(key)) }
        try {
            val answer = load()
            if (memory.size > 40) memory.clear()
            val now = System.currentTimeMillis()
            memory[key] = Entry(answer, now)
            offlineFrom.value = null
            // Offline copy, at most every 2 min per request (live boards change every few seconds).
            if (disk != null && now - (diskWritten[key] ?: 0) > 120_000) {
                diskWritten[key] = now
                runCatching { val tmp = File(disk.path + ".tmp"); tmp.writeBytes(answer.body); tmp.moveOver(disk) }
            }
            answer
        } catch (e: IOException) {
            if (e is ApiException) throw e
            // No connection: the last copy on disk, however old, with a note on screen. Its headers are not kept.
            val copy = disk?.takeIf { it.exists() } ?: throw e
            offlineFrom.value = copy.lastModified()
            ApiAnswer(copy.readBytes(), emptyMap())
        }
    }

    /** Runs one call to the map. A refused answer becomes an [ApiException] with the rider's words; the rest pass through. */
    private suspend fun <T> call(block: suspend () -> T): T = try {
        block()
    } catch (e: ApiProblem) {
        throw ApiException(problemMessage(e))
    }

    private fun problemMessage(p: ApiProblem): String = when (p.code) {
        "ROUTING_NOT_AVAILABLE_HERE" -> L10n.t("Not covered here yet: routing is not available for this place.")
        "ROUTING_REGION_NOT_DEPLOYED" -> L10n.t("Routing for this region is not available yet.")
        "ROUTING_REGION_UNAVAILABLE" -> L10n.t("Routing for this region is unavailable right now. Try again.")
        "PLAN_OUTSIDE_TIMETABLE" -> L10n.t("That date is outside the timetable we have.")
        else -> ApiMessages.of(p)
    }

    private fun onlyModes(times: List<StopTime>, modes: String?): List<StopTime> {
        val allowed = modes?.split(",")?.map { it.trim() }?.filter { it.isNotEmpty() }?.toSet() ?: return times
        return times.filter { it.mode in allowed }
    }

    private fun remember(station: StationRef) {
        knownStations[station.globalId] = station
        knownStationsById[station.id.toString()] = station
    }

    private fun remember(itinerary: Itinerary) {
        if (knownRoutes.size > MAX_ROUTES) knownRoutes.clear()
        knownRoutes[itinerary.id] = itinerary
    }

    /** The centre of a box and the radius (km) that reaches its far corner. */
    private fun box(min: LatLon, max: LatLon): Pair<LatLon, Double> {
        val center = LatLon((min.lat + max.lat) / 2, (min.lon + max.lon) / 2)
        return center to center.distanceTo(max) / 1000.0
    }

    private fun inBox(lat: Double?, lon: Double?, min: LatLon, max: LatLon): Boolean {
        if (lat == null || lon == null) return false
        return lat in minOf(min.lat, max.lat)..maxOf(min.lat, max.lat) && lon in minOf(min.lon, max.lon)..maxOf(min.lon, max.lon)
    }

    private fun fmt(value: Double): String = LatLon.format(value, 6)

    companion object {
        /** Stations asked for one nearby board: the nearest twenty. */
        private const val MAX_BOARDS = 20
        private const val MAX_ROUTES = 200
        private const val VEHICLE_KEY = "veh:"
        /**
         * The AI-status marker (owner, 10.12.2026): with it the map may say that an AI reading of an agency's notice cancelled,
         * skipped or reduced a ride (`AiNotice`), which the app shows with the AI badge, the warning and the notice itself.
         */
        private val AI_ACTS = "aiacts" to "1"
        private const val PLAN_PATH = "plan?aiacts=1"
        private const val STATUS_PATH = "journeys/status?aiacts=1"
        /** How far the GeoJSON list's rounded centre can lie from the one asked for (two decimals of a degree), in km. */
        private const val GEOJSON_CENTRE_SLACK_KM = 0.75

        /** Words for the screen: the app's own refusal or the server's sentence ([ApiMessages]), otherwise [fallback]. */
        fun message(e: Throwable, fallback: String): String = ApiMessages.of(e, fallback)
    }
}

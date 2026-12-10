// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import io.github.elija7580.publit.core.L10n
import io.github.elija7580.publit.core.LatLon
import kotlinx.serialization.json.JsonArray
import java.time.Instant

/** A station the app has seen in a map answer: the number its board routes take, its permanent id, name and position. */
data class StationRef(val id: Int, val globalId: String, val name: String, val lat: Double, val lon: Double)

/**
 * A planned leg's delay fact from the map's recorded history: the usual departure delay at its boarding stop ([delay] is
 * "OnTime", "Late" or "Early", as the server gives it), with the minutes and the number of recorded runs it was read from.
 * [legIndex] is the leg's index in the planned route. [state] says when there is no habit to read (NotEnoughHistory,
 * DelayNotReported, NotSeenRunningNow). No chance and no percentage.
 */
@kotlinx.serialization.Serializable
data class LegDelayFact(
    val legIndex: Int,
    val delay: String?,
    val minutesLow: Int?,
    val minutesHigh: Int?,
    val observations: Long?,
    val notRunOneIn: Int?,
    val cancelledOneIn: Int?,
    val notable: Boolean,
    val state: String = "Habit",
    val basis: String = "",
    val delayBasis: String? = null,
    val routeShortName: String? = null,
    val operatorName: String? = null,
    val operatorUnnamed: Boolean = false,
)

/**
 * The reliability read of a planned route (`journeys/status` → `reliability`). [badge] is the server's word ("Reliable",
 * "UsuallyOk", "Risky" or "NoData"), or null when the answer carried no read. "NoData" is shown as "Not enough history yet",
 * never as a guess. [actionable] false means no badge and no reasons are shown (the server's one decision). [transfers] are the
 * changes' recorded facts, by itinerary leg index. The server's journey chance is never read.
 */
@kotlinx.serialization.Serializable
data class DelayFacts(
    val badge: String?,
    val legs: List<LegDelayFact>,
    val actionable: Boolean = false,
    val leaveEarlierSeconds: Int? = null,
    val firstLegHeadwayMinutes: Int? = null,
    val reasons: List<ReliabilityReason> = emptyList(),
    val transfers: List<TransferFact> = emptyList(),
) {
    /** The recorded facts of the change into leg [toLeg], if the map read one. */
    fun transferInto(toLeg: Int): TransferFact? = transfers.firstOrNull { it.toLeg == toLeg }
    fun habitOf(legIndex: Int): LegDelayFact? = legs.firstOrNull { it.legIndex == legIndex }
}

/**
 * Pure mapping from TransitGraphAPI's answers to the app's own models (Itinerary, Leg, StopTime, GeocodeMatch, RentalsResponse).
 * No network and no Android types here, so the JVM tests can drive it with fixtures.
 *
 * Rules that hold throughout: a missing coordinate or time is absence (the item is dropped, never placed at 0,0 or "now"); a
 * place time is shown in the place's own zone, and a zone the answer does not give stays null (the screen says so); an
 * itinerary with a leg that cannot be read is dropped whole, never shown with the leg missing.
 */
internal object TransitGraphMapping {

    /** An ISO instant. Instants without an offset are read as UTC (every `…Utc` field is UTC by contract). Anything else is null. */
    fun instant(text: String?): Instant? {
        val value = text?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        val withZone = if (value.endsWith("Z") || Regex("[+-]\\d\\d:?\\d\\d$").containsMatchIn(value)) value else value + "Z"
        return runCatching { InstantSerializer.parse(withZone) }.getOrNull()
    }

    /** The app's mode name for a board row's route type (the server's RouteType names). Unknown types are OTHER. */
    fun modeOfRouteType(name: String?): String = when (name?.lowercase()) {
        "tram", "cabletram" -> "TRAM"
        "subway" -> "SUBWAY"
        "train" -> "RAIL"
        "bus" -> "BUS"
        "ferry" -> "FERRY"
        "cablecar" -> "CABLE_CAR"
        "funicular" -> "FUNICULAR"
        "trolleybus" -> "TROLLEYBUS"
        "monorail" -> "MONORAIL"
        "airplane" -> "AIRPLANE"
        "bicycle" -> "BIKE"
        "scooter" -> "RENTAL"
        else -> "OTHER"
    }

    /** FNV-1a, 64 bit, as hex: a stable short key for a text (the itinerary ids, the response cache file names). */
    fun stableKey(text: String): String {
        var h = -0x340d631b7bdddcdbL
        for (b in text.toByteArray()) { h = h xor (b.toLong() and 0xff); h *= 0x100000001b3L }
        return java.lang.Long.toHexString(h)
    }

    /** A station from a station list (StationResponse): needs its permanent id and a position. */
    fun station(dto: StationDto): StationRef? {
        val globalId = dto.globalId?.takeIf { it.isNotBlank() } ?: return null
        val lat = dto.latitude ?: return null
        val lon = dto.longitude ?: return null
        return StationRef(dto.id, globalId, dto.name, lat, lon)
    }

    /**
     * A station of the GeoJSON station list as a stop of the station map: its board number and permanent id, its
     * position, its kinds of transport (the app's mode names, for the mode chips) and the server's route types and
     * airport mark (its symbol). Needs a permanent id and a position, as [station] does.
     */
    fun mapStation(feature: StationFeatureDto): Pair<StationRef, MapStop>? {
        val p = feature.properties ?: return null
        val coordinates = feature.geometry?.coordinates.orEmpty()
        if (coordinates.size < 2) return null
        val ref = station(StationDto(id = p.id, globalId = p.globalId, name = p.name, latitude = coordinates[1], longitude = coordinates[0])) ?: return null
        val types = p.routeTypes.filter { it.isNotBlank() }.ifEmpty { listOfNotNull(p.primaryRouteType?.takeIf { it.isNotBlank() }) }
        val stop = MapStop(
            name = ref.name, stopId = ref.globalId, lat = ref.lat, lon = ref.lon,
            modes = types.map { modeOfRouteType(it) }.distinct().takeIf { it.isNotEmpty() },
            routeTypes = types,
            airport = p.stationType.equals("Airport", ignoreCase = true),
        )
        return ref to stop
    }

    /** The stations a search row covers (its members, with their permanent ids): the ones the app can ask boards for. */
    fun searchStations(row: SearchRowDto): List<StationRef> {
        val members = row.station?.members.orEmpty()
        return members.mapNotNull { member ->
            val globalId = member.globalId?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
            val lat = member.lat ?: return@mapNotNull null
            val lon = member.lon ?: return@mapNotNull null
            StationRef(member.id, globalId, row.title, lat, lon)
        }
    }

    // --- Planning ------------------------------------------------------------------------------------------------

    /** The `POST plan` body for the app's search. Throws when the rider's filters leave no transit mode at all. */
    fun planRequest(from: LatLon, to: LatLon, time: Instant?, arriveBy: Boolean, options: RouteOptions): PlanRequestDto {
        val chosen = options.transitModesValue
        val modes = chosen?.split(",")?.map { it.trim() }?.filter { it.isNotEmpty() }
        if (chosen != null && modes.isNullOrEmpty()) throw ApiException(L10n.t("Choose at least one kind of transport."))
        return PlanRequestDto(
            fromLat = from.lat, fromLon = from.lon, toLat = to.lat, toLon = to.lon,
            departAt = time?.toString(), arriveBy = arriveBy,
            transitModes = modes, includeSharedMobility = options.sharing, wheelchair = options.wheelchair,
        )
    }

    /**
     * The plan answer: a bare list of itineraries (the headers say whether it is partial or truncated). An itinerary that cannot
     * be read is left out, and then the answer counts as partial, so the screen can say so.
     */
    fun planAnswer(body: String, headers: Map<String, String>): PlanResponse {
        // With `aiacts=1` the answer is `{ itineraries, aiActedNotices }`; an older server (or none of it) answers the bare array.
        val root = runCatching { apiJson.parseToJsonElement(body) }.getOrNull()
        val (entries, acted) = when (root) {
            is JsonArray -> root.toList() to emptyList<ReadNoticeDto>()
            is kotlinx.serialization.json.JsonObject -> {
                val dto = runCatching { apiJson.decodeFromJsonElement(PlanWithNoticesDto.serializer(), root) }.getOrNull()
                    ?: throw ApiException(L10n.t("Something went wrong. Please try again."))
                dto.itineraries to dto.aiActedNotices
            }
            else -> throw ApiException(L10n.t("Something went wrong. Please try again."))
        }
        val itineraries = ArrayList<Itinerary>()
        var dropped = 0
        for (entry in entries) {
            val dto = runCatching { apiJson.decodeFromJsonElement(PlanItineraryDto.serializer(), entry) }.getOrNull()
            val itinerary = dto?.let { itinerary(it) }?.let { withActedNotices(it, acted) }
            if (itinerary == null) dropped++ else itineraries += itinerary
        }
        return PlanResponse(
            itineraries = itineraries,
            partial = headers["x-plan-partial"] == "true" || dropped > 0,
            truncated = headers["x-plan-truncated"]?.takeIf { it.isNotBlank() },
        )
    }

    fun itinerary(dto: PlanItineraryDto): Itinerary? {
        val legs = ArrayList<Leg>(dto.legs.size)
        for (legDto in dto.legs) legs += (leg(legDto) ?: return null)
        if (legs.isEmpty()) return null
        val start = instant(dto.startTime) ?: legs.first().startTime
        val end = instant(dto.endTime) ?: legs.last().endTime
        val itinerary = Itinerary(
            duration = dto.durationSeconds,
            startTime = start,
            endTime = end,
            transfers = (legs.count { it.isTransit } - 1).coerceAtLeast(0),
            legs = legs,
        )
        // The key a refresh finds the route by (the server's ids change with every delay).
        return itinerary.copy(id = stableKey(itinerary.routeKey + "@" + start.epochSecond))
    }

    fun leg(dto: PlanLegDto): Leg? {
        val start = instant(dto.startTime) ?: return null
        val end = instant(dto.endTime) ?: return null
        val scheduledStart = instant(dto.scheduledStartTime)
        val scheduledEnd = instant(dto.scheduledEndTime)
        val from = place(dto.from, arrival = null, departure = start, scheduledArrival = null, scheduledDeparture = scheduledStart, zone = dto.fromTimeZone)
            ?: return null
        val to = place(dto.to, arrival = end, departure = null, scheduledArrival = scheduledEnd, scheduledDeparture = null, zone = dto.toTimeZone)
            ?: return null
        val stops = dto.intermediateStops?.mapNotNull { stop ->
            val lat = stop.lat ?: return@mapNotNull null
            val lon = stop.lon ?: return@mapNotNull null
            Place(
                name = stop.name.orEmpty(), lat = lat, lon = lon,
                arrival = instant(stop.arrivalUtc), departure = instant(stop.departureUtc),
            )
        }
        return Leg(
            mode = dto.mode,
            from = from,
            to = to,
            duration = (end.epochSecond - start.epochSecond).toInt().coerceAtLeast(0),
            startTime = start,
            endTime = end,
            scheduledStartTime = scheduledStart,
            scheduledEndTime = scheduledEnd,
            realTime = dto.realtimeState,
            distance = dto.distanceMeters,
            // The answer has no headsign or line colours: the screens fall back to the mode's own (reported as a gap).
            routeShortName = dto.routeShortName,
            displayName = dto.routeLongName,
            operatorGlobalId = dto.operatorGlobalId,
            tripId = dto.tripGtfsId,
            cancelled = if (dto.isTransit) dto.isCancelled else null,
            intermediateStops = stops,
            alerts = dto.alerts.map { planAlert(it) },
            legGeometry = dto.geometry?.takeIf { it.isNotBlank() }?.let { EncodedPolyline(points = it, precision = 5) },
            tripShortName = dto.tripShortName,
            facts = LegFacts(
                cancelReason = dto.cancelReason?.trim()?.takeIf { dto.isTransit && dto.isCancelled && it.isNotEmpty() },
                cancelByAi = dto.isTransit && dto.isCancelled && dto.cancelSource == AI_SOURCE,
                reduced = dto.isTransit && dto.reduced,
                reducedByAi = dto.isTransit && dto.reduced && dto.reducedSource == AI_SOURCE,
            ).takeIf { !it.isEmpty },
        )
    }

    private fun place(
        dto: PlanPlaceDto?,
        arrival: Instant?,
        departure: Instant?,
        scheduledArrival: Instant?,
        scheduledDeparture: Instant?,
        zone: String?,
    ): Place? {
        val place = dto ?: return null
        val lat = place.lat ?: return null
        val lon = place.lon ?: return null
        return Place(
            name = place.name ?: place.operatorStopName.orEmpty(),
            // The MOTIS stop id stays on the stop (journeys/status reads it). The station's permanent id is kept beside it;
            // the client gives the place its board number (parentId) once that station has been seen in an answer.
            stopId = place.stopId,
            globalId = place.stationGlobalId,
            lat = lat,
            lon = lon,
            tz = zone,
            arrival = arrival,
            departure = departure,
            scheduledArrival = scheduledArrival,
            scheduledDeparture = scheduledDeparture,
            track = place.track,
        )
    }

    private fun planAlert(dto: PlanAlertDto): Alert =
        Alert(headerText = dto.header.orEmpty(), descriptionText = dto.description.orEmpty(), url = dto.noticeUrl, effect = dto.effect)

    private fun departureAlert(dto: DepartureAlertDto): Alert = Alert(
        headerText = dto.header.orEmpty(),
        descriptionText = dto.description.orEmpty(),
        url = dto.url,
        effect = dto.effect,
        severityLevel = dto.severity,
    )

    // --- Ride facts: crowding, notes, the state of a ride ---------------------------------------------------------

    /** The map's crowding, or null when it gave none or gave it without a kind or level (nothing is then known). */
    fun crowding(dto: CrowdingDto?): MapCrowding? {
        val c = dto ?: return null
        if (c.kind.isBlank() || c.level.isBlank()) return null
        return MapCrowding(
            kind = c.kind, level = c.level, sourceName = c.sourceName, asOf = instant(c.asOfUtc), dayKind = c.dayKind,
            localHour = c.localHour, timeZone = c.timeZone, daysRecorded = c.daysRecorded, daysWithLevel = c.daysWithLevel,
            lookbackDays = c.lookbackDays,
        )
    }

    /**
     * The plan's acting AI readings put on the rides of their own agency (by `operatorGlobalId`), so each shows on the ride it
     * changes, with the AI badge and its notice. A reading of an agency no ride of this route uses is not put on it.
     */
    fun withActedNotices(itinerary: Itinerary, acted: List<ReadNoticeDto>): Itinerary {
        if (acted.isEmpty()) return itinerary
        val legs = itinerary.legs.map { leg ->
            val op = leg.operatorGlobalId?.takeIf { leg.isTransit && it.isNotBlank() } ?: return@map leg
            val mine = acted.filter { it.operatorGlobalId == op }
            if (mine.isEmpty()) return@map leg
            val facts = leg.facts ?: LegFacts()
            leg.copy(facts = facts.copy(notes = (facts.notes + notes(emptyList(), mine)).distinct()))
        }
        return itinerary.copy(legs = legs)
    }

    /**
     * What is said about a ride besides its times, as notes: the alerts an AI reading made (the others go to the leg's
     * alerts), the AI readings of agency notices (quoted, never reworded), general warnings and our own live observations.
     * Notes with no words are left out.
     */
    fun notes(
        aiAlerts: List<DepartureAlertDto>,
        readings: List<ReadNoticeDto>,
        warnings: List<GeneralWarningDto> = emptyList(),
        observations: List<LiveObservationDto> = emptyList(),
    ): List<RideNote> {
        val notes = ArrayList<RideNote>()
        aiAlerts.forEach { a ->
            val title = a.header?.trim().orEmpty()
            val text = a.description?.trim().orEmpty()
            if (title.isNotEmpty() || text.isNotEmpty()) notes += RideNote(RideNote.ALERT, title.ifEmpty { text },
                if (title.isEmpty()) "" else text, ai = true, url = RideWords.safeLink(a.noticeUrl ?: a.url), source = a.sourceName,
                level = a.level?.takeIf { it.isNotBlank() })
        }
        readings.forEach { r -> notes += readingNote(r) }
        warnings.forEach { w -> warningNote(w)?.let { notes += it } }
        observations.forEach { o ->
            val sentence = o.sentenceEn.trim()
            if (sentence.isNotEmpty()) notes += RideNote(RideNote.OBSERVATION, sentence, source = o.source.ifBlank { null })
        }
        return notes.distinctBy { listOf(it.kind, it.title, it.text) }
    }

    /**
     * One AI reading of an agency's notice as a note: its header or effect, its quoted words (none with the text hidden), its
     * agency and printed day, where it applies, when it is in force and the trips it adds. Always read by AI.
     */
    fun readingNote(r: ReadNoticeDto): RideNote {
        val header = r.header?.trim()?.takeIf { !r.textHidden && it.isNotEmpty() }
        val quotes = if (r.textHidden) emptyList() else r.quotes.map { it.trim() }.filter { it.isNotEmpty() }
        val periods = r.periods.mapNotNull { noticePeriod(it, open = false) } + r.openFrom.mapNotNull { noticePeriod(it, open = true) }
        return RideNote(RideNote.READING, header ?: RideWords.noticeEffect(r.effect), quotes.joinToString("\n") { "“$it”" },
            ai = true, url = RideWords.safeLink(r.noticeUrl ?: r.url), source = r.operatorName.ifBlank { r.officialName }.ifBlank { null },
            date = r.noticeDate?.takeIf { it.isNotBlank() }, level = r.level?.takeIf { it.isNotBlank() },
            operatorGlobalId = r.operatorGlobalId.ifBlank { null }, periods = periods,
            timeZone = r.timeZone?.takeIf { it.isNotBlank() }, trips = r.trips.mapNotNull(::noticeTrip))
    }

    /** A general event as a warning note: its header (or the server's sentence) and the sentence; its kind as the source. */
    fun warningNote(w: GeneralWarningDto): RideNote? {
        val header = w.header?.trim()?.takeIf { it.isNotEmpty() }
        val sentence = w.sentence.trim()
        if (header == null && sentence.isEmpty()) return null
        return RideNote(RideNote.WARNING, header ?: sentence, if (header != null) sentence else "", ai = w.ai,
            url = RideWords.safeLink(w.noticeUrl), source = w.category.takeIf { it.isNotBlank() }?.let(RideWords::generalCategory),
            level = "general")
    }

    /** One period of a reading; null when its start does not read (never guessed). [open] periods have no end. */
    private fun noticePeriod(p: NoticePeriodDto, open: Boolean): NoticePeriod? {
        val start = instant(p.startUtc) ?: return null
        return NoticePeriod(start, if (open) null else instant(p.endUtc), p.allDay)
    }

    /** One added trip; null without a line name. A time is kept only where the notice gives one at this stop. */
    private fun noticeTrip(t: NoticeTripDto): NoticeTrip? {
        val line = t.lineName?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        val at = if (t.hereTimeGiven) instant(t.hereDepartureUtc) else null
        return NoticeTrip(line = line, headsign = t.headsign?.trim()?.takeIf { it.isNotEmpty() },
            stopName = t.hereStopName?.trim()?.takeIf { it.isNotEmpty() }, departure = at, timeGiven = at != null,
            timeZone = t.timeZone?.takeIf { it.isNotBlank() }, moreDays = maxOf(0, t.moreDays))
    }

    /** The state of one leg from `journeys/status`: cancelled, reduced, skipped, live state and notes. */
    fun legFacts(answer: JourneyStatusLegDto): LegFacts = LegFacts(
        cancelReason = answer.cancelReason?.trim()?.takeIf { answer.cancelled && it.isNotEmpty() },
        cancelByAi = answer.cancelled && answer.cancelSource == AI_SOURCE,
        reduced = answer.reduced,
        reducedByAi = answer.reduced && answer.reducedSource == AI_SOURCE,
        skippedAtBoard = answer.skippedAtBoard,
        skippedAtAlight = answer.skippedAtAlight,
        skipByAi = (answer.skippedAtBoard || answer.skippedAtAlight) && answer.skipSource == AI_SOURCE,
        liveState = answer.liveState?.takeIf { it.isNotBlank() },
        liveAsOf = instant(answer.liveAsOfUtc),
        notes = notes(answer.alerts.filter { it.ai }, answer.readNotices, answer.generalWarnings, answer.liveObservations),
    )

    /** The `…Source` value of a state an AI reading of a notice caused. */
    const val AI_SOURCE = "AiNotice"

    /** [existing] alerts with the answer's own (not AI-made) alerts added, each once. */
    private fun withAlerts(existing: List<Alert>?, answer: List<DepartureAlertDto>): List<Alert>? {
        val added = answer.filter { !it.ai }.map { departureAlert(it) }
        if (added.isEmpty()) return existing
        return (existing.orEmpty() + added).distinctBy { it.headerText to it.descriptionText }
    }

    /** The legs of [itinerary] that `journeys/status` can check, with their index in the itinerary (a leg with no operator cannot be asked). */
    fun journeyStatusRequest(itinerary: Itinerary): Pair<JourneyStatusRequestDto, List<Int>> {
        val indices = ArrayList<Int>()
        val legs = ArrayList<JourneyStatusLegRequestDto>()
        itinerary.legs.forEachIndexed { index, leg ->
            val operator = leg.operatorGlobalId
            if (leg.isTransit && !operator.isNullOrBlank()) {
                indices += index
                legs += JourneyStatusLegRequestDto(
                    operatorGlobalId = operator,
                    tripId = leg.tripId,
                    fromStopId = leg.from.stopId,
                    toStopId = leg.to.stopId,
                    startTime = leg.startTime.toString(),
                    endTime = leg.endTime.toString(),
                    scheduledStartTime = leg.scheduledStartTime?.toString(),
                    scheduledEndTime = leg.scheduledEndTime?.toString(),
                    routeShortName = leg.routeShortName,
                    fromName = leg.from.name,
                    toName = leg.to.name,
                )
            }
        }
        return JourneyStatusRequestDto(legs = legs) to indices
    }

    /**
     * The route with the live times `journeys/status` gives: a leg whose trip status is known takes its estimated times and its
     * cancellation; a leg with no known status keeps what the plan said.
     */
    fun applyJourneyStatus(itinerary: Itinerary, indices: List<Int>, status: JourneyStatusResponseDto): Itinerary {
        if (status.legs.size != indices.size) throw ApiException(L10n.t("Something went wrong. Please try again."))
        val legs = itinerary.legs.toMutableList()
        indices.forEachIndexed { k, index ->
            val answer = status.legs[k]
            // The facts are read for every asked leg: a leg the server knows nothing about has none, which clears old ones.
            legs[index] = legs[index].copy(facts = legFacts(answer).takeIf { !it.isEmpty }, crowding = crowding(answer.crowding),
                alerts = withAlerts(legs[index].alerts, answer.alerts))
            if (!answer.tripStatusKnown) return@forEachIndexed
            val leg = legs[index]
            val estimatedStart = instant(answer.estimatedDepartureUtc)
            val estimatedEnd = instant(answer.estimatedArrivalUtc)
            val start = estimatedStart ?: leg.startTime
            val end = estimatedEnd ?: leg.endTime
            legs[index] = leg.copy(
                startTime = start,
                endTime = end,
                cancelled = answer.cancelled,
                realTime = answer.delayMeasured && (estimatedStart != null || estimatedEnd != null),
                from = leg.from.copy(departure = start),
                to = leg.to.copy(arrival = end),
            )
        }
        return itinerary.copy(legs = legs, startTime = legs.first().startTime, endTime = legs.last().endTime,
            reliability = status.reliability?.let { delayFacts(status, indices) })
    }

    // --- Boards --------------------------------------------------------------------------------------------------

    /** One board row at [station], its times in the board's [zone] (null when the answer gave none). Null without a scheduled time. */
    fun stopTime(dto: DepartureDto, station: StationRef, zone: String?): StopTime? {
        val scheduled = instant(dto.scheduledDepartureUtc) ?: return null
        val estimated = instant(dto.estimatedDeparture)
        val place = Place(
            name = station.name,
            // A station's board is asked by its number, the map's own (stations/{id}/departures); its permanent id rides beside it.
            stopId = station.id.toString(),
            globalId = station.globalId,
            lat = station.lat,
            lon = station.lon,
            tz = zone,
            departure = estimated ?: scheduled,
            scheduledDeparture = scheduled,
            alerts = dto.alerts.map { departureAlert(it) },
        )
        return StopTime(
            place = place,
            mode = modeOfRouteType(dto.routeType),
            mapRouteType = dto.routeType?.takeIf { it.isNotBlank() },
            realTime = estimated != null && dto.delayMeasured,
            headsign = dto.direction,
            routeShortName = dto.routeName,
            displayName = dto.routeName,
            tripId = dto.tripId,
            cancelled = dto.isCancelled,
            tripCancelled = dto.isCancelled,
            crowding = crowding(dto.crowding),
            facts = LegFacts(
                cancelReason = dto.cancelReason?.trim()?.takeIf { dto.isCancelled && it.isNotEmpty() },
                cancelByAi = (dto.isCancelled || dto.skippedHere) && dto.cancelSource == AI_SOURCE,
                skippedAtBoard = dto.skippedHere,
                skipByAi = dto.skippedHere && dto.cancelSource == AI_SOURCE,
                notes = notes(dto.alerts.filter { it.ai }, dto.readNotices),
            ).takeIf { !it.isEmpty },
        )
    }

    /**
     * A live vehicle's whole trip as one ride, from its first stop to its last, with the stops between. Each stop must name a
     * station [known] by its number and have a time; a trip with a stop that cannot be placed, or with fewer than two stops,
     * is null. A position is never guessed.
     */
    fun vehicleTrip(dto: VehicleTripDto, key: String, known: Map<String, StationRef>): Itinerary? {
        if (!dto.found) return null
        // A skipped stop is left out of the ride (the vehicle does not stop there) and said in the ride's facts.
        val stops = dto.stops.filter { !it.skipped }
        if (stops.size < 2) return null
        val placed = ArrayList<Place>(stops.size)
        for (stop in stops) {
            val station = stop.stationId?.let { known[it.toString()] } ?: return null
            // Too-old live data: the times are the timetable's, never the last estimates.
            val delay = if (dto.realtimeExpired) 0L else (stop.delaySeconds ?: 0).toLong()
            val scheduledArrival = instant(stop.scheduledArrivalUtc)
            val scheduledDeparture = instant(stop.scheduledDepartureUtc)
            val estimatedArrival = if (dto.realtimeExpired) null else instant(stop.estimatedArrivalUtc)
            placed += Place(
                name = station.name,
                stopId = station.id.toString(),
                globalId = station.globalId,
                lat = station.lat,
                lon = station.lon,
                // Each stop in its own zone; the trip's where the stop names none.
                tz = stop.timeZone?.takeIf { it.isNotBlank() } ?: dto.timeZone,
                arrival = estimatedArrival ?: scheduledArrival?.plusSeconds(delay),
                departure = scheduledDeparture?.plusSeconds(delay),
                scheduledArrival = scheduledArrival,
                scheduledDeparture = scheduledDeparture,
                approximate = stop.scheduleIsApproximate.takeIf { it },
            )
        }
        val first = placed.first()
        val last = placed.last()
        val start = first.departure ?: return null
        val end = last.arrival ?: return null
        val leg = Leg(
            mode = modeOfRouteType(dto.routeType),
            mapRouteType = dto.routeType?.takeIf { it.isNotBlank() },
            from = first,
            to = last,
            duration = (end.epochSecond - start.epochSecond).toInt().coerceAtLeast(0),
            startTime = start,
            endTime = end,
            scheduledStartTime = first.scheduledDeparture,
            scheduledEndTime = last.scheduledArrival,
            realTime = dto.hasRealtime,
            headsign = dto.tripHeadsign,
            routeShortName = dto.routeShortName,
            displayName = dto.routeLongName,
            tripId = key,
            cancelled = dto.cancelled,
            intermediateStops = placed.subList(1, placed.size - 1).takeIf { it.isNotEmpty() },
            alerts = withAlerts(null, dto.alerts),
            crowding = crowding(dto.crowding),
            facts = vehicleTripFacts(dto, known).takeIf { !it.isEmpty },
        )
        return Itinerary(id = stableKey(key), duration = leg.duration, startTime = start, endTime = end, transfers = 0, legs = listOf(leg))
    }

    /** The state of a vehicle's trip: cancelled, reduced, its skipped stops, an assumed date, old live data, its notes. */
    fun vehicleTripFacts(dto: VehicleTripDto, known: Map<String, StationRef>): LegFacts {
        fun name(stop: VehicleTripStopDto) = stop.stationId?.let { known[it.toString()]?.name } ?: stop.name.trim()
        val skipped = dto.stops.filter { it.skipped }
        return LegFacts(
            cancelReason = dto.cancelReason?.trim()?.takeIf { dto.cancelled && it.isNotEmpty() },
            cancelByAi = dto.cancelled && dto.cancelSource == AI_SOURCE,
            reduced = dto.reduced,
            reducedByAi = dto.reduced && dto.reducedSource == AI_SOURCE,
            dateAssumed = !dto.serviceDateCertain,
            daysUnconfirmed = dto.serviceDaysUnconfirmed,
            realtimeExpired = dto.realtimeExpired,
            skippedStops = skipped.filter { it.skipSource != AI_SOURCE }.map(::name).filter { it.isNotEmpty() },
            skippedStopsByAi = skipped.filter { it.skipSource == AI_SOURCE }.map(::name).filter { it.isNotEmpty() },
            alertsNotLoaded = !dto.alertsLoaded,
            notes = notes(dto.alerts.filter { it.ai }, dto.readNotices),
        )
    }

    /** A trip id of ours: a MOTIS trip id (`YYYYMMDD_HH:MM_{tag}_{version}:{trip}`), the form a planned leg carries. */
    fun isMotisTripId(id: String): Boolean = Regex("^\\d{8}_\\d{2}:\\d{2}_.+:.+$").matches(id)

    /**
     * A live vehicle from `realtime/vehicles` as a track of one piece: the server's reported position, held from [start] to
     * [end]. The answer has no next stop and no shape, so the vehicle is drawn where it was reported and never moved along a
     * route. Its id is the key `veh:{feedId}:{vehicleId}` that [TransitousClient.trip] reads back. A vehicle with no feed id or
     * no position is left out.
     */
    fun vehicleTrack(dto: VehicleResponseDto, start: Instant, end: Instant): VehicleTrack? {
        val feedId = dto.feedId?.takeIf { it.isNotBlank() } ?: return null
        if (dto.vehicleId.isBlank()) return null
        val lat = dto.latitude ?: return null
        val lon = dto.longitude ?: return null
        val mode = modeOfRouteType(dto.routeType)
        val delay = dto.delaySeconds?.let { Math.round(it / 60.0).toInt() } ?: 0
        val piece = VehicleTrack.Piece(start, end, PolylineRuler(listOf(LatLon(lat, lon))), "", delay)
        val name = TransitLabels.clean(dto.routeShortName) ?: TransitLabels.clean(dto.routeLongName) ?: ModeStyle.label(mode)
        val routeType = dto.routeType?.takeIf { it.isNotBlank() }
        // The colour of its dot on the map ([MapPalette.vehicle]), never the feed's route colour (09.12.2026).
        val color = MapPalette.vehicle(routeType ?: MapPalette.routeTypeOfMode(mode)).fill
        return VehicleTrack("veh:$feedId:${dto.vehicleId}", name, mode, color, dto.isRealtime, listOf(piece),
            routeType = routeType, routeShortName = TransitLabels.clean(dto.routeShortName), crowding = crowding(dto.crowding))
    }

    /**
     * The delay facts of a planned route from its `journeys/status` answer. [indices] are the itinerary's legs that were asked
     * for, in request order: a habit's legIndex is its position there. A habit that points past them is left out. The answer's
     * chance is never read.
     */
    fun delayFacts(status: JourneyStatusResponseDto, indices: List<Int>): DelayFacts {
        val reliability = status.reliability ?: return DelayFacts(badge = null, legs = emptyList())
        val legs = reliability.legs.mapNotNull { habit ->
            val index = indices.getOrNull(habit.legIndex) ?: return@mapNotNull null
            LegDelayFact(
                legIndex = index,
                delay = habit.delay,
                minutesLow = habit.minutesLow,
                minutesHigh = habit.minutesHigh,
                observations = habit.observations,
                notRunOneIn = habit.notRunOneIn,
                cancelledOneIn = habit.cancelledOneIn,
                notable = habit.notable,
                state = habit.state.ifBlank { "Habit" },
                basis = habit.basis,
                delayBasis = habit.delayBasis,
                routeShortName = habit.routeShortName,
                operatorName = habit.operatorName,
                operatorUnnamed = habit.operatorUnnamed,
            )
        }
        // A change is kept only when both its rides map back to the route; a reason naming no asked leg names none.
        val transfers = reliability.transfers.mapNotNull { t ->
            val from = indices.getOrNull(t.fromLegIndex) ?: return@mapNotNull null
            val to = indices.getOrNull(t.toLegIndex) ?: return@mapNotNull null
            TransferFact(
                fromLeg = from, toLeg = to, state = t.state, stopName = t.stopName, atLeastPercent = t.atLeastPercent,
                risky = t.risky, basis = t.basis, headwayMinutes = t.headwayMinutes, inboundRoute = t.inboundRoute,
                outboundRoute = t.outboundRoute, inboundOperator = t.inboundOperator, outboundOperator = t.outboundOperator,
                inboundLateMinutes = t.inboundLateMinutes, inboundLateCount = t.inboundLateCount, inboundTotal = t.inboundTotal,
                outboundEarlyCount = t.outboundEarlyCount, outboundTotal = t.outboundTotal,
            )
        }
        val reasons = reliability.reasons.filter { it.kind.isNotBlank() }.map { r ->
            ReliabilityReason(
                kind = r.kind, legIndex = r.legIndex?.let { indices.getOrNull(it) }, routeShortName = r.routeShortName,
                operatorName = r.operatorName, operatorUnnamed = r.operatorUnnamed, stopName = r.stopName, percent = r.percent,
                minutes = r.minutes, basis = r.basis,
            )
        }
        return DelayFacts(
            badge = reliability.badge.takeIf { it.isNotBlank() }, legs = legs, actionable = reliability.actionable,
            leaveEarlierSeconds = reliability.leaveEarlierSeconds, firstLegHeadwayMinutes = reliability.firstLegHeadwayMinutes,
            reasons = reasons, transfers = transfers,
        )
    }

    // --- Notices (10.12.2026; iOS TransitNotices.swift) --------------------------------------------------------------

    /**
     * A station's notices by agency and source, from `stations/{id}/notices` (and the groups of an agency's list). A group with
     * nothing to say is left out; a stale one stays, so the screen can say it could not check (never "no notices").
     */
    fun stopNotices(groups: List<AgencyNoticesDto>): List<NoticeGroup> = groups.mapNotNull(::noticeGroup).filter { !it.isEmpty }

    /** One group: the agency's own notices (each once, by header) and the AI readings that name this station. */
    fun noticeGroup(g: AgencyNoticesDto): NoticeGroup? {
        val id = g.operatorGlobalId.trim().ifEmpty { return null }
        val zone = g.timeZone?.takeIf { it.isNotBlank() }
        val notices = distinctNotices(g.items.mapNotNull { noticeNote(it, zone, id) })
        return NoticeGroup(
            operatorGlobalId = id,
            operatorName = g.operatorName.trim().ifEmpty { g.officialName?.trim().orEmpty() }.ifEmpty { id },
            operatorUnnamed = g.operatorUnnamed,
            sourceName = g.sourceName?.trim().orEmpty(),
            isStale = g.isStale,
            credit = g.credit?.trim()?.takeIf { it.isNotEmpty() },
            textHidden = g.textHidden,
            hiddenNoticeCount = maxOf(0, g.hiddenNoticeCount),
            notices = notices,
            readings = g.readNotices.map(::readingNote).distinct(),
        )
    }

    /**
     * One agency notice as a note: its header (else its text), its full text (else its summary), the day it was published in
     * the agency's zone, where it applies, its own page (https only) and what the AI read from it. Null when it has no words.
     */
    fun noticeNote(item: AgencyNoticeItemDto, zone: String?, operatorGlobalId: String?): RideNote? {
        val header = item.header?.trim()?.takeIf { it.isNotEmpty() }
        val body = (item.fullText?.trim()?.takeIf { it.isNotEmpty() }) ?: item.description?.trim()?.takeIf { it.isNotEmpty() }
        val title = header ?: body ?: return null
        val text = if (header == null || body == header) "" else body.orEmpty()
        return RideNote(RideNote.NOTICE, title, text, ai = item.ai, url = RideWords.safeLink(item.noticeUrl ?: item.url),
            source = if (item.notTiedToOneAgency) L10n.t("Covers several agencies") else null,
            date = publishedDay(item.publishedAt, zone), level = item.level?.takeIf { it.isNotBlank() },
            operatorGlobalId = operatorGlobalId, effects = item.readEffects.map { it.trim() }.filter { it.isNotEmpty() })
    }

    /**
     * The printed day (`yyyy-MM-dd`) of an agency's notice: its instant read in the agency's zone, or in UTC when the answer
     * names none (the server then sent the UTC date). Null when it does not read.
     */
    fun publishedDay(text: String?, zone: String?): String? {
        val at = instant(text) ?: return null
        val z = zone?.let { runCatching { java.time.ZoneId.of(it) }.getOrNull() } ?: java.time.ZoneOffset.UTC
        return at.atZone(z).toLocalDate().toString()
    }

    /**
     * One notice per header: the server can list a notice twice (its title alone, then with its text), and the same notice
     * comes once per saved stop. The copy with the longest text is kept, in the order first seen.
     */
    fun distinctNotices(notices: List<RideNote>): List<RideNote> {
        val byHeader = LinkedHashMap<String, RideNote>()
        notices.forEach { n ->
            val key = n.title.lowercase()
            val kept = byHeader[key]
            if (kept == null || n.text.length > kept.text.length) byHeader[key] = n
        }
        return byHeader.values.toList()
    }

    /** An agency's notice list. */
    fun agencyNoticeList(w: AgencyNoticeListDto, asked: String): AgencyNoticeList {
        val id = w.operatorGlobalId.trim().ifEmpty { asked }
        return AgencyNoticeList(
            operatorGlobalId = id,
            operatorName = w.operatorName.trim().ifEmpty { w.officialName?.trim().orEmpty() }.ifEmpty { id },
            officialName = w.officialName?.trim().orEmpty(),
            hasSource = w.hasSource,
            truncated = w.truncated,
            groups = stopNotices(w.groups),
        )
    }

    /** The general events around a point as warning notes, each once. */
    fun generalEventNotes(w: GeneralEventsDto): List<RideNote> = w.events.mapNotNull { e -> e.warning?.let(::warningNote) }.distinct()

    // --- Places and rentals --------------------------------------------------------------------------------------

    /** A search row as the app's place-search model. Station rows are "STOP" and carry their permanent id. */
    fun geocodeMatch(row: SearchRowDto): GeocodeMatch? {
        val lat = row.lat ?: return null
        val lon = row.lon ?: return null
        val isStation = row.station != null || row.kind.equals("station", ignoreCase = true)
        return GeocodeMatch(
            type = if (isStation) "STOP" else row.kind.uppercase(),
            name = row.title,
            id = row.station?.members?.firstOrNull()?.globalId.orEmpty(),
            lat = lat,
            lon = lon,
            country = row.countryCode,
            areas = listOfNotNull(row.area?.let { GeocodeArea(it) }),
            category = row.category,
            // What a search pick sends back (SearchPick): the row's own kind and a station's stop ids, busiest first.
            searchKind = row.kind.ifEmpty { null },
            onestopIds = row.station?.members.orEmpty().mapNotNull { m -> m.onestopId?.takeIf { it.isNotEmpty() } },
        )
    }

    /** Bike and scooter stations and free vehicles. A free vehicle's answer names no provider, so its provider group is empty. */
    fun rentals(stations: List<MobilityStationDto>, vehicles: List<MobilityVehicleDto>): RentalsResponse {
        val stationRows = stations.mapNotNull { s ->
            val lat = s.latitude ?: return@mapNotNull null
            val lon = s.longitude ?: return@mapNotNull null
            RentalsResponse.Station(
                id = s.stationId,
                providerGroupId = s.providerName,
                name = s.name,
                lat = lat,
                lon = lon,
                numVehiclesAvailable = s.availableVehicles,
                formFactors = listOf(s.formFactor),
            )
        }
        val vehicleRows = vehicles.mapNotNull { v ->
            val lat = v.latitude ?: return@mapNotNull null
            val lon = v.longitude ?: return@mapNotNull null
            RentalsResponse.Vehicle(id = v.vehicleId, providerGroupId = "", lat = lat, lon = lon, formFactor = v.formFactor)
        }
        val groups = stations.map { it.providerName }.distinct().map { RentalsResponse.Group(id = it, name = it) }
        return RentalsResponse(providerGroups = groups, stations = stationRows, vehicles = vehicleRows)
    }
}

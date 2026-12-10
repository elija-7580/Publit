// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

package io.github.elija7580.publit.data

import kotlinx.serialization.Serializable

/*
 * The map's answers as TransitGraphAPI sends them (camelCase JSON, the C# contracts in TransitGraphAPI/Contracts and
 * Routing/Planning/PlanModels.cs). Every field is optional with a default: an answer missing one field loses that field,
 * and the mapping in TransitGraphMapping decides what a missing value means. Times are ISO 8601 strings, parsed there.
 */

/** `POST plan` body (PlanRequest). Only the fields the app sends; the server's defaults apply to the rest. */
@Serializable
internal data class PlanRequestDto(
    val fromLat: Double,
    val fromLon: Double,
    val toLat: Double,
    val toLon: Double,
    /** An instant with its offset (`Z`). Left out when the search is "now". */
    val departAt: String? = null,
    val arriveBy: Boolean,
    val transitModes: List<String>? = null,
    /** Required in the body: the server's default is true, and the app means false unless the rider chose sharing. */
    val includeSharedMobility: Boolean,
    val wheelchair: Boolean = false,
)

@Serializable
internal data class PlanItineraryDto(
    val durationSeconds: Int = 0,
    val startTime: String? = null,
    val endTime: String? = null,
    val legs: List<PlanLegDto> = emptyList(),
)

@Serializable
internal data class PlanLegDto(
    val mode: String = "",
    val startTime: String? = null,
    val endTime: String? = null,
    val scheduledStartTime: String? = null,
    val scheduledEndTime: String? = null,
    val distanceMeters: Double? = null,
    val isTransit: Boolean = false,
    val from: PlanPlaceDto? = null,
    val to: PlanPlaceDto? = null,
    val routeShortName: String? = null,
    val routeLongName: String? = null,
    val tripShortName: String? = null,
    val operatorGlobalId: String? = null,
    val tripGtfsId: String? = null,
    val realtimeState: Boolean = false,
    /** Encoded polyline, precision 5 (the server recodes it). */
    val geometry: String? = null,
    val alerts: List<PlanAlertDto> = emptyList(),
    val isCancelled: Boolean = false,
    val fromTimeZone: String? = null,
    val toTimeZone: String? = null,
    val intermediateStops: List<PlanIntermediateStopDto>? = null,
    /** Why the ride is cancelled; with [cancelSource] `AiNotice` it is an AI reading's header (the app sends `aiacts=1`). */
    val cancelReason: String? = null,
    val cancelSource: String? = null,
    val reduced: Boolean = false,
    val reducedSource: String? = null,
)

/**
 * The plan answer with `aiacts=1` (PlanResponse): the routes, and the AI readings that act now on their agencies or near the
 * ends ([aiActedNotices], each shown with the AI badge). Without the marker the server answers the bare route array.
 */
@Serializable
internal data class PlanWithNoticesDto(
    val itineraries: List<kotlinx.serialization.json.JsonElement> = emptyList(),
    val aiActedNotices: List<ReadNoticeDto> = emptyList(),
)

@Serializable
internal data class PlanPlaceDto(
    val name: String? = null,
    val lat: Double? = null,
    val lon: Double? = null,
    /** MOTIS's stop id: the key `journeys/status` takes for this stop. */
    val stopId: String? = null,
    val operatorStopName: String? = null,
    val track: String? = null,
    /** The permanent station id (GlobalId) of the station this stop belongs to, when it has one. */
    val stationGlobalId: String? = null,
)

@Serializable
internal data class PlanIntermediateStopDto(
    val name: String? = null,
    val lat: Double? = null,
    val lon: Double? = null,
    val arrivalUtc: String? = null,
    val departureUtc: String? = null,
)

@Serializable
internal data class PlanAlertDto(
    val header: String? = null,
    val description: String? = null,
    val effect: String? = null,
    val noticeUrl: String? = null,
)

/** One station as the map's station lists send it (StationResponse). `id` is the number the board routes take. */
@Serializable
internal data class StationDto(
    val id: Int = 0,
    val globalId: String? = null,
    val name: String = "",
    val latitude: Double? = null,
    val longitude: Double? = null,
)

/** A paged list (PagedResult): the rows are in `data`. */
@Serializable
internal data class PagedStationsDto(val data: List<StationDto> = emptyList())

/**
 * `GET stations?format=geojson`: the stations of an area as the map page reads them, each with its kinds of transport.
 * [truncated] is set when the server's feature limit (5,000) cut the list.
 */
@Serializable
internal data class StationsGeoJsonDto(
    val features: List<StationFeatureDto> = emptyList(),
    val truncated: Boolean = false,
)

@Serializable
internal data class StationFeatureDto(
    val geometry: PointGeometryDto? = null,
    val properties: StationPropertiesDto? = null,
)

/** A GeoJSON point: `[lon, lat]`. */
@Serializable
internal data class PointGeometryDto(val coordinates: List<Double> = emptyList())

/** One station's properties in the GeoJSON answer (StationManager.GetAllGeoJsonAsync). Only the fields the app reads. */
@Serializable
internal data class StationPropertiesDto(
    val id: Int = 0,
    val globalId: String? = null,
    val name: String = "",
    /** `Stop`, `Station`, `Airport` … (the server's StationType). */
    val stationType: String? = null,
    val primaryRouteType: String? = null,
    /** Every route type at the station, ranked (train before bus); the primary one alone when the server has no set. */
    val routeTypes: List<String> = emptyList(),
)

/**
 * One alert (DepartureAlertDto). [ai] is set when an AI reading of a notice made it: it is then shown with the AI badge, the
 * "Read by AI and may be wrong" warning and a link to [noticeUrl]. [sourceName] is whose alert it is.
 */
@Serializable
internal data class DepartureAlertDto(
    val header: String? = null,
    val description: String? = null,
    val severity: String? = null,
    val effect: String? = null,
    val url: String? = null,
    val ai: Boolean = false,
    val noticeUrl: String? = null,
    val sourceName: String? = null,
    /** Where the alert applies (trip, stop, line, mode, agency, network); null from an older server. */
    val level: String? = null,
)

/**
 * How full a vehicle is, or usually is (CrowdingResponse, the crowding plan). [kind] is Live or Usual; [level] is ManySeats,
 * FewSeats, StandingRoom, Full or NotTakingPassengers. Live carries [asOfUtc]; Usual carries the hour, day kind, zone and the
 * day counts. No percentage is ever sent. A null crowding on an answer means nothing is known, never a level.
 */
@Serializable
internal data class CrowdingDto(
    val kind: String = "",
    val level: String = "",
    val sourceName: String = "",
    val asOfUtc: String? = null,
    val dayKind: String? = null,
    val localHour: Int? = null,
    val timeZone: String? = null,
    val daysRecorded: Int? = null,
    val daysWithLevel: Int? = null,
    val lookbackDays: Int? = null,
)

/** One board row (DepartureResponse). Its times are the `…Utc` fields; the station's zone comes in the board's header or answer. */
@Serializable
internal data class DepartureDto(
    val tripId: String = "",
    val routeName: String = "",
    val direction: String = "",
    val scheduledDepartureUtc: String? = null,
    val estimatedDeparture: String? = null,
    val routeType: String? = null,
    val isCancelled: Boolean = false,
    val delayMeasured: Boolean = true,
    val alerts: List<DepartureAlertDto> = emptyList(),
    /** How full the vehicle is when it is close, or usually is at this stop and hour; null when nothing is known. */
    val crowding: CrowdingDto? = null,
    /** Why the row is cancelled; [cancelSource] `AiNotice` when an AI reading made it (the app sends `aiacts=1`). */
    val cancelReason: String? = null,
    val cancelSource: String? = null,
    /** The run goes ahead but does not stop here. */
    val skippedHere: Boolean = false,
    /** The AI readings that name this run's line or stop. */
    val readNotices: List<ReadNoticeDto> = emptyList(),
)

/**
 * An AI reading of an agency's notice (ReadNoticeResponse): it is always read by AI ([ai], [readByAi]) and is shown with the
 * AI badge, the warning and "From this notice" ([noticeUrl], else [url]). [quotes] are the notice's own words; with
 * [textHidden] the header and quotes are empty and only the [effect] is shown.
 */
@Serializable
internal data class ReadNoticeDto(
    val ai: Boolean = true,
    val readByAi: Boolean = true,
    val operatorGlobalId: String = "",
    val operatorName: String = "",
    /** The notice's printed day (`yyyy-MM-dd`), when it gives one: "Read by AI from ZET's notice of 30 Oct 2026". */
    val noticeDate: String? = null,
    val officialName: String = "",
    val kind: String = "",
    val effect: String = "",
    val header: String? = null,
    val quotes: List<String> = emptyList(),
    val lines: List<String> = emptyList(),
    val stops: List<String> = emptyList(),
    val url: String? = null,
    val noticeUrl: String? = null,
    val textHidden: Boolean = false,
    val credit: String? = null,
    /** Where the reading applies; null from an older server. */
    val level: String? = null,
    /** When it is in force: closed periods, and the ones the notice gives no end for ([openFrom]). Instants as text. */
    val periods: List<NoticePeriodDto> = emptyList(),
    val openFrom: List<NoticePeriodDto> = emptyList(),
    /** The agency's zone the periods are read in. */
    val timeZone: String? = null,
    /** The trips the notice adds, seen from the stop asked about. */
    val trips: List<NoticeTripDto> = emptyList(),
)

/** One period of a reading (ReadNoticePeriodResponse, or ReadNoticeOpenFromResponse without [endUtc]). */
@Serializable
internal data class NoticePeriodDto(
    val startUtc: String? = null,
    val endUtc: String? = null,
    val allDay: Boolean = false,
)

/** A trip a notice adds (`trips[]` of a read notice). [hereTimeGiven] false: the notice gives no time at this stop. */
@Serializable
internal data class NoticeTripDto(
    val lineName: String? = null,
    val headsign: String? = null,
    val mode: String? = null,
    val hereStopName: String? = null,
    val hereDepartureUtc: String? = null,
    val hereTimeGiven: Boolean = false,
    val timeZone: String? = null,
    val moreDays: Int = 0,
)

/** A general event near a leg's boarding or alighting station (PlanGeneralWarningDto): a warning only, never a change. */
@Serializable
internal data class GeneralWarningDto(
    val level: String = "",
    val origin: String = "",
    val ai: Boolean = false,
    val noticeUrl: String? = null,
    val category: String = "",
    val sentence: String = "",
    val header: String? = null,
)

/** Our own live-data observation at a leg's station (PlanLiveObservationDto: vehicles standing still). Never a cause. */
@Serializable
internal data class LiveObservationDto(
    val kind: String = "",
    val placeName: String = "",
    val minutesStanding: Int = 0,
    val vehicleCount: Int = 0,
    val lines: List<String> = emptyList(),
    val sentenceEn: String = "",
    val sentenceHr: String = "",
    val source: String = "",
)

/** One entry of `stations/departures/batch` (StationDeparturesResponse). */
@Serializable
internal data class StationDeparturesDto(
    val stationId: Int = 0,
    val stationGlobalId: String? = null,
    val found: Boolean = true,
    val timeZone: String? = null,
    val departures: List<DepartureDto> = emptyList(),
)

@Serializable
internal data class SearchResponseDto(val results: List<SearchRowDto> = emptyList())

@Serializable
internal data class SearchRowDto(
    val kind: String = "",
    val title: String = "",
    val area: String? = null,
    val countryCode: String? = null,
    val category: String? = null,
    val lat: Double? = null,
    val lon: Double? = null,
    val station: SearchStationDto? = null,
)

@Serializable
internal data class SearchStationDto(val members: List<SearchMemberDto> = emptyList())

@Serializable
internal data class SearchMemberDto(
    val id: Int = 0,
    val onestopId: String? = null,
    val globalId: String? = null,
    val lat: Double? = null,
    val lon: Double? = null,
)

/** One bike or scooter station (MobilityStationResponse). */
@Serializable
internal data class MobilityStationDto(
    val id: Int = 0,
    val stationId: String = "",
    val name: String = "",
    val latitude: Double? = null,
    val longitude: Double? = null,
    val availableVehicles: Int = 0,
    val formFactor: String = "bicycle",
    val providerName: String = "",
)

/** One free bike or scooter (MobilityVehicleResponse). */
@Serializable
internal data class MobilityVehicleDto(
    val vehicleId: String = "",
    val latitude: Double? = null,
    val longitude: Double? = null,
    val formFactor: String = "bicycle",
)

@Serializable
internal data class PagedMobilityDto(val data: List<MobilityStationDto> = emptyList())

/** `POST journeys/status` body (JourneyStatusRequest). Times are offset instants. */
@Serializable
internal data class JourneyStatusRequestDto(val legs: List<JourneyStatusLegRequestDto> = emptyList())

@Serializable
internal data class JourneyStatusLegRequestDto(
    val operatorGlobalId: String,
    val tripId: String? = null,
    val fromStopId: String? = null,
    val toStopId: String? = null,
    val startTime: String,
    val endTime: String? = null,
    val scheduledStartTime: String? = null,
    val scheduledEndTime: String? = null,
    val routeShortName: String? = null,
    val fromName: String? = null,
    val toName: String? = null,
)

@Serializable
internal data class JourneyStatusResponseDto(
    val legs: List<JourneyStatusLegDto> = emptyList(),
    /** The journey's reliability read from the recorded history (never null from the server for a transit journey). */
    val reliability: ReliabilityDto? = null,
)

/**
 * The reliability read of a journey (ReliabilityDto). Only its facts are read: the badge, [actionable] (the one server-side
 * decision: false means no badge and no reasons are shown), the leave-earlier minutes, each transit leg's habit, the reasons
 * and each change's transfer read. The server's journey chance (`chance`, `onTimeChance`, `spareSeconds`, `recoveryUnknown`)
 * is for ranking and is not read at all.
 */
@Serializable
internal data class ReliabilityDto(
    /** Reliable, UsuallyOk, Risky or NoData. */
    val badge: String = "",
    val actionable: Boolean = false,
    val leaveEarlierSeconds: Int? = null,
    val firstLegHeadwayMinutes: Int? = null,
    val legs: List<LegHabitDto> = emptyList(),
    val reasons: List<ReliabilityReasonDto> = emptyList(),
    val transfers: List<TransferReadDto> = emptyList(),
)

/** One reason behind the badge (ReliabilityReasonDto): a kind and the numbers it needs; the app words it. */
@Serializable
internal data class ReliabilityReasonDto(
    val kind: String = "",
    val legIndex: Int? = null,
    val routeShortName: String? = null,
    val operatorName: String? = null,
    val operatorUnnamed: Boolean = false,
    val stopName: String? = null,
    val fromHour: Int? = null,
    val toHour: Int? = null,
    val percent: Int? = null,
    val minutes: Int? = null,
    val basis: String = "",
)

/**
 * One change between two transit legs (TransferReadDto). On `journeys/status` [fromLegIndex] and [toLegIndex] count the
 * requested legs. Only [state] Read carries [atLeastPercent], a floored lower bound read from recorded delays; Frequent carries
 * [headwayMinutes]; NoHistory and DelayNotMeasured carry no chance. The counts are recorded runs, never predictions.
 */
@Serializable
internal data class TransferReadDto(
    val fromLegIndex: Int = 0,
    val toLegIndex: Int = 0,
    val stopName: String? = null,
    val inboundRoute: String? = null,
    val outboundRoute: String? = null,
    val inboundOperator: String? = null,
    val outboundOperator: String? = null,
    val marginSeconds: Int = 0,
    val walkSeconds: Int = 0,
    val state: String = "",
    val atLeastPercent: Int? = null,
    val risky: Boolean = false,
    val basis: String = "",
    val headwayMinutes: Int? = null,
    val inboundLive: Boolean = false,
    val outboundLive: Boolean = false,
    val inboundLateMinutes: Int? = null,
    val inboundLateCount: Long? = null,
    val inboundTotal: Long? = null,
    val outboundEarlyCount: Long? = null,
    val outboundTotal: Long? = null,
)

/**
 * One transit leg's habit (LegHabitDto). [legIndex] is the leg's position in the request (the operator legs sent).
 * [delay] is "Late" or "Early" for the usual departure delay at the boarding stop; [observations] is the recorded-run count
 * that delay was read from. [notRunOneIn] and [cancelledOneIn] are the "one run in N" facts, each set only at 10% or more.
 */
@Serializable
internal data class LegHabitDto(
    val legIndex: Int = 0,
    val routeShortName: String? = null,
    val operatorName: String? = null,
    val state: String = "",
    val notRunOneIn: Int? = null,
    val cancelledOneIn: Int? = null,
    val delay: String? = null,
    val minutesLow: Int? = null,
    val minutesHigh: Int? = null,
    val observations: Long? = null,
    val delayBasis: String? = null,
    val notable: Boolean = false,
    val basis: String = "",
    /** The agency is a placeholder with no real name: riders see "company not named" beside it. */
    val operatorUnnamed: Boolean = false,
)

/**
 * One leg's state (JourneyStatusLegResponse). With [tripStatusKnown] false every other field is empty and means nothing.
 * `…Source` fields are `AiNotice` only for a request with `aiacts=1`, which the app sends (owner, 10.12.2026).
 */
@Serializable
internal data class JourneyStatusLegDto(
    val tripStatusKnown: Boolean = false,
    val cancelled: Boolean = false,
    val estimatedDepartureUtc: String? = null,
    val estimatedArrivalUtc: String? = null,
    val delayMeasured: Boolean = true,
    val skippedAtBoard: Boolean = false,
    val skippedAtAlight: Boolean = false,
    val cancelReason: String? = null,
    val cancelSource: String? = null,
    val reduced: Boolean = false,
    val reducedSource: String? = null,
    val skipSource: String? = null,
    /** TimetableOnly, Live, NotSeenRunning or LiveOnly. */
    val liveState: String? = null,
    /** When the prediction behind the estimates was made (an event time, shown in the viewer's zone). */
    val liveAsOfUtc: String? = null,
    val alerts: List<DepartureAlertDto> = emptyList(),
    val readNotices: List<ReadNoticeDto> = emptyList(),
    val generalWarnings: List<GeneralWarningDto> = emptyList(),
    val liveObservations: List<LiveObservationDto> = emptyList(),
    val crowding: CrowdingDto? = null,
)

/** A live vehicle's whole trip (VehicleTripResponse, `realtime/vehicles/{feedId}/{vehicleId}/trip`). */
@Serializable
internal data class VehicleTripDto(
    val found: Boolean = false,
    /** Set only when [found] is false: NoTrip, TripNotInTimetable or LiveOnly. */
    val reason: String? = null,
    val routeShortName: String? = null,
    val routeLongName: String? = null,
    val tripHeadsign: String? = null,
    val routeType: String? = null,
    val hasRealtime: Boolean = false,
    val cancelled: Boolean = false,
    val timeZone: String? = null,
    val stops: List<VehicleTripStopDto> = emptyList(),
    /** How full the vehicle is now (its own feed's live level); null when unknown. */
    val crowding: CrowdingDto? = null,
    /** False when the service day was assumed (the producer sent no date): the screen says "date assumed". */
    val serviceDateCertain: Boolean = true,
    /** The source published no calendar: the run may be listed on a day it does not run. */
    val serviceDaysUnconfirmed: Boolean = false,
    /** The live data is too old: every stop reads from the timetable, and the screen says so. */
    val realtimeExpired: Boolean = false,
    val cancelReason: String? = null,
    val cancelSource: String? = null,
    val reduced: Boolean = false,
    val reducedSource: String? = null,
    /** False until the server's first alert snapshot is built: an empty [alerts] then means "not loaded yet", not "none". */
    val alertsLoaded: Boolean = true,
    val alerts: List<DepartureAlertDto> = emptyList(),
    val readNotices: List<ReadNoticeDto> = emptyList(),
)

@Serializable
internal data class VehicleTripStopDto(
    val stationId: Int? = null,
    val name: String = "",
    val scheduledArrivalUtc: String? = null,
    val scheduledDepartureUtc: String? = null,
    val estimatedArrivalUtc: String? = null,
    val delaySeconds: Int? = null,
    val skipped: Boolean = false,
    /** The stop's own zone; the trip's zone is used where it names none. */
    val timeZone: String? = null,
    /** The timetable marks this time as approximate (GTFS timepoint 0): shown with "~". */
    val scheduleIsApproximate: Boolean = false,
    /** `AiNotice` when an AI reading made the skip (only with `aiacts=1`); null for the operator's own. */
    val skipSource: String? = null,
)

/** One live vehicle (VehicleResponse, an item of `realtime/vehicles`). Its position is the server's latest estimate. */
@Serializable
internal data class VehicleResponseDto(
    val vehicleId: String = "",
    val feedId: String? = null,
    val tripId: String? = null,
    val routeShortName: String? = null,
    val routeLongName: String? = null,
    val tripHeadsign: String? = null,
    val routeType: String? = null,
    val routeColor: String? = null,
    val delaySeconds: Int? = null,
    val isRealtime: Boolean = false,
    val latitude: Double? = null,
    val longitude: Double? = null,
    /** How full the vehicle is now (Live, no closeness test); null when unknown. */
    val crowding: CrowdingDto? = null,
)

/**
 * One agency's notices from one source (AgencyNoticesResponse, an item of `stations/{id}/notices` and a group of
 * `operator-notices/{id}`). A stale group with no items means "couldn't check", never "no notices".
 */
@Serializable
internal data class AgencyNoticesDto(
    val operatorGlobalId: String = "",
    val operatorName: String = "",
    val operatorUnnamed: Boolean = false,
    val officialName: String? = null,
    val sourceName: String? = null,
    val isStale: Boolean = false,
    /** The agency's zone its notice dates were read in; null means they are UTC dates. */
    val timeZone: String? = null,
    val credit: String? = null,
    val readNotices: List<ReadNoticeDto> = emptyList(),
    val textHidden: Boolean = false,
    val hiddenNoticeCount: Int = 0,
    val items: List<AgencyNoticeItemDto> = emptyList(),
)

/**
 * One notice of an agency (AgencyNoticeItemResponse). [ai] is set when an AI reading made it; it is shown with its badge.
 * [publishedAt] is the printed day at 00:00 in the agency's zone. [readEffects] empty means not read, never "no effect".
 */
@Serializable
internal data class AgencyNoticeItemDto(
    val header: String? = null,
    val description: String? = null,
    val url: String? = null,
    val fullText: String? = null,
    val publishedAt: String? = null,
    val notTiedToOneAgency: Boolean = false,
    val readEffects: List<String> = emptyList(),
    val level: String? = null,
    val noticeUrl: String? = null,
    val ai: Boolean = false,
)

/** `operator-notices/{operatorGlobalId}` (AgencyNoticeListResponse). */
@Serializable
internal data class AgencyNoticeListDto(
    val operatorGlobalId: String = "",
    val operatorName: String = "",
    val officialName: String? = null,
    val hasSource: Boolean = false,
    val truncated: Boolean = false,
    val groups: List<AgencyNoticesDto> = emptyList(),
)

/** `general-events` (GeneralEventsResponse): each event's warning and where it is. */
@Serializable
internal data class GeneralEventsDto(val events: List<GeneralEventDto> = emptyList())

@Serializable
internal data class GeneralEventDto(
    val warning: GeneralWarningDto? = null,
    val latitude: Double? = null,
    val longitude: Double? = null,
)

/** `StationIdAnswerResponse` (`GET stations/resolve`): what a station id names now. */
@Serializable
data class StationIdAnswerDto(
    val id: String = "",
    val status: String = "",
    val globalId: String? = null,
    val onestopId: String? = null,
)

/**
 * `GET notices/effects` (the map's notice layer, UI rework step 9): a GeoJSON-like collection of what the notices change near a
 * point. [truncated] is true when the server cut the list at 500; an empty list with [truncated] false means none.
 */
@Serializable
internal data class NoticeEffectsDto(
    val features: List<NoticeEffectFeatureDto> = emptyList(),
    val truncated: Boolean = false,
)

@Serializable
internal data class NoticeEffectFeatureDto(
    val geometry: NoticeEffectGeometryDto? = null,
    val properties: NoticeEffectPropertiesDto = NoticeEffectPropertiesDto(),
)

/** A `Point` (`[lon, lat]`) or a `LineString` (`[[lon, lat], …]`); read in [NoticeEffects]. */
@Serializable
internal data class NoticeEffectGeometryDto(
    val type: String = "",
    val coordinates: kotlinx.serialization.json.JsonElement? = null,
)

/** A feature's facts. A value the notice does not give is null, never guessed (`timeGiven` is null on a pin). */
@Serializable
internal data class NoticeEffectPropertiesDto(
    val kind: String = "",
    val effect: String? = null,
    val stationId: kotlinx.serialization.json.JsonPrimitive? = null,
    val name: String? = null,
    val lineName: String? = null,
    val headsign: String? = null,
    val mode: String? = null,
    val timeGiven: Boolean? = null,
    val operatorName: String? = null,
    val header: String? = null,
    val quote: String? = null,
    val noticeDate: String? = null,
    val url: String? = null,
    val credit: String? = null,
    val timeZone: String? = null,
    val textHidden: Boolean = false,
    val readByAi: Boolean = true,
)

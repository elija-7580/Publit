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

@Serializable
internal data class DepartureAlertDto(
    val header: String? = null,
    val description: String? = null,
    val severity: String? = null,
    val effect: String? = null,
    val url: String? = null,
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
 * The reliability read of a journey (ReliabilityDto). Only its facts are read: the badge, and each transit leg's habit.
 * The server's chance is not read at all; a rider is never shown a chance or a percentage.
 */
@Serializable
internal data class ReliabilityDto(
    /** Reliable, UsuallyOk, Risky or NoData. */
    val badge: String = "",
    val legs: List<LegHabitDto> = emptyList(),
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
)

@Serializable
internal data class JourneyStatusLegDto(
    val tripStatusKnown: Boolean = false,
    val cancelled: Boolean = false,
    val estimatedDepartureUtc: String? = null,
    val estimatedArrivalUtc: String? = null,
    val delayMeasured: Boolean = true,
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
)

/** One agency's notices at a station (AgencyNoticesResponse, an item of `stations/{id}/notices`). Only the fields the app reads. */
@Serializable
internal data class AgencyNoticesDto(
    val operatorGlobalId: String = "",
    val operatorName: String = "",
    val items: List<AgencyNoticeItemDto> = emptyList(),
)

/** One notice of an agency (AgencyNoticeItemResponse). [ai] is set when an AI reading made it; it is shown with its badge. */
@Serializable
internal data class AgencyNoticeItemDto(
    val header: String? = null,
    val description: String? = null,
    val noticeUrl: String? = null,
    val ai: Boolean = false,
)

/** `StationIdAnswerResponse` (`GET stations/resolve`): what a station id names now. */
@Serializable
data class StationIdAnswerDto(
    val id: String = "",
    val status: String = "",
    val globalId: String? = null,
    val onestopId: String? = null,
)

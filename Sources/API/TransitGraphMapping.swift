// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// Reads TransitGraphAPI's answers (the map) and turns them into the app's models.
///
/// The app's models (`Itinerary`, `Leg`, `StopTime`, `GeocodeMatch`, `MapStop`, `RentalsResponse`) keep the shape Publit
/// read from its earlier router (MOTIS). Each answer is therefore built as the JSON those models already decode, and decoded with
/// `TransitousClient.makeDecoder()`. The models and their ~60 callers do not change.
///
/// Nothing is guessed. A place time with no zone keeps its zone empty (the screen says so); a leg or itinerary without
/// its times is left out and logged, never shown with invented ones.
enum TransitGraphMapping {
    // MARK: Wire shapes (TransitGraphAPI's JSON, camelCase; optional where the server may leave a field out)

    struct PlanPlaceWire: Decodable {
        let name: String?
        let lat: Double?
        let lon: Double?
        let stopId: String?
        let stationId: String?
        let stationGlobalId: String?
    }

    struct PlanAlertWire: Decodable {
        let header: String?
        let description: String?
        let effect: String?
        let noticeUrl: String?
    }

    struct PlanIntermediateWire: Decodable {
        let name: String?
        let lat: Double?
        let lon: Double?
        let arrivalUtc: Date?
        let departureUtc: Date?
    }

    struct PlanLegWire: Decodable {
        let mode: String
        let startTime: Date?
        let endTime: Date?
        let scheduledStartTime: Date?
        let scheduledEndTime: Date?
        let distanceMeters: Double?
        let isTransit: Bool?
        let from: PlanPlaceWire
        let to: PlanPlaceWire
        let routeShortName: String?
        let routeLongName: String?
        let tripShortName: String?
        let operatorGlobalId: String?
        let tripGtfsId: String?
        let realtimeState: Bool?
        let geometry: String?
        let alerts: [PlanAlertWire]?
        let isCancelled: Bool?
        let fromTimeZone: String?
        let toTimeZone: String?
        let intermediateStops: [PlanIntermediateWire]?
        /// Why the ride is cancelled, and `AiNotice` when an AI reading caused it or a reduction (with `aiacts=1`).
        var cancelReason: String? = nil
        var cancelSource: String? = nil
        var reduced: Bool? = nil
        var reducedSource: String? = nil
    }

    struct PlanItineraryWire: Decodable {
        let durationSeconds: Int
        let startTime: Date?
        let endTime: Date?
        let legs: [PlanLegWire]
    }

    struct DepartureWire: Decodable {
        let tripId: String?
        let routeName: String?
        let direction: String?
        let scheduledDepartureUtc: Date
        let estimatedDeparture: Date?
        let routeType: String?
        let isCancelled: Bool?
        /// False when the estimate is the schedule carried forward, not a measured delay.
        let delayMeasured: Bool?
        let alerts: [DepartureAlertWire]?
        /// How full the vehicle is when it is close, or usually is here at this hour; nil when nothing is known.
        var crowding: CrowdingWire? = nil
        /// Why the row is cancelled; `cancelSource` `AiNotice` when an AI reading made it.
        var cancelReason: String? = nil
        var cancelSource: String? = nil
        /// The run goes ahead but does not stop here.
        var skippedHere: Bool? = nil
        /// The AI readings that name this run's line or stop.
        var readNotices: [ReadNoticeWire]? = nil
    }

    /// One alert. `ai` is set when an AI reading of a notice made it: it is then a note with the AI badge and a link to `noticeUrl`.
    struct DepartureAlertWire: Decodable {
        let header: String?
        let description: String?
        var url: String? = nil
        var ai: Bool? = nil
        var noticeUrl: String? = nil
        var sourceName: String? = nil
        /// Where the alert applies (trip, stop, line, mode, agency, network); nil from an older server.
        var level: String? = nil
    }

    struct StationWire: Decodable {
        let id: Int
        let globalId: String?
        let name: String
        let latitude: Double
        let longitude: Double
        let primaryRouteType: String?
        /// `Stop`, `Station`, `Airport` … (the map's StationType); an airport is drawn as a plane.
        var stationType: String? = nil
    }

    struct PagedStationsWire: Decodable {
        let data: [StationWire]
    }

    /// `GET stations?format=geojson`: the stations of an area as TransitGraph's map page reads them, each with every kind
    /// of transport that stops there. `truncated` is set when the server's limit (5,000 stations) cut the list.
    struct StationsGeoJsonWire: Decodable {
        let features: [StationFeatureWire]
        let truncated: Bool

        private enum CodingKeys: String, CodingKey { case features, truncated }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            features = try c.decodeIfPresent([StationFeatureWire].self, forKey: .features) ?? []
            truncated = (try? c.decodeIfPresent(Bool.self, forKey: .truncated)) ?? false
        }
    }

    struct StationFeatureWire: Decodable {
        let geometry: PointWire?
        let properties: StationPropertiesWire?
    }

    /// A GeoJSON point: `[lon, lat]`.
    struct PointWire: Decodable {
        let coordinates: [Double]?
    }

    /// One station's properties in the GeoJSON answer (the map's `GetAllGeoJsonAsync`); only what the app reads. A field
    /// of an unexpected type is read as missing, never as a failed answer.
    struct StationPropertiesWire: Decodable {
        let id: Int?
        let globalId: String?
        let name: String
        let stationType: String?
        let primaryRouteType: String?
        /// Every route type at the station, ranked (train before bus); the primary one alone when the map has no set.
        let routeTypes: [String]

        private enum CodingKeys: String, CodingKey { case id, globalId, name, stationType, primaryRouteType, routeTypes }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try? c.decodeIfPresent(Int.self, forKey: .id)
            globalId = try? c.decodeIfPresent(String.self, forKey: .globalId)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            stationType = try? c.decodeIfPresent(String.self, forKey: .stationType)
            primaryRouteType = try? c.decodeIfPresent(String.self, forKey: .primaryRouteType)
            routeTypes = (try? c.decodeIfPresent([String].self, forKey: .routeTypes)) ?? []
        }
    }

    struct SearchWire: Decodable {
        let results: [SearchRowWire]
    }

    struct SearchRowWire: Decodable {
        let kind: String
        let title: String
        let area: String?
        let countryCode: String?
        let category: String?
        let lat: Double
        let lon: Double
        let station: SearchStationWire?
    }

    struct SearchStationWire: Decodable {
        let members: [SearchMemberWire]?
    }

    struct SearchMemberWire: Decodable {
        let id: Int?
        let globalId: String?
        let onestopId: String?
    }

    struct MobilityStationWire: Decodable {
        let stationId: String
        let name: String
        let latitude: Double
        let longitude: Double
        let availableVehicles: Int
        let formFactor: String?
        let providerName: String?
    }

    struct PagedMobilityWire: Decodable {
        let data: [MobilityStationWire]
    }

    /// One free bike or scooter (`mobility/vehicles`, the map's `MobilityVehicleResponse`).
    struct MobilityVehicleWire: Decodable {
        let vehicleId: String
        let latitude: Double?
        let longitude: Double?
        let formFactor: String?
    }

    /// One leg's state (`JourneyStatusLegResponse`). `…Source` is `AiNotice` when an AI reading caused it (the app sends `aiacts=1`).
    struct JourneyStatusLegWire: Decodable {
        let tripStatusKnown: Bool
        let cancelled: Bool
        let estimatedDepartureUtc: Date?
        let estimatedArrivalUtc: Date?
        var delayMeasured: Bool? = nil
        var skippedAtBoard: Bool? = nil
        var skippedAtAlight: Bool? = nil
        var cancelReason: String? = nil
        var cancelSource: String? = nil
        var reduced: Bool? = nil
        var reducedSource: String? = nil
        var skipSource: String? = nil
        /// TimetableOnly, Live, NotSeenRunning or LiveOnly.
        var liveState: String? = nil
        var liveAsOfUtc: Date? = nil
        var alerts: [DepartureAlertWire]? = nil
        var readNotices: [ReadNoticeWire]? = nil
        var generalWarnings: [GeneralWarningWire]? = nil
        var liveObservations: [LiveObservationWire]? = nil
        var crowding: CrowdingWire? = nil
    }

    struct JourneyStatusWire: Decodable {
        let legs: [JourneyStatusLegWire]
        var reliability: ReliabilityWire? = nil
    }

    /// A live vehicle of `realtime/vehicles` (the map's `VehicleResponse`).
    struct VehicleWire: Decodable {
        let vehicleId: String
        let feedId: String?
        let tripId: String?
        let routeShortName: String?
        let routeLongName: String?
        let routeType: String?
        let routeColor: String?
        let isRealtime: Bool?
        let realtimeExpired: Bool?
        let delaySeconds: Int?
        let latitude: Double
        let longitude: Double
        let heading: Double?
        /// How full the vehicle is now; nil when unknown.
        let crowding: CrowdingWire?
    }

    // MARK: Ride facts (crowding, AI readings, warnings, reliability)

    /// How full a vehicle is or usually is (`CrowdingResponse`). Kind Live or Usual; never a percentage.
    struct CrowdingWire: Decodable {
        let kind: String?
        let level: String?
        let sourceName: String?
        let asOfUtc: Date?
        let dayKind: String?
        let localHour: Int?
        let timeZone: String?
        let daysRecorded: Int?
        let daysWithLevel: Int?
        let lookbackDays: Int?
    }

    /// An AI reading of an agency notice (`ReadNoticeResponse`): always read by AI; `quotes` are the notice's own words, empty
    /// with `textHidden`. `noticeDate` is the notice's printed day (`yyyy-MM-dd`).
    struct ReadNoticeWire: Decodable {
        let operatorGlobalId: String?
        let operatorName: String?
        let officialName: String?
        let noticeDate: String?
        let effect: String?
        let header: String?
        let quotes: [String]?
        let url: String?
        let noticeUrl: String?
        let textHidden: Bool?
        /// Where the reading applies; nil from an older server.
        var level: String? = nil
        /// When it is in force: closed periods, and the ones the notice gives no end for. Instants as text, read leniently:
        /// one that does not read is left out, never guessed.
        var periods: [NoticePeriodWire]? = nil
        var openFrom: [NoticePeriodWire]? = nil
        /// The agency's zone the periods are read in.
        var timeZone: String? = nil
        /// The trips the notice adds, seen from the stop asked about.
        var trips: [NoticeTripWire]? = nil
    }

    struct NoticePeriodWire: Decodable {
        let startUtc: String?
        var endUtc: String? = nil
        var allDay: Bool? = nil
    }

    /// A trip a notice adds (`trips[]` of a read notice). `hereTimeGiven` false: the notice gives no time at this stop.
    struct NoticeTripWire: Decodable {
        let lineName: String?
        var headsign: String? = nil
        var mode: String? = nil
        var hereStopName: String? = nil
        var hereDepartureUtc: String? = nil
        var hereTimeGiven: Bool? = nil
        var timeZone: String? = nil
        var moreDays: Int? = nil
    }

    /// A general event near a leg's station or a point (`PlanGeneralWarningDto`): a warning only. `category` is Road, Rail,
    /// Weather, Airport, Port or Other.
    struct GeneralWarningWire: Decodable {
        let ai: Bool?
        let noticeUrl: String?
        let sentence: String?
        let header: String?
        var category: String? = nil
    }

    /// Our own live-data observation at a leg's station (`PlanLiveObservationDto`).
    struct LiveObservationWire: Decodable {
        let sentenceEn: String?
        let source: String?
    }

    /// The reliability read of a journey (`ReliabilityDto`); the journey chance fields are not read.
    struct ReliabilityWire: Decodable {
        let badge: String?
        let actionable: Bool?
        let leaveEarlierSeconds: Int?
        let firstLegHeadwayMinutes: Int?
        let legs: [LegHabitWire]?
        let reasons: [ReasonWire]?
        let transfers: [TransferWire]?
    }

    struct LegHabitWire: Decodable {
        let legIndex: Int
        let routeShortName: String?
        let operatorName: String?
        let operatorUnnamed: Bool?
        let state: String?
        let notRunOneIn: Int?
        let cancelledOneIn: Int?
        let delay: String?
        let minutesLow: Int?
        let minutesHigh: Int?
        let observations: Int?
        let delayBasis: String?
        let notable: Bool?
        let basis: String?
    }

    struct ReasonWire: Decodable {
        let kind: String?
        let legIndex: Int?
        let routeShortName: String?
        let operatorName: String?
        let operatorUnnamed: Bool?
        let stopName: String?
        let percent: Int?
        let minutes: Int?
        let basis: String?
    }

    /// One change (`TransferReadDto`); its leg indices count the requested legs.
    struct TransferWire: Decodable {
        let fromLegIndex: Int
        let toLegIndex: Int
        let stopName: String?
        let inboundRoute: String?
        let outboundRoute: String?
        let inboundOperator: String?
        let outboundOperator: String?
        let state: String?
        let atLeastPercent: Int?
        let risky: Bool?
        let basis: String?
        let headwayMinutes: Int?
        let inboundLateMinutes: Int?
        let inboundLateCount: Int?
        let inboundTotal: Int?
        let outboundEarlyCount: Int?
        let outboundTotal: Int?
    }

    /// The plan answer with `aiacts=1`: the itineraries and the AI readings that acted on them.
    struct PlanWithNoticesWire: Decodable {
        let itineraries: [PlanItineraryWire]
        let aiActedNotices: [ReadNoticeWire]?
    }

    // MARK: Problems

    /// The message a screen shows for a failed call. Never a substitute answer; the caller shows it and offers a retry.
    /// The routing codes have the map's own sentences (the same as the Android app's); every other answer follows
    /// `ApiMessages` (a known code's sentence, else the server's human title, else the generic sentence; no connection is
    /// `NETWORK_UNREACHABLE`'s sentence).
    static func error(for problem: ApiProblem) -> APIError {
        switch problem.code ?? "" {
        case "ROUTING_NOT_AVAILABLE_HERE":
            return APIError(message: L10n.t("Not covered here yet: routing is not available for this place."), code: problem.code)
        case "ROUTING_REGION_NOT_DEPLOYED":
            return APIError(message: L10n.t("Routing for this region is not available yet."), code: problem.code)
        case "ROUTING_REGION_UNAVAILABLE":
            return APIError(message: L10n.t("Routing for this region is unavailable right now. Try again."), code: problem.code)
        case "PLAN_OUTSIDE_TIMETABLE":
            return APIError(message: L10n.t("That date is outside the timetable we have."), code: problem.code)
        default:
            return APIError(message: ApiMessages.text(code: problem.code, fallback: problem.title), code: problem.code)
        }
    }

    // MARK: Plan

    /// The plan answer as the app's `Itinerary` list. With `aiacts=1` it is `{ itineraries, aiActedNotices }`; an older server
    /// answers the bare array. The acting AI readings are put on the rides of their own agency.
    static func itineraries(_ data: Data, decoder: JSONDecoder) throws -> [Itinerary] {
        let wire: [PlanItineraryWire]
        let acted: [ReadNoticeWire]
        if let object = try? decoder.decode(PlanWithNoticesWire.self, from: data) {
            wire = object.itineraries
            acted = object.aiActedNotices ?? []
        } else {
            wire = try decodeWire([PlanItineraryWire].self, data, decoder: decoder)
            acted = []
        }
        return try wire.compactMap { (item: PlanItineraryWire) throws -> Itinerary? in
            guard let built = planObject(item) else {
                HangLog.shared.note("plan: an itinerary without its times was left out")
                return nil
            }
            var itinerary = try decodeModel(Itinerary.self, built, decoder: decoder)
            // One model leg per wire leg (`planObject` refuses the itinerary otherwise).
            for (i, leg) in item.legs.enumerated() where i < itinerary.legs.count {
                let facts = planFacts(leg)
                itinerary.legs[i].facts = facts.isEmpty ? nil : facts
            }
            return withActedNotices(itinerary, acted: acted)
        }
    }

    /// A planned leg's cancellation and reduction, and whether an AI reading caused them.
    private static func planFacts(_ leg: PlanLegWire) -> LegFacts {
        let transit = leg.isTransit ?? ModeStyle.isTransit(leg.mode)
        let cancelled = transit && leg.isCancelled == true
        let reduced = transit && leg.reduced == true
        return LegFacts(cancelReason: cancelled ? nonEmpty(leg.cancelReason) : nil,
                        cancelByAi: cancelled && leg.cancelSource == aiSource,
                        reduced: reduced,
                        reducedByAi: reduced && leg.reducedSource == aiSource)
    }

    private static func planObject(_ item: PlanItineraryWire) -> [String: Any]? {
        var legs: [[String: Any]] = []
        var transit = 0
        var starts: [Date] = []
        var ends: [Date] = []
        var key: [String] = []
        for leg in item.legs {
            guard let parts = legParts(leg) else { return nil }
            legs.append(parts.object)
            if parts.isTransit { transit += 1 }
            starts.append(parts.start)
            ends.append(parts.end)
            key.append("\(leg.mode):\(leg.tripGtfsId ?? ""):\(iso(parts.start))")
        }
        guard let start = item.startTime ?? starts.first, let end = item.endTime ?? ends.last else { return nil }
        return [
            // The map sends no itinerary id. This one names the legs it is made of, so the same route gets the same id.
            "id": key.joined(separator: "|"),
            "duration": item.durationSeconds,
            "startTime": iso(start),
            "endTime": iso(end),
            "transfers": max(0, transit - 1),
            "legs": legs,
        ]
    }

    private struct LegParts {
        let object: [String: Any]
        let start: Date
        let end: Date
        let isTransit: Bool
    }

    private static func legParts(_ leg: PlanLegWire) -> LegParts? {
        guard let start = leg.startTime, let end = leg.endTime,
              let from = placeObject(leg.from, time: start, departure: true, zone: leg.fromTimeZone),
              let to = placeObject(leg.to, time: end, departure: false, zone: leg.toTimeZone) else { return nil }
        // Encoded at precision 5, as the map's parser writes every leg (`HakReRanker`).
        let geometry: [String: Any] = ["points": leg.geometry ?? "", "precision": 5, "length": 0]
        // A leg the map sends without its schedule runs as scheduled: no delay is invented for it.
        var object: [String: Any] = [
            "mode": leg.mode,
            "from": from,
            "to": to,
            "duration": max(0, Int(end.timeIntervalSince(start))),
            "startTime": iso(start),
            "endTime": iso(end),
            "scheduledStartTime": iso(leg.scheduledStartTime ?? start),
            "scheduledEndTime": iso(leg.scheduledEndTime ?? end),
            "realTime": leg.realtimeState ?? false,
            "cancelled": leg.isCancelled ?? false,
            "legGeometry": geometry,
            "intermediateStops": (leg.intermediateStops ?? []).compactMap(intermediateObject),
            "alerts": (leg.alerts ?? []).compactMap(alertObject),
        ]
        if let distance = leg.distanceMeters { object["distance"] = distance }
        if let name = leg.routeShortName { object["routeShortName"] = name }
        if let name = leg.routeLongName { object["routeLongName"] = name }
        if let number = leg.tripShortName { object["tripShortName"] = number }
        if let trip = leg.tripGtfsId { object["tripId"] = trip }
        if let operatorId = leg.operatorGlobalId { object["operatorGlobalId"] = operatorId }
        let transit = leg.isTransit ?? ModeStyle.isTransit(leg.mode)
        return LegParts(object: object, start: start, end: end, isTransit: transit)
    }

    private static func placeObject(_ place: PlanPlaceWire, time: Date, departure: Bool, zone: String?) -> [String: Any]? {
        guard let name = place.name, let lat = place.lat, let lon = place.lon else { return nil }
        var object: [String: Any] = ["name": name, "lat": lat, "lon": lon]
        if let stop = place.stopId { object["stopId"] = stop }
        if let station = place.stationGlobalId ?? place.stationId { object["parentId"] = station }
        if let globalId = place.stationGlobalId { object["globalId"] = globalId }
        if let zone { object["tz"] = zone }
        object[departure ? "departure" : "arrival"] = iso(time)
        return object
    }

    private static func intermediateObject(_ stop: PlanIntermediateWire) -> [String: Any]? {
        guard let name = stop.name, let lat = stop.lat, let lon = stop.lon else { return nil }
        var object: [String: Any] = ["name": name, "lat": lat, "lon": lon]
        if let arrival = stop.arrivalUtc { object["arrival"] = iso(arrival) }
        if let departure = stop.departureUtc { object["departure"] = iso(departure) }
        return object
    }

    private static func alertObject(_ alert: PlanAlertWire) -> [String: Any]? {
        guard alert.header != nil || alert.description != nil else { return nil }
        var object: [String: Any] = ["headerText": alert.header ?? "", "descriptionText": alert.description ?? ""]
        if let url = alert.noticeUrl { object["url"] = url }
        if let effect = alert.effect { object["effect"] = effect }
        return object
    }

    // MARK: Boards

    /// A station's board as the app's `StopTimesResponse`. `zone` is the board's `X-Board-TimeZone`: every time on it is
    /// read in that zone. Rows with no zone are refused, never shown in a guessed one.
    static func board(_ rows: [DepartureWire], station: StationWire, zone: String?, decoder: JSONDecoder) throws -> StopTimesResponse {
        if !rows.isEmpty, zone == nil {
            throw APIError(message: ApiMessages.text(code: "STOP_TIME_ZONE_UNKNOWN", fallback: nil), code: "STOP_TIME_ZONE_UNKNOWN")
        }
        let stationPlace = placeFor(station, zone: zone)
        var stopTimes: [[String: Any]] = []
        for row in rows {
            let estimated = row.estimatedDeparture
            var place = stationPlace
            place["departure"] = iso(estimated ?? row.scheduledDepartureUtc)
            place["scheduledDeparture"] = iso(row.scheduledDepartureUtc)
            // The operator's own alerts; one an AI reading made is a note in the row's facts, with its badge.
            let alerts = (row.alerts ?? []).filter { $0.ai != true }.compactMap { alert -> [String: Any]? in
                guard alert.header != nil || alert.description != nil else { return nil }
                return ["headerText": alert.header ?? "", "descriptionText": alert.description ?? ""]
            }
            if !alerts.isEmpty { place["alerts"] = alerts }
            var object: [String: Any] = [
                "place": place,
                "mode": mode(forRouteType: row.routeType),
                // An estimate that only carries the schedule forward is not live.
                "realTime": estimated != nil && row.delayMeasured != false,
                "headsign": row.direction ?? "",
                "tripId": row.tripId ?? "",
                "cancelled": row.isCancelled ?? false,
                "tripCancelled": row.isCancelled ?? false,
            ]
            if let name = row.routeName { object["routeShortName"] = name }
            stopTimes.append(object)
        }
        let object: [String: Any] = ["stopTimes": stopTimes, "place": stationPlace]
        var response = try decodeModel(StopTimesResponse.self, object, decoder: decoder)
        // One stop time per row, in order.
        for (i, row) in rows.enumerated() where i < response.stopTimes.count {
            response.stopTimes[i].crowding = crowding(row.crowding)
            let facts = boardFacts(row)
            response.stopTimes[i].facts = facts.isEmpty ? nil : facts
        }
        return response
    }

    /// A board row's cancellation or skip here (AI-made ones marked) and the AI notes that name it.
    static func boardFacts(_ row: DepartureWire) -> LegFacts {
        let cancelled = row.isCancelled ?? false
        let skipped = row.skippedHere ?? false
        return LegFacts(cancelReason: cancelled ? nonEmpty(row.cancelReason) : nil,
                        cancelByAi: (cancelled || skipped) && row.cancelSource == aiSource,
                        skippedAtBoard: skipped,
                        skipByAi: skipped && row.cancelSource == aiSource,
                        notes: notes(aiAlerts: (row.alerts ?? []).filter { $0.ai == true }, readings: row.readNotices ?? []))
    }

    /// A station as a `Place` (the board's place, and the stop of each row).
    static func placeFor(_ station: StationWire, zone: String?) -> [String: Any] {
        var place: [String: Any] = ["name": station.name, "lat": station.latitude, "lon": station.longitude, "stopId": String(station.id)]
        if let globalId = station.globalId { place["globalId"] = globalId }
        if let zone { place["tz"] = zone }
        return place
    }

    /// Our route type names as the MOTIS modes the app's styles read. An unknown type is shown as its own name, never
    /// as another mode.
    static func mode(forRouteType raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "BUS" }
        switch raw.lowercased() {
        case "tram", "streetcar", "lighttrail", "light_rail": return "TRAM"
        case "subway", "metro": return "SUBWAY"
        case "train", "rail", "railway": return "RAIL"
        case "bus", "coach": return "BUS"
        case "trolleybus", "trolley": return "TROLLEYBUS"
        case "ferry": return "FERRY"
        case "airplane", "air", "airport": return "AIRPLANE"
        case "cablecar", "cable_car": return "CABLE_CAR"
        case "gondola": return "GONDOLA"
        case "funicular": return "FUNICULAR"
        default: return raw.uppercased()
        }
    }

    // MARK: Stops, search, rentals

    /// Stations inside a map rectangle as the app's `MapStop`s, keyed by the station's integer id (what its board is read
    /// by). The GlobalId rides along when the station has one; a station without one is kept.
    static func mapStops(_ stations: [StationWire]) -> [MapStop] {
        stations.map { station in
            MapStop(name: station.name, stopId: String(station.id), parentId: nil,
                    lat: station.latitude, lon: station.longitude, importance: nil,
                    modes: station.primaryRouteType.map { [mode(forRouteType: $0)] },
                    globalId: station.globalId,
                    routeTypes: station.primaryRouteType.map { [$0] },
                    isAirport: station.stationType?.caseInsensitiveCompare("Airport") == .orderedSame)
        }
    }

    /// The GeoJSON station list (`stations?format=geojson`) as the station map's stops: keyed by the integer id (what a
    /// board is read by), with every route type at the station (its symbols, `MapPalette.stopFamilies`), the modes the
    /// mode chips filter by, and the airport mark. A station without an id, a name or a position is left out.
    static func mapStops(geoJson: StationsGeoJsonWire) -> [MapStop] {
        geoJson.features.compactMap { feature -> MapStop? in
            guard let p = feature.properties, let id = p.id, !p.name.isEmpty,
                  let point = feature.geometry?.coordinates, point.count >= 2 else { return nil }
            let lat = point[1], lon = point[0]
            guard LatLon(lat: lat, lon: lon).isValidCoordinate else { return nil }
            var types = p.routeTypes.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            if types.isEmpty, let primary = p.primaryRouteType, !primary.isEmpty { types = [primary] }
            var modes: [String] = []
            for t in types where !modes.contains(mode(forRouteType: t)) { modes.append(mode(forRouteType: t)) }
            return MapStop(name: p.name, stopId: String(id), parentId: nil, lat: lat, lon: lon, importance: nil,
                           modes: modes.isEmpty ? nil : modes, globalId: p.globalId,
                           routeTypes: types.isEmpty ? nil : types,
                           isAirport: p.stationType?.caseInsensitiveCompare("Airport") == .orderedSame)
        }
    }

    // MARK: A live vehicle's trip

    struct VehicleTripWire: Decodable {
        let found: Bool
        /// Why `found` is false: `NoTrip`, `TripNotInTimetable` or `LiveOnly`.
        let reason: String?
        let routeType: String?
        let routeShortName: String?
        let routeLongName: String?
        let hasRealtime: Bool?
        let cancelled: Bool?
        /// The trip's own zone, for a stop that names none.
        let timeZone: String?
        let stops: [VehicleStopWire]
        /// How full the vehicle is now; nil when unknown.
        var crowding: CrowdingWire? = nil
        /// False when the service day was assumed (the live data gave no date).
        var serviceDateCertain: Bool? = nil
        /// The source published no calendar: the run may be listed on a day it does not run.
        var serviceDaysUnconfirmed: Bool? = nil
        /// The live data is too old: every stop reads from the timetable.
        var realtimeExpired: Bool? = nil
        var cancelReason: String? = nil
        var cancelSource: String? = nil
        var reduced: Bool? = nil
        var reducedSource: String? = nil
        /// False until the server's first alert snapshot: empty `alerts` then mean "not loaded yet", not "none".
        var alertsLoaded: Bool? = nil
        var alerts: [DepartureAlertWire]? = nil
        var readNotices: [ReadNoticeWire]? = nil
    }

    struct VehicleStopWire: Decodable {
        let stationId: Int?
        let name: String
        let scheduledArrivalUtc: Date
        let scheduledDepartureUtc: Date
        let timeZone: String?
        let estimatedArrivalUtc: Date?
        let delaySeconds: Int?
        /// A stop the vehicle does not call at on this run; it is left out of the ride and said in its facts.
        let skipped: Bool?
        /// The timetable marks this time as approximate: shown with "~".
        var scheduleIsApproximate: Bool? = nil
        /// `AiNotice` when an AI reading made the skip.
        var skipSource: String? = nil
    }

    /// The integer station ids a vehicle's trip names, in order (their coordinates are read per station). A trip the map
    /// did not find names none. A stop with no station cannot be placed: the trip is refused, never shown without it.
    static func vehicleTripStationIds(_ data: Data, decoder: JSONDecoder, ride: Bool = false) throws -> [Int] {
        let trip = try decodeWire(VehicleTripWire.self, data, decoder: decoder)
        guard trip.found else { return [] }
        var ids: [Int] = []
        for stop in trip.stops where stop.skipped != true {
            guard let id = stop.stationId else { throw APIError(message: notFoundMessage(reason: nil, ride: ride)) }
            if !ids.contains(id) { ids.append(id) }
        }
        return ids
    }

    /// A live vehicle's trip, or a planned ride's trip (`ride`), as one transit leg from its first stop to its last. Times are
    /// the schedule with the stop's delay, or the map's estimate where it gives one; `realTime` says whether a live source was used.
    static func vehicleTrip(_ data: Data, id: String, stations: [Int: StationWire], decoder: JSONDecoder, ride: Bool = false) throws -> Itinerary {
        let trip = try decodeWire(VehicleTripWire.self, data, decoder: decoder)
        let stops = trip.stops.filter { $0.skipped != true }
        guard trip.found, stops.count >= 2 else {
            throw APIError(message: notFoundMessage(reason: trip.reason, ride: ride))
        }
        var places: [(place: [String: Any], arrival: Date, departure: Date, scheduledArrival: Date, scheduledDeparture: Date)] = []
        for stop in stops {
            guard let stationId = stop.stationId, let station = stations[stationId] else {
                throw APIError(message: notFoundMessage(reason: nil, ride: ride))
            }
            // Live data that is too old is not used: every stop reads from the timetable (the facts say so).
            let expired = trip.realtimeExpired == true
            let delay = expired ? 0 : TimeInterval(stop.delaySeconds ?? 0)
            var place: [String: Any] = ["name": stop.name, "lat": station.latitude, "lon": station.longitude, "stopId": String(stationId)]
            if let globalId = station.globalId { place["globalId"] = globalId }
            if let zone = stop.timeZone ?? trip.timeZone { place["tz"] = zone }
            if stop.scheduleIsApproximate == true { place["approximate"] = true }
            let departure = stop.scheduledDepartureUtc.addingTimeInterval(delay)
            let arrival = (expired ? nil : stop.estimatedArrivalUtc) ?? stop.scheduledArrivalUtc.addingTimeInterval(delay)
            places.append((place, arrival, departure, stop.scheduledArrivalUtc, stop.scheduledDepartureUtc))
        }
        guard let first = places.first, let last = places.last else {
            throw APIError(message: notFoundMessage(reason: nil, ride: ride))
        }
        var from = first.place
        from["departure"] = iso(first.departure)
        var to = last.place
        to["arrival"] = iso(last.arrival)
        let intermediate: [[String: Any]] = places.dropFirst().dropLast().map { stop in
            var place = stop.place
            place["arrival"] = iso(stop.arrival)
            place["departure"] = iso(stop.departure)
            return place
        }
        let start = first.departure
        let end = last.arrival
        var leg: [String: Any] = [
            "mode": mode(forRouteType: trip.routeType),
            "from": from,
            "to": to,
            "intermediateStops": intermediate,
            "duration": max(0, Int(end.timeIntervalSince(start))),
            "startTime": iso(start),
            "endTime": iso(end),
            "scheduledStartTime": iso(first.scheduledDeparture),
            "scheduledEndTime": iso(last.scheduledArrival),
            "realTime": (trip.hasRealtime ?? false) && trip.realtimeExpired != true,
            "cancelled": trip.cancelled ?? false,
            "tripId": id,
            // The map sends the vehicle's stops, not its shape: no line is drawn for it.
            "legGeometry": ["points": "", "precision": 5, "length": 0] as [String: Any],
            // The operator's own alerts; an AI-made one is a note in the facts, with its badge.
            "alerts": (trip.alerts ?? []).filter { $0.ai != true }.compactMap(departureAlertObject),
        ]
        if let name = trip.routeShortName { leg["routeShortName"] = name }
        if let name = trip.routeLongName { leg["routeLongName"] = name }
        let object: [String: Any] = [
            "id": id,
            "duration": Int(end.timeIntervalSince(start)),
            "startTime": iso(start),
            "endTime": iso(end),
            "transfers": 0,
            "legs": [leg],
        ]
        var itinerary = try decodeModel(Itinerary.self, object, decoder: decoder)
        itinerary.legs[0].crowding = crowding(trip.crowding)
        let facts = vehicleTripFacts(trip, stations: stations)
        itinerary.legs[0].facts = facts.isEmpty ? nil : facts
        return itinerary
    }

    /// The state of a vehicle's trip: cancelled, reduced, its skipped stops, an assumed date, old live data and its notes.
    static func vehicleTripFacts(_ trip: VehicleTripWire, stations: [Int: StationWire]) -> LegFacts {
        func name(_ stop: VehicleStopWire) -> String {
            (stop.stationId.flatMap { stations[$0]?.name } ?? stop.name).trimmingCharacters(in: .whitespaces)
        }
        let skipped = trip.stops.filter { $0.skipped == true }
        let cancelled = trip.cancelled ?? false
        let reduced = trip.reduced ?? false
        return LegFacts(
            cancelReason: cancelled ? nonEmpty(trip.cancelReason) : nil,
            cancelByAi: cancelled && trip.cancelSource == aiSource,
            reduced: reduced,
            reducedByAi: reduced && trip.reducedSource == aiSource,
            dateAssumed: trip.serviceDateCertain == false,
            daysUnconfirmed: trip.serviceDaysUnconfirmed ?? false,
            realtimeExpired: trip.realtimeExpired ?? false,
            skippedStops: skipped.filter { $0.skipSource != aiSource }.map(name).filter { !$0.isEmpty },
            skippedStopsByAi: skipped.filter { $0.skipSource == aiSource }.map(name).filter { !$0.isEmpty },
            alertsNotLoaded: trip.alertsLoaded == false,
            notes: notes(aiAlerts: (trip.alerts ?? []).filter { $0.ai == true }, readings: trip.readNotices ?? []))
    }

    /// What a trip that has no stops to show says (the Android app's words). A trip whose timetable changed is told to
    /// plan it again.
    static func notFoundMessage(reason: String?, ride: Bool) -> String {
        if reason == "TripNotInTimetable" { return L10n.t("The timetable changed. Plan this trip again.") }
        if ride { return L10n.t("This ride's stops are not available right now.") }
        return L10n.t("This vehicle's trip is not available right now.")
    }

    /// The live vehicles of `realtime/vehicles` as the app's `LiveVehicle`s. A vehicle keeps its feed and vehicle ids, so its
    /// trip opens through `TransitousClient.vehicleTripId`. A vehicle the map gave no position for is left out. Aircraft are
    /// kept, as TransitGraph's map page draws them (a smaller dot, 09.12.2026). Each keeps the server's route type and line
    /// number, which its dot's colour and label read (`MapPalette`). Its next stop is not in the list answer, so it is empty.
    static func liveVehicles(_ data: Data, decoder: JSONDecoder) throws -> [LiveVehicle] {
        let wire = try decodeWire([VehicleWire].self, data, decoder: decoder)
        return wire.compactMap { vehicle -> LiveVehicle? in
            let coordinate = LatLon(lat: vehicle.latitude, lon: vehicle.longitude)
            guard coordinate.isValidCoordinate else { return nil }
            let modeName = TransitGraphMapping.mode(forRouteType: vehicle.routeType)
            let line = TransitLabels.clean(vehicle.routeShortName)
            let name = line ?? TransitLabels.clean(vehicle.routeLongName) ?? ModeStyle.label(modeName)
            let delay = Int((Double(vehicle.delaySeconds ?? 0) / 60).rounded())
            let routeType = vehicle.routeType.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            return LiveVehicle(
                id: "\(vehicle.feedId ?? ""):\(vehicle.vehicleId)", name: name, mode: modeName,
                // The colour of its dot (`LiveVehicle.swatch`), never the feed's route colour (09.12.2026).
                colorHex: MapPalette.vehicle(routeType ?? MapPalette.routeType(ofMode: modeName)).fill,
                coordinate: coordinate, heading: vehicle.heading, nextStop: "",
                delayMinutes: delay,
                realTime: (vehicle.isRealtime ?? false) && !(vehicle.realtimeExpired ?? false),
                compact: false, dotSize: LiveMap.dotSize(.detail),
                feedId: vehicle.feedId, vehicleId: vehicle.vehicleId,
                routeType: routeType,
                lineNumber: line,
                crowding: crowding(vehicle.crowding))
        }
    }

    /// The search answer as the app's `GeocodeMatch` list (search rows: stations, settlements, addresses, places).
    static func geocodes(_ search: SearchWire, decoder: JSONDecoder) throws -> [GeocodeMatch] {
        try search.results.map { row in
            let type = row.kind == "station" ? "STOP" : (row.kind == "address" ? "ADDRESS" : "PLACE")
            let member = row.station?.members?.first
            // A station row's id is the integer id its board is read by; a row with no member keeps a place key.
            let id = member?.id.map(String.init) ?? "\(row.kind)|\(row.lat),\(row.lon)|\(row.title)"
            var object: [String: Any] = [
                "type": type,
                "name": row.title,
                "id": id,
                "lat": row.lat,
                "lon": row.lon,
                "areas": [] as [[String: Any]],
            ]
            if let area = row.area {
                let areaObject: [String: Any] = ["name": area, "default": true]
                object["areas"] = [areaObject]
            }
            if let country = row.countryCode { object["country"] = country }
            if let category = row.category { object["category"] = category }
            if let globalId = member?.globalId { object["globalId"] = globalId }
            // What a search pick sends back (`SearchPick`): the row's own kind and a station's stop ids, busiest first.
            object["searchKind"] = row.kind
            let onestopIds = (row.station?.members ?? []).compactMap(\.onestopId).filter { !$0.isEmpty }
            if !onestopIds.isEmpty { object["onestopIds"] = onestopIds }
            return try decodeModel(GeocodeMatch.self, object, decoder: decoder)
        }
    }

    /// Shared mobility stations and free vehicles as the app's `RentalsResponse`. A free vehicle's answer names no
    /// provider, so its provider group is empty.
    static func rentals(_ stations: [MobilityStationWire], vehicles: [MobilityVehicleWire] = [], decoder: JSONDecoder) throws -> RentalsResponse {
        let providers = Array(Set(stations.compactMap(\.providerName))).sorted()
        let object: [String: Any] = [
            "providerGroups": providers.map { ["id": $0, "name": $0] },
            "stations": stations.map { station -> [String: Any] in
                var object: [String: Any] = [
                    "id": station.stationId,
                    "providerGroupId": station.providerName ?? "",
                    "name": station.name,
                    "lat": station.latitude,
                    "lon": station.longitude,
                    "numVehiclesAvailable": station.availableVehicles,
                ]
                if let form = station.formFactor { object["formFactors"] = [form] }
                return object
            },
            // A free vehicle the map gave no position for cannot be drawn: it is left out.
            "vehicles": vehicles.compactMap { vehicle -> [String: Any]? in
                guard let lat = vehicle.latitude, let lon = vehicle.longitude else { return nil }
                var object: [String: Any] = [
                    "id": vehicle.vehicleId,
                    "providerGroupId": "",
                    "lat": lat,
                    "lon": lon,
                ]
                if let form = vehicle.formFactor { object["formFactor"] = form }
                return object
            },
        ]
        return try decodeModel(RentalsResponse.self, object, decoder: decoder)
    }

    // MARK: Live status

    /// Applies the map's per-leg status to a saved route's transit legs, matched by position (the answer lists the legs
    /// asked for, in their order). A leg the map could not check keeps its times.
    static func applyStatus(_ data: Data, to itinerary: Itinerary, asked: [Int], decoder: JSONDecoder) throws -> Itinerary {
        let status = try decodeWire(JourneyStatusWire.self, data, decoder: decoder)
        var legs = itinerary.legs
        for (position, legIndex) in asked.enumerated() where position < status.legs.count && legIndex < legs.count {
            let answer = status.legs[position]
            // The facts are read for every asked leg: a leg the map knows nothing about has none, which clears old ones.
            let facts = legFacts(answer)
            legs[legIndex].facts = facts.isEmpty ? nil : facts
            legs[legIndex].crowding = crowding(answer.crowding)
            legs[legIndex].alerts = withAlerts(legs[legIndex].alerts, answer.alerts ?? [])
            guard answer.tripStatusKnown else { continue }
            legs[legIndex].cancelled = answer.cancelled
            if let departure = answer.estimatedDepartureUtc {
                legs[legIndex].startTime = departure
                legs[legIndex].realTime = true
            }
            if let arrival = answer.estimatedArrivalUtc { legs[legIndex].endTime = arrival }
        }
        var updated = itinerary
        updated.legs = legs
        updated.reliability = status.reliability.map { delayFacts($0, asked: asked) }
        return updated
    }

    // MARK: Ride facts

    /// The `…Source` value of a state an AI reading of a notice caused.
    static let aiSource = "AiNotice"

    private static func nonEmpty(_ text: String?) -> String? {
        guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    /// The map's crowding, or nil when it gave none or gave it without a kind or level (nothing is then known).
    static func crowding(_ wire: CrowdingWire?) -> MapCrowding? {
        guard let c = wire, let kind = nonEmpty(c.kind), let level = nonEmpty(c.level) else { return nil }
        return MapCrowding(kind: kind, level: level, sourceName: c.sourceName ?? "", asOf: c.asOfUtc, dayKind: c.dayKind,
                           localHour: c.localHour, timeZone: c.timeZone, daysRecorded: c.daysRecorded,
                           daysWithLevel: c.daysWithLevel, lookbackDays: c.lookbackDays)
    }

    private static func departureAlertObject(_ alert: DepartureAlertWire) -> [String: Any]? {
        guard alert.header != nil || alert.description != nil else { return nil }
        var object: [String: Any] = ["headerText": alert.header ?? "", "descriptionText": alert.description ?? ""]
        if let url = alert.noticeUrl ?? alert.url { object["url"] = url }
        return object
    }

    /// `existing` alerts with the answer's own (not AI-made) alerts added, each once.
    private static func withAlerts(_ existing: [Alert]?, _ answer: [DepartureAlertWire]) -> [Alert]? {
        let added = answer.filter { $0.ai != true }.compactMap { a -> Alert? in
            guard a.header != nil || a.description != nil else { return nil }
            return Alert(headerText: a.header ?? "", descriptionText: a.description ?? "", url: a.noticeUrl ?? a.url)
        }
        guard !added.isEmpty else { return existing }
        var seen = Set<String>()
        return ((existing ?? []) + added).filter { seen.insert($0.headerText + "\u{1F}" + $0.descriptionText).inserted }
    }

    /// What is said about a ride besides its times, as notes: the alerts an AI reading made (the others are the leg's alerts),
    /// the AI readings of agency notices (quoted, never reworded), general warnings and our own live observations. Notes with
    /// no words are left out.
    static func notes(aiAlerts: [DepartureAlertWire], readings: [ReadNoticeWire], warnings: [GeneralWarningWire] = [],
                      observations: [LiveObservationWire] = []) -> [RideNote] {
        var notes: [RideNote] = []
        for a in aiAlerts {
            let title = nonEmpty(a.header)
            let text = nonEmpty(a.description)
            guard let shown = title ?? text else { continue }
            notes.append(RideNote(kind: RideNote.alert, title: shown, text: title == nil ? "" : (text ?? ""), ai: true,
                                  url: RideWords.safeLink(a.noticeUrl ?? a.url)?.absoluteString, source: nonEmpty(a.sourceName),
                                  level: nonEmpty(a.level)))
        }
        for r in readings { notes.append(readingNote(r)) }
        for w in warnings {
            if let note = warningNote(w) { notes.append(note) }
        }
        for o in observations {
            guard let sentence = nonEmpty(o.sentenceEn) else { continue }
            notes.append(RideNote(kind: RideNote.observation, title: sentence, source: nonEmpty(o.source)))
        }
        var seen = Set<String>()
        return notes.filter { seen.insert([$0.kind, $0.title, $0.text].joined(separator: "\u{1F}")).inserted }
    }

    /// One AI reading of an agency's notice as a note: its header or effect, its quoted words (none with the text hidden), its
    /// agency and printed day, where it applies, when it is in force and the trips it adds. Always read by AI.
    static func readingNote(_ r: ReadNoticeWire) -> RideNote {
        let hidden = r.textHidden ?? false
        let header = hidden ? nil : nonEmpty(r.header)
        let quotes = hidden ? [] : (r.quotes ?? []).compactMap { nonEmpty($0) }
        let periods = (r.periods ?? []).compactMap { noticePeriod($0, open: false) }
            + (r.openFrom ?? []).compactMap { noticePeriod($0, open: true) }
        let trips = (r.trips ?? []).compactMap(noticeTrip)
        return RideNote(kind: RideNote.reading, title: header ?? RideWords.noticeEffect(r.effect),
                        text: quotes.map { "\u{201C}\($0)\u{201D}" }.joined(separator: "\n"), ai: true,
                        url: RideWords.safeLink(r.noticeUrl ?? r.url)?.absoluteString,
                        source: nonEmpty(r.operatorName) ?? nonEmpty(r.officialName), date: nonEmpty(r.noticeDate),
                        level: nonEmpty(r.level), operatorGlobalId: nonEmpty(r.operatorGlobalId),
                        periods: periods.isEmpty ? nil : periods, timeZone: nonEmpty(r.timeZone),
                        trips: trips.isEmpty ? nil : trips)
    }

    /// A general event as a warning note: its header (or the server's sentence) and the sentence; its kind of event as the
    /// source. Nil when it has no words.
    static func warningNote(_ w: GeneralWarningWire) -> RideNote? {
        let header = nonEmpty(w.header)
        let sentence = nonEmpty(w.sentence)
        guard let shown = header ?? sentence else { return nil }
        return RideNote(kind: RideNote.warning, title: shown, text: header == nil ? "" : (sentence ?? ""), ai: w.ai ?? false,
                        url: RideWords.safeLink(w.noticeUrl)?.absoluteString,
                        source: w.category.map { RideWords.generalCategory($0) }, level: "general")
    }

    /// One period of a reading; nil when its start does not read (never guessed). `open` periods have no end.
    private static func noticePeriod(_ p: NoticePeriodWire, open: Bool) -> NoticePeriod? {
        guard let start = instant(p.startUtc) else { return nil }
        return NoticePeriod(start: start, end: open ? nil : instant(p.endUtc), allDay: p.allDay ?? false)
    }

    /// One added trip; nil without a line name. A time is kept only where the notice gives one at this stop.
    private static func noticeTrip(_ t: NoticeTripWire) -> NoticeTrip? {
        guard let line = nonEmpty(t.lineName) else { return nil }
        let given = t.hereTimeGiven ?? false
        return NoticeTrip(line: line, headsign: nonEmpty(t.headsign), stopName: nonEmpty(t.hereStopName),
                          departure: given ? instant(t.hereDepartureUtc) : nil, timeGiven: given && instant(t.hereDepartureUtc) != nil,
                          timeZone: nonEmpty(t.timeZone), moreDays: max(0, t.moreDays ?? 0))
    }

    /// An instant sent as text. One without an offset is UTC (every `…Utc` field is UTC by contract); text that does not
    /// read is nil.
    static func instant(_ text: String?) -> Date? {
        guard let t = nonEmpty(text) else { return nil }
        let hasZone = t.hasSuffix("Z") || t.range(of: #"[+-]\d\d:?\d\d$"#, options: .regularExpression) != nil
        return DateParsing.parse(hasZone ? t : t + "Z")
    }

    /// The state of one leg from `journeys/status`: cancelled, reduced, skipped, live state and notes.
    static func legFacts(_ answer: JourneyStatusLegWire) -> LegFacts {
        let reduced = answer.reduced ?? false
        let board = answer.skippedAtBoard ?? false
        let alight = answer.skippedAtAlight ?? false
        return LegFacts(
            cancelReason: answer.cancelled ? nonEmpty(answer.cancelReason) : nil,
            cancelByAi: answer.cancelled && answer.cancelSource == aiSource,
            reduced: reduced,
            reducedByAi: reduced && answer.reducedSource == aiSource,
            skippedAtBoard: board,
            skippedAtAlight: alight,
            skipByAi: (board || alight) && answer.skipSource == aiSource,
            liveState: nonEmpty(answer.liveState),
            liveAsOf: answer.liveAsOfUtc,
            notes: notes(aiAlerts: (answer.alerts ?? []).filter { $0.ai == true }, readings: answer.readNotices ?? [],
                         warnings: answer.generalWarnings ?? [], observations: answer.liveObservations ?? []))
    }

    /// The plan's acting AI readings put on the rides of their own agency (by `operatorGlobalId`), so each shows on the ride it
    /// changes. A reading of an agency no ride of this route uses is not put on it.
    static func withActedNotices(_ itinerary: Itinerary, acted: [ReadNoticeWire]) -> Itinerary {
        guard !acted.isEmpty else { return itinerary }
        var copy = itinerary
        for i in copy.legs.indices {
            let leg = copy.legs[i]
            guard leg.isTransit, let op = nonEmpty(leg.operatorGlobalId) else { continue }
            let mine = acted.filter { $0.operatorGlobalId == op }
            guard !mine.isEmpty else { continue }
            var facts = leg.facts ?? LegFacts()
            var seen = Set(facts.notes)
            facts.notes += notes(aiAlerts: [], readings: mine).filter { seen.insert($0).inserted }
            copy.legs[i].facts = facts
        }
        return copy
    }

    /// The reliability read of a route. `asked` are the itinerary's legs that were asked for, in request order: the answer's
    /// indices count them. A habit or change that points past them is left out; the answer's chance is never read.
    static func delayFacts(_ r: ReliabilityWire, asked: [Int]) -> DelayFacts {
        func index(_ i: Int?) -> Int? { i.flatMap { asked.indices.contains($0) ? asked[$0] : nil } }
        let legs = (r.legs ?? []).compactMap { h -> LegDelayFact? in
            guard let i = index(h.legIndex) else { return nil }
            return LegDelayFact(legIndex: i, delay: h.delay, minutesLow: h.minutesLow, minutesHigh: h.minutesHigh,
                                observations: h.observations, notRunOneIn: h.notRunOneIn, cancelledOneIn: h.cancelledOneIn,
                                notable: h.notable ?? false, state: nonEmpty(h.state) ?? "Habit", basis: h.basis ?? "",
                                delayBasis: h.delayBasis, routeShortName: h.routeShortName, operatorName: h.operatorName,
                                operatorUnnamed: h.operatorUnnamed ?? false)
        }
        let transfers = (r.transfers ?? []).compactMap { t -> TransferFact? in
            guard let from = index(t.fromLegIndex), let to = index(t.toLegIndex), let state = nonEmpty(t.state) else { return nil }
            return TransferFact(fromLeg: from, toLeg: to, state: state, stopName: t.stopName, atLeastPercent: t.atLeastPercent,
                                risky: t.risky ?? false, basis: t.basis ?? "", headwayMinutes: t.headwayMinutes,
                                inboundRoute: t.inboundRoute, outboundRoute: t.outboundRoute, inboundOperator: t.inboundOperator,
                                outboundOperator: t.outboundOperator, inboundLateMinutes: t.inboundLateMinutes,
                                inboundLateCount: t.inboundLateCount, inboundTotal: t.inboundTotal,
                                outboundEarlyCount: t.outboundEarlyCount, outboundTotal: t.outboundTotal)
        }
        let reasons = (r.reasons ?? []).compactMap { x -> ReliabilityReason? in
            guard let kind = nonEmpty(x.kind) else { return nil }
            return ReliabilityReason(kind: kind, legIndex: index(x.legIndex), routeShortName: x.routeShortName,
                                     operatorName: x.operatorName, operatorUnnamed: x.operatorUnnamed ?? false,
                                     stopName: x.stopName, percent: x.percent, minutes: x.minutes, basis: x.basis ?? "")
        }
        return DelayFacts(badge: nonEmpty(r.badge), legs: legs, actionable: r.actionable ?? false,
                          leaveEarlierSeconds: r.leaveEarlierSeconds, firstLegHeadwayMinutes: r.firstLegHeadwayMinutes,
                          reasons: reasons, transfers: transfers)
    }

    // MARK: Decoding helpers

    static func iso(_ date: Date) -> String { DateParsing.format(date) }

    static func decodeWire<T: Decodable>(_ type: T.Type, _ data: Data, decoder: JSONDecoder) throws -> T {
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            HangLog.shared.error("answer map", error)
            throw APIError(message: L10n.t("Unexpected response from the routing service."))
        }
    }

    static func decodeModel<T: Decodable>(_ type: T.Type, _ object: [String: Any], decoder: JSONDecoder) throws -> T {
        let data = try JSONSerialization.data(withJSONObject: object)
        return try decodeWire(type, data, decoder: decoder)
    }
}

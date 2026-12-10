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
    }

    struct DepartureAlertWire: Decodable {
        let header: String?
        let description: String?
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

    struct JourneyStatusLegWire: Decodable {
        let tripStatusKnown: Bool
        let cancelled: Bool
        let estimatedDepartureUtc: Date?
        let estimatedArrivalUtc: Date?
    }

    struct JourneyStatusWire: Decodable {
        let legs: [JourneyStatusLegWire]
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

    /// The plan answer (a bare array of itineraries) as the app's `Itinerary` list.
    static func itineraries(_ data: Data, decoder: JSONDecoder) throws -> [Itinerary] {
        let wire = try decodeWire([PlanItineraryWire].self, data, decoder: decoder)
        return try wire.compactMap { (item: PlanItineraryWire) throws -> Itinerary? in
            guard let built = planObject(item) else {
                HangLog.shared.note("plan: an itinerary without its times was left out")
                return nil
            }
            return try decodeModel(Itinerary.self, built, decoder: decoder)
        }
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
            let alerts = (row.alerts ?? []).compactMap { alert -> [String: Any]? in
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
        return try decodeModel(StopTimesResponse.self, object, decoder: decoder)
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
    }

    struct VehicleStopWire: Decodable {
        let stationId: Int?
        let name: String
        let scheduledArrivalUtc: Date
        let scheduledDepartureUtc: Date
        let timeZone: String?
        let estimatedArrivalUtc: Date?
        let delaySeconds: Int?
        /// A stop the vehicle does not call at on this run; it is left out.
        let skipped: Bool?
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
            let delay = TimeInterval(stop.delaySeconds ?? 0)
            var place: [String: Any] = ["name": stop.name, "lat": station.latitude, "lon": station.longitude, "stopId": String(stationId)]
            if let globalId = station.globalId { place["globalId"] = globalId }
            if let zone = stop.timeZone ?? trip.timeZone { place["tz"] = zone }
            let departure = stop.scheduledDepartureUtc.addingTimeInterval(delay)
            let arrival = stop.estimatedArrivalUtc ?? stop.scheduledArrivalUtc.addingTimeInterval(delay)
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
            "realTime": trip.hasRealtime ?? false,
            "cancelled": trip.cancelled ?? false,
            "tripId": id,
            // The map sends the vehicle's stops, not its shape: no line is drawn for it.
            "legGeometry": ["points": "", "precision": 5, "length": 0] as [String: Any],
            "alerts": [] as [[String: Any]],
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
        return try decodeModel(Itinerary.self, object, decoder: decoder)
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
                lineNumber: line)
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
        for (position, legIndex) in asked.enumerated() where position < status.legs.count {
            let answer = status.legs[position]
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
        return updated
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

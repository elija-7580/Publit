import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Publit's client for the map (TransitGraphAPI). The name is kept while the callers use it; it is backed by TransitGraph,
/// not by Transitous. Every call goes to the map through `TransitGraphClient.shared` (the app session only). No other server
/// is asked, and a failed call is an error the screen shows, never another server's answer.
final class TransitousClient: @unchecked Sendable {
    static let shared = TransitousClient()

    /// Transitous, no longer asked by any request. Kept only because the MOTIS query helpers below are still read by tests.
    static let transitousURL = URL(string: "https://api.transitous.org")!

    /// Our own MOTIS servers are gone from the app: the map plans. Kept with `backupServer` for the same reason.
    static let backupServer = URL(string: "https://europe.motis-project.de")!

    private let mapApi: TransitGraphClient
    let cache: ResponseCache
    let decoder: JSONDecoder
    private let mapStopCache = MapStopCache()
    private let lock = NSLock()
    /// The last nearby board per modes filter, for an instant first screen.
    private var lastBoards: [String: (response: StopTimesResponse, center: LatLon, date: Date)] = [:]

    /// A nearby board reads this many stations, the nearest first.
    static let nearbyStationLimit = 5

    init(map: TransitGraphClient = .shared, cache: ResponseCache = ResponseCache()) {
        mapApi = map
        self.cache = cache
        decoder = TransitousClient.makeDecoder()
    }

    // MARK: Endpoints

    /// - Parameter type: `STOP`, `ADDRESS` or `PLACE` to search only those; nil for everything.
    /// `language` is not sent: the map answers with the names it holds.
    func geocode(_ text: String, near: LatLon?, type: String? = nil,
                 language: String? = Locale.current.language.languageCode?.identifier) async throws -> [GeocodeMatch] {
        var query = [URLQueryItem(name: "q", value: text)]
        if let near {
            query.append(URLQueryItem(name: "lat", value: String(near.lat)))
            query.append(URLQueryItem(name: "lon", value: String(near.lon)))
        }
        let answer = try await asking { try await self.mapApi.getAnswer("search", query: query) }
        let search = try TransitGraphMapping.decodeWire(TransitGraphMapping.SearchWire.self, answer.data, decoder: decoder)
        let matches = try TransitGraphMapping.geocodes(search, decoder: decoder)
        return Array(matches.filter { type == nil || $0.type == type }.prefix(15))
    }

    /// Walking limits for the first and last leg and for walk-only routes (seconds). The map sets its own walk limits now;
    /// these are kept for the helpers below.
    static let walkLimits = (prePost: 1800, direct: 3600)
    /// Second attempt when nothing was found; further steps in `Reach.walkSteps`.
    static var widerWalkLimit: Int { Reach.walkSteps[1] }

    /// - Parameter stops: the stops in between (`vias`) are not in the map's plan yet, so a request with them is refused,
    /// never answered without them. Start and destination are sent as their coordinates.
    /// `maxWalk`, `pageCursor` and the cycling/driving first and last mile are not sent: the map plans its own walks, has
    /// no pages, and offers no own bike or car to the stop. Each of those is refused or answered as the map does, never guessed.
    func plan(from: LatLon, to: LatLon, time: Date?, arriveBy: Bool, pageCursor: String? = nil,
              maxWalk: Int = TransitousClient.walkLimits.prePost, options: RouteOptions = RouteOptions(),
              stops: PlanStops = .none) async throws -> PlanResponse {
        if pageCursor != nil {
            // The map answers a plan in one list: there is no next page to ask for.
            return PlanResponse(direct: [], itineraries: [], previousPageCursor: nil, nextPageCursor: nil)
        }
        if !stops.vias.isEmpty { throw TransitGraphMapping.unavailable(L10n.t("Routes through a stop in between")) }
        if options.bikeAlong { throw TransitGraphMapping.unavailable(L10n.t("Taking your bike on board")) }
        let ownVehicles = (options.preTransitModes + options.postTransitModes).filter { $0 != "WALK" && $0 != "RENTAL" }
        if !ownVehicles.isEmpty { throw TransitGraphMapping.unavailable(L10n.t("Cycling or driving to the stop")) }

        let body = try JSONSerialization.data(withJSONObject: Self.planBody(from: from, to: to, time: time, arriveBy: arriveBy, options: options))
        let answer = try await asking { try await self.mapApi.postAnswer("plan", json: body) }
        var itineraries = try TransitGraphMapping.itineraries(answer.data, decoder: decoder)
        if let most = options.maxTransfers { itineraries = itineraries.filter { $0.transfers <= most } }
        // The map says when a list is not the whole answer (a leg it could not plan, a cap it reached).
        let partial = answer.headers["x-plan-partial"] == "true" || answer.headers["x-plan-truncated"] != nil
        let response = PlanResponse(direct: [], itineraries: itineraries, previousPageCursor: nil, nextPageCursor: nil,
                                    partial: partial ? true : nil)
        return Self.usable(response, from: from, to: to, options: options)
    }

    /// The map's plan request (`PlanRequest`). Shared mobility is asked only when the rider picked it.
    static func planBody(from: LatLon, to: LatLon, time: Date?, arriveBy: Bool, options: RouteOptions) -> [String: Any] {
        var body: [String: Any] = [
            "fromLat": from.lat,
            "fromLon": from.lon,
            "toLat": to.lat,
            "toLon": to.lon,
            "arriveBy": arriveBy,
            "wheelchair": options.wheelchair,
            "includeSharedMobility": options.preTransitModes.contains("RENTAL") || options.postTransitModes.contains("RENTAL"),
        ]
        // Without a time the map plans from now.
        if let time { body["departAt"] = DateParsing.format(time) }
        let modes = (options.transitModesValue ?? "").split(separator: ",").map { String($0) }.filter { !$0.isEmpty }
        if !modes.isEmpty { body["transitModes"] = modes }
        return body
    }

    /// Not offered by the map's API yet: "anywhere within N km" (`AreaPlan`) needs the map's area search.
    func planArea(from: LatLon, to: LatLon, time: Date?, arriveBy: Bool, legs: AreaPlan.StreetLegs,
                  options: RouteOptions = RouteOptions()) async throws -> PlanResponse {
        throw TransitGraphMapping.unavailable(L10n.t("Searching anywhere within a distance"))
    }

    /// Not offered by the map's API yet: the whole trip by car or bike, for the comparison under the routes.
    func streetRoutes(from: LatLon, to: LatLon, time: Date?, arriveBy: Bool, mode: String) async throws -> [Itinerary] {
        throw TransitGraphMapping.unavailable(L10n.t("Cycling or driving the whole way"))
    }

    /// A trip as one transit leg, by its id. A `veh:` id (`vehicleTripId`) is a live vehicle, read from
    /// `realtime/vehicles/{feedId}/{vehicleId}/trip`. Any other id is a planned ride's MOTIS trip id, read from
    /// `realtime/rides?tripId=` with its live estimates. A ride whose timetable changed says so, and an id the map does not
    /// take (an old routing service's) is refused, never guessed.
    func trip(id: String) async throws -> Itinerary {
        if let vehicle = Self.vehicleKey(id) {
            let path = "realtime/vehicles/\(Self.pathSegment(vehicle.feedId))/\(Self.pathSegment(vehicle.vehicleId))/trip"
            let answer = try await asking { try await self.mapApi.getAnswer(path) }
            let ids = try TransitGraphMapping.vehicleTripStationIds(answer.data, decoder: decoder)
            let stations = try await stationsById(ids)
            return try TransitGraphMapping.vehicleTrip(answer.data, id: id, stations: stations, decoder: decoder)
        }
        guard !id.isEmpty else { throw TransitGraphMapping.unavailable(L10n.t("The live trip of a ride")) }
        let answer: (data: Data, headers: [String: String])
        do {
            answer = try await mapApi.getAnswer("realtime/rides", query: [URLQueryItem(name: "tripId", value: id)])
        } catch let problem as ApiProblem where problem.status == 400 {
            // The map does not take this id: it is not one of our trip ids.
            throw TransitGraphMapping.unavailable(L10n.t("The live trip of a ride"))
        } catch let problem as ApiProblem {
            throw TransitGraphMapping.error(for: problem)
        }
        let ids = try TransitGraphMapping.vehicleTripStationIds(answer.data, decoder: decoder)
        let stations = try await stationsById(ids)
        return try TransitGraphMapping.vehicleTrip(answer.data, id: id, stations: stations, decoder: decoder, ride: true)
    }

    /// The trip id of a live vehicle, which `trip(id:)` reads back.
    static func vehicleTripId(feedId: String, vehicleId: String) -> String { "veh:\(feedId):\(vehicleId)" }

    /// The feed and vehicle of a `vehicleTripId`; nil for any other id. The feed id ends at its first colon, the vehicle id is the rest.
    static func vehicleKey(_ id: String) -> (feedId: String, vehicleId: String)? {
        let prefix = "veh:"
        guard id.hasPrefix(prefix) else { return nil }
        let rest = id.dropFirst(prefix.count)
        guard let colon = rest.firstIndex(of: ":") else { return nil }
        let feedId = String(rest[..<colon])
        let vehicleId = String(rest[rest.index(after: colon)...])
        guard !feedId.isEmpty, !vehicleId.isEmpty else { return nil }
        return (feedId, vehicleId)
    }

    /// The map key of a saved stop: its station number as text, or its permanent GlobalId (`gt-…`); the map reads a station
    /// and its board by either. Any other id came from the old routing service and cannot be read from the map: it is refused,
    /// never guessed.
    static func stationKey(fromSaved stopId: String) throws -> String {
        if let id = Int(stopId), id > 0 { return String(id) }
        if stopId.hasPrefix("gt-"), stopId.count > 3,
           stopId.allSatisfy({ ($0.isASCII && ($0.isLowercase || $0.isNumber)) || $0 == "-" }) {
            return stopId
        }
        throw APIError(message: L10n.t("This saved stop comes from an older routing service. Choose the stop again."))
    }

    /// One path segment, every character outside letters, digits and `-._~` encoded (so no `/` can split it).
    static func pathSegment(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? value
    }

    /// Not offered by the map's API yet: a saved route's live times by its planned id. See `refresh(itinerary:)`.
    func refresh(itineraryId: String) async throws -> Itinerary {
        throw TransitGraphMapping.unavailable(L10n.t("The live times of a saved route by its id"))
    }

    /// The most legs `journeys/status` checks in one call (the map refuses more).
    static let statusLegLimit = 20

    /// Live status of a saved route's transit legs (`journeys/status`): cancellations and estimated times. A leg without its
    /// operator or trip id cannot be asked, and keeps its times. The answer lists the legs asked, in order, so each leg is
    /// matched by its position in its own call (at most `statusLegLimit` legs per call).
    func refresh(itinerary: Itinerary) async throws -> Itinerary {
        let asked = Self.askedLegs(itinerary)
        var current = itinerary
        for start in stride(from: 0, to: asked.count, by: Self.statusLegLimit) {
            let chunk = Array(asked[start..<Swift.min(start + Self.statusLegLimit, asked.count)])
            let legs = chunk.map { Self.statusRequest(current.legs[$0]) }
            let body = try JSONSerialization.data(withJSONObject: ["legs": legs])
            let answer = try await asking { try await self.mapApi.postAnswer("journeys/status", json: body) }
            current = try TransitGraphMapping.applyStatus(answer.data, to: current, asked: chunk, decoder: decoder)
        }
        return current
    }

    /// The usual delay at each transit leg's boarding stop, from the map's reliability read (`journeys/status`). Only the
    /// legs the map can check (an operator and a trip id) have one. Nothing is computed here: each fact is the map's.
    func delayFacts(for itinerary: Itinerary) async throws -> [TransitGraphMapping.DelayFact] {
        let asked = Self.askedLegs(itinerary)
        var facts: [TransitGraphMapping.DelayFact] = []
        for start in stride(from: 0, to: asked.count, by: Self.statusLegLimit) {
            let chunk = Array(asked[start..<Swift.min(start + Self.statusLegLimit, asked.count)])
            let body = try JSONSerialization.data(withJSONObject: ["legs": chunk.map { Self.statusRequest(itinerary.legs[$0]) }])
            let answer = try await asking { try await self.mapApi.postAnswer("journeys/status", json: body) }
            facts += try TransitGraphMapping.delayFacts(answer.data, asked: chunk, decoder: decoder)
        }
        return facts
    }

    /// The indices of the transit legs the map can check: an operator and a trip id on the leg.
    private static func askedLegs(_ itinerary: Itinerary) -> [Int] {
        itinerary.legs.indices.filter { index in
            let leg = itinerary.legs[index]
            return leg.isTransit && leg.operatorGlobalId != nil && leg.tripId != nil
        }
    }

    private static func statusRequest(_ leg: Leg) -> [String: Any] {
        var object: [String: Any] = [
            "operatorGlobalId": leg.operatorGlobalId ?? "",
            "tripId": leg.tripId ?? "",
            "startTime": TransitGraphMapping.iso(leg.startTime),
            "endTime": TransitGraphMapping.iso(leg.endTime),
            "scheduledStartTime": TransitGraphMapping.iso(leg.scheduledStartTime),
            "scheduledEndTime": TransitGraphMapping.iso(leg.scheduledEndTime),
            "fromName": leg.from.name,
            "toName": leg.to.name,
        ]
        if let stop = leg.from.stopId { object["fromStopId"] = stop }
        if let stop = leg.to.stopId { object["toStopId"] = stop }
        if let line = leg.routeShortName { object["routeShortName"] = line }
        return object
    }

    /// Departures at a saved stop: `stations/{id}/departures` for the stop's number or permanent id (`stationKey(fromSaved:)`). A stop id
    /// that is not a whole number (an old Transitous id) is refused with a message, never read as another station.
    func departures(stopId: String, count: Int, radius: Int? = nil, modes: String? = nil) async throws -> StopTimesResponse {
        let station = try await savedStation(stopId)
        let board = try await boardOf(station: station, count: count, from: nil, to: nil)
        return Self.boardFiltered(board, modes: modes)
    }

    /// Departures around a point, from the nearest stations (`stations`, then each station's board). `radius` is metres.
    /// The first `nearbyStationLimit` stations are read; a board is sorted by its departure time and cut to `count`.
    func departures(near center: LatLon, radius: Int, count: Int, modes: String? = nil) async throws -> StopTimesResponse {
        let board = try await nearbyBoard(center: center, radius: radius, count: count, from: nil, to: nil, modes: modes)
        withLock { lastBoards[modes ?? ""] = (board, center, Date()) }
        return board
    }

    /// Departures over a time span, around a point. Only the point form is served; `maxAge` is not used (the map sends
    /// no cache headers the app keeps).
    func departures(stopId: String? = nil, center: LatLon? = nil, radius: Int? = nil, time: Date, window: Int,
                    modes: String? = nil, count: Int = 20, maxAge: TimeInterval) async throws -> StopTimesResponse {
        let to = time.addingTimeInterval(TimeInterval(window))
        if let stopId {
            let station = try await savedStation(stopId)
            let board = try await boardOf(station: station, count: count, from: time, to: to)
            return Self.boardFiltered(board, modes: modes)
        }
        guard let center else { throw APIError(message: L10n.t("No place to show departures for.")) }
        return try await nearbyBoard(center: center, radius: radius ?? 500, count: count, from: time, to: to, modes: modes)
    }

    /// Stations inside a map rectangle, for the station map. The map answers by a point and a radius, so the stations are
    /// read round the rectangle's centre and kept inside it.
    func mapStops(min: LatLon, max: LatLon, zoom: Int) async throws -> [MapStop] {
        if let cached = mapStopCache.covering(min: min, max: max, zoom: zoom) { return cached }
        let stations = try await stationsIn(min: min, max: max)
        let stops = TransitGraphMapping.mapStops(stations).filter { stop in
            stop.lat >= min.lat && stop.lat <= max.lat && stop.lon >= min.lon && stop.lon <= max.lon
        }
        mapStopCache.store(stops, min: min, max: max, zoom: zoom)
        return stops
    }

    /// The live vehicles in a map rectangle (`realtime/vehicles`, the box of all four bounds, rounded to hundredths as the
    /// map page rounds them). A failed call is an error the caller shows; an empty answer is an empty list.
    func mapTrips(min: LatLon, max: LatLon) async throws -> [LiveVehicle] {
        let query = [
            URLQueryItem(name: "minLat", value: Self.hundredths(min.lat)),
            URLQueryItem(name: "minLon", value: Self.hundredths(min.lon)),
            URLQueryItem(name: "maxLat", value: Self.hundredths(max.lat)),
            URLQueryItem(name: "maxLon", value: Self.hundredths(max.lon)),
        ]
        let answer = try await asking { try await self.mapApi.getAnswer("realtime/vehicles", query: query) }
        return try TransitGraphMapping.liveVehicles(answer.data, decoder: decoder)
    }

    /// A coordinate rounded to hundredths, as text (the map page's own rounding of its box).
    static func hundredths(_ value: Double) -> String {
        String((value * 100).rounded() / 100)
    }

    /// Bike and scooter sharing stations in a map rectangle (`mobility/stations`). The map has no vehicle positions here.
    func rentals(min: LatLon, max: LatLon) async throws -> RentalsResponse {
        let center = LatLon(lat: (min.lat + max.lat) / 2, lon: (min.lon + max.lon) / 2)
        let query = Self.areaQuery(center: center, rectMin: min, rectMax: max)
        let answer = try await asking { try await self.mapApi.getAnswer("mobility/stations", query: query) }
        let list: [TransitGraphMapping.MobilityStationWire]
        if let bare = try? decoder.decode([TransitGraphMapping.MobilityStationWire].self, from: answer.data) {
            list = bare
        } else {
            list = try TransitGraphMapping.decodeWire(TransitGraphMapping.PagedMobilityWire.self, answer.data, decoder: decoder).data
        }
        let inside = list.filter { station in
            station.latitude >= min.lat && station.latitude <= max.lat && station.longitude >= min.lon && station.longitude <= max.lon
        }
        return try TransitGraphMapping.rentals(inside, decoder: decoder)
    }

    // MARK: Transport

    /// Memory warning: drop all kept answers. Background: keep only the newest few MB.
    func releaseMemory(background: Bool) {
        cache.releaseMemory(keepingBytes: background ? 4 * 1024 * 1024 : 0)
        mapStopCache.clear()
    }

    /// Last "departures near me" response and where it was asked, for an instant first screen.
    func lastNearby(maxAge: TimeInterval, modes: String? = nil) async -> (response: StopTimesResponse, center: LatLon, date: Date)? {
        guard let last = withLock({ lastBoards[modes ?? ""] }), Date().timeIntervalSince(last.date) < maxAge else { return nil }
        return last
    }

    // MARK: Map calls

    /// Runs one call to the map. A problem answer becomes the message the screen shows; nothing is retried elsewhere.
    private func asking<T>(_ call: () async throws -> T) async throws -> T {
        do {
            return try await call()
        } catch let problem as ApiProblem {
            throw TransitGraphMapping.error(for: problem)
        }
    }

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    /// The stations near a rectangle's centre, from the map's public station list (page 1, up to 500).
    private func stationsIn(min: LatLon, max: LatLon) async throws -> [TransitGraphMapping.StationWire] {
        let center = LatLon(lat: (min.lat + max.lat) / 2, lon: (min.lon + max.lon) / 2)
        let answer = try await asking {
            try await self.mapApi.getAnswer("stations", query: Self.areaQuery(center: center, rectMin: min, rectMax: max, perPage: 500))
        }
        return try TransitGraphMapping.decodeWire(TransitGraphMapping.PagedStationsWire.self, answer.data, decoder: decoder).data
    }

    /// The point and radius (km, at most 50) that cover a rectangle round its centre.
    private static func areaQuery(center: LatLon, rectMin: LatLon, rectMax: LatLon, perPage: Int? = nil) -> [URLQueryItem] {
        let corner = LatLon(lat: rectMax.lat, lon: rectMax.lon)
        let radiusKm = Swift.min(50, Swift.max(0.1, center.distance(to: corner) / 1000))
        var query = [
            URLQueryItem(name: "lat", value: String(center.lat)),
            URLQueryItem(name: "lon", value: String(center.lon)),
            URLQueryItem(name: "radiusKm", value: String(radiusKm)),
        ]
        if let perPage { query.append(URLQueryItem(name: "perPage", value: String(perPage))) }
        return query
    }

    private func nearbyBoard(center: LatLon, radius: Int, count: Int, from: Date?, to: Date?, modes: String?) async throws -> StopTimesResponse {
        let radiusKm = Swift.min(50, Swift.max(0.1, Double(radius) / 1000))
        let query = [
            URLQueryItem(name: "lat", value: String(center.lat)),
            URLQueryItem(name: "lon", value: String(center.lon)),
            URLQueryItem(name: "radiusKm", value: String(radiusKm)),
            URLQueryItem(name: "perPage", value: String(Self.nearbyStationLimit)),
        ]
        let answer = try await asking { try await self.mapApi.getAnswer("stations", query: query) }
        let page = try TransitGraphMapping.decodeWire(TransitGraphMapping.PagedStationsWire.self, answer.data, decoder: decoder)
        let nearest = page.data
            .sorted { center.distance(to: LatLon(lat: $0.latitude, lon: $0.longitude)) < center.distance(to: LatLon(lat: $1.latitude, lon: $1.longitude)) }
            .prefix(Self.nearbyStationLimit)
        var rows: [StopTime] = []
        for station in nearest {
            let board = try await boardOf(station: station, count: count, from: from, to: to)
            rows += board.stopTimes
        }
        let filtered = Self.filtered(rows, modes: modes)
        let sorted = filtered.sorted { $0.departureTime < $1.departureTime }
        return StopTimesResponse(stopTimes: Array(sorted.prefix(count)), place: nil, nextPageCursor: nil)
    }

    /// One station's board (`stations/{id}/departures`), read in the zone the board names.
    private func boardOf(station: TransitGraphMapping.StationWire, count: Int, from: Date?, to: Date?) async throws -> StopTimesResponse {
        var query = [URLQueryItem(name: "count", value: String(Swift.min(Swift.max(count, 1), 100)))]
        if let from { query.append(URLQueryItem(name: "from", value: DateParsing.format(from))) }
        if let to { query.append(URLQueryItem(name: "to", value: DateParsing.format(to))) }
        let answer = try await asking { try await self.mapApi.getAnswer("stations/\(station.id)/departures", query: query) }
        let rows = try TransitGraphMapping.decodeWire([TransitGraphMapping.DepartureWire].self, answer.data, decoder: decoder)
        return try TransitGraphMapping.board(rows, station: station, zone: answer.headers["x-board-timezone"], decoder: decoder)
    }

    /// The station a saved stop id names, read from the map (`stations/{id}`).
    private func savedStation(_ stopId: String) async throws -> TransitGraphMapping.StationWire {
        try await station(key: try Self.stationKey(fromSaved: stopId))
    }

    private func station(_ id: Int) async throws -> TransitGraphMapping.StationWire {
        try await station(key: String(id))
    }

    private func station(key: String) async throws -> TransitGraphMapping.StationWire {
        let answer = try await asking { try await self.mapApi.getAnswer("stations/\(Self.pathSegment(key))") }
        return try TransitGraphMapping.decodeWire(TransitGraphMapping.StationWire.self, answer.data, decoder: decoder)
    }

    /// The stations of several ids, read in parallel. One that fails fails the whole read: no trip is shown with a missing stop.
    private func stationsById(_ ids: [Int]) async throws -> [Int: TransitGraphMapping.StationWire] {
        try await withThrowingTaskGroup(of: (Int, TransitGraphMapping.StationWire).self,
                                        returning: [Int: TransitGraphMapping.StationWire].self) { group in
            for id in ids {
                group.addTask { (id, try await self.station(id)) }
            }
            var stations: [Int: TransitGraphMapping.StationWire] = [:]
            for try await (id, station) in group { stations[id] = station }
            return stations
        }
    }

    /// A board with the modes asked for kept (see `filtered`).
    private static func boardFiltered(_ board: StopTimesResponse, modes: String?) -> StopTimesResponse {
        StopTimesResponse(stopTimes: filtered(board.stopTimes, modes: modes), place: board.place, nextPageCursor: nil)
    }

    /// The rows of the modes asked for (MOTIS names, as the app's filters send them); all rows when nil.
    private static func filtered(_ rows: [StopTime], modes: String?) -> [StopTime] {
        guard let modes else { return rows }
        let wanted = Set(modes.split(separator: ",").map { String($0) })
        return rows.filter { wanted.contains($0.mode) }
    }

    static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let c = try dec.singleValueContainer()
            let s = try c.decode(String.self)
            if let date = DateParsing.parse(s) { return date }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid date: \(s)")
        }
        return d
    }

    /// The server's answer without what must never be listed: routes that run the wrong way round
    /// (`Itinerary.runsBackwards`) and, with own tickets, rides they do not cover. Paging cursors stay.
    /// The line of each ride comes without the server's detours over other tracks (`LegShape`, #114).
    static func usable(_ res: PlanResponse, from: LatLon, to: LatLon, options: RouteOptions = RouteOptions()) -> PlanResponse {
        var list = res.itineraries.facing(from: from, to: to)
        if options.filtersRides { list = list.filter(options.allows) }
        return res.replacingItineraries(list.map { $0.tidyingShapes() })
    }

    static func planQuery(from: LatLon, to: LatLon, time: Date?, arriveBy: Bool,
                          pageCursor: String? = nil, maxWalk: Int = walkLimits.prePost,
                          options: RouteOptions = RouteOptions(),
                          smart: SmartRouting.Request = .current, stops: PlanStops = .none) -> [URLQueryItem] {
        var q = [
            URLQueryItem(name: "fromPlace", value: TransitLabels.clean(stops.from) ?? from.apiValue),
            URLQueryItem(name: "toPlace", value: TransitLabels.clean(stops.to) ?? to.apiValue),
            URLQueryItem(name: "arriveBy", value: arriveBy ? "true" : "false"),
            // Footpaths between platforms and stations routed on OpenStreetMap, not just feed transfers.
            URLQueryItem(name: "useRoutedTransfers", value: "true"),
            URLQueryItem(name: "maxPreTransitTime", value: String(maxWalk)),
            URLQueryItem(name: "withFares", value: "true"),
            URLQueryItem(name: "maxPostTransitTime", value: String(maxWalk)),
            URLQueryItem(name: "maxDirectTime", value: String(walkLimits.direct)),
        ]
        // Walking, cycling and driving the whole way come back in `direct`, for comparison.
        q.append(URLQueryItem(name: "directModes", value: options.directModes.joined(separator: ",")))
        // Own bike / car to the first stop, shared bikes and scooters at either end
        // (car and sharing are much slower to compute on the server).
        if options.preTransitModes != ["WALK"] {
            q.append(URLQueryItem(name: "preTransitModes", value: options.preTransitModes.joined(separator: ",")))
        }
        if options.postTransitModes != ["WALK"] {
            q.append(URLQueryItem(name: "postTransitModes", value: options.postTransitModes.joined(separator: ",")))
        }
        if let modes = options.transitModesValue { q.append(URLQueryItem(name: "transitModes", value: modes)) }
        if let n = options.maxTransfers { q.append(URLQueryItem(name: "maxTransfers", value: String(n))) }
        if options.wheelchair { q.append(URLQueryItem(name: "pedestrianProfile", value: "WHEELCHAIR")) }
        // Own bike on board: only rides that carry bikes.
        if options.bikeAlong { q.append(URLQueryItem(name: "requireBikeTransport", value: "true")) }
        if let time { q.append(URLQueryItem(name: "time", value: DateParsing.format(time))) }
        if let pageCursor { q.append(URLQueryItem(name: "pageCursor", value: pageCursor)) }
        // Via stops (wish #35), in order: the server only lists routes through them, staying at least that
        // long at each. MOTIS takes both as comma-separated lists of at most two (`explode: false`).
        let vias = stops.vias.prefix(PlanStops.maxVias)
        if !vias.isEmpty {
            q.append(URLQueryItem(name: "via", value: vias.map(\.stopId).joined(separator: ",")))
            q.append(URLQueryItem(name: "viaMinimumStay", value: vias.map { String(max(0, $0.stay)) }.joined(separator: ",")))
        }
        q += smart.queryItems(arriveBy: arriveBy)
        return q
    }


    static func streetQuery(from: LatLon, to: LatLon, time: Date?, arriveBy: Bool, mode: String,
                            cyclingSpeed: Double? = SmartRouting.ownCyclingSpeed()) -> [URLQueryItem] {
        var q = [
            URLQueryItem(name: "fromPlace", value: from.apiValue),
            URLQueryItem(name: "toPlace", value: to.apiValue),
            URLQueryItem(name: "arriveBy", value: arriveBy ? "true" : "false"),
            URLQueryItem(name: "directModes", value: mode),
            URLQueryItem(name: "transitModes", value: ""),
            URLQueryItem(name: "maxDirectTime", value: String(walkLimits.direct)),
        ]
        if let time { q.append(URLQueryItem(name: "time", value: DateParsing.format(time))) }
        if mode == "BIKE", let speed = cyclingSpeed { q.append(URLQueryItem(name: "cyclingSpeed", value: String(speed))) }
        return q
    }

    static func encodePlus(_ query: String?) -> String? {
        query?.replacingOccurrences(of: "+", with: "%2B")
    }

    /// "/api/v5/plan" → "plan": what kind of request, for the diagnostics steps.
    static func requestKind(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    static let backupTimeout: TimeInterval = 15

    /// Same path and query on another server.
    static func moved(_ url: URL, to server: URL) -> URL {
        guard var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        c.scheme = server.scheme
        c.host = server.host
        c.port = server.port
        return c.url ?? url
    }

    /// The server is overloaded or broken; another one may answer. 4xx is the request's fault.
    static func serverFailed(status: Int) -> Bool { status == 429 || status >= 500 }

    /// The server could not be reached. Not when the iPhone itself is offline or the request was
    /// cancelled: another server would fail the same way.
    static func shouldFailOver(_ error: Error) -> Bool {
        guard let e = error as? URLError else { return false }
        switch e.code {
        case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .timedOut, .networkConnectionLost,
             .secureConnectionFailed, .badServerResponse, .cannotParseResponse, .serverCertificateUntrusted,
             .serverCertificateHasBadDate, .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot:
            return true
        default:
            return false
        }
    }

    /// Tries once more after `delay` when the connection dropped or the server answered 502–504,
    /// and after `busyDelay` when Transitous asked to slow down (429): a burst of searches passes
    /// in a second or two, asking again at once would only extend it.
    /// Not for timeouts: the user has waited long enough by then.
    static func withRetry(delay: Duration = .milliseconds(800), busyDelay: Duration = .seconds(2),
                          _ op: @Sendable () async throws -> (Data, Int)) async throws -> (Data, Int) {
        var wait = delay
        do {
            let r = try await op()
            if r.1 == 429 {
                wait = busyDelay
            } else {
                guard [502, 503, 504].contains(r.1) else { return r }
            }
        } catch let e as URLError where [.networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed].contains(e.code) {
            // Fall through to the second attempt.
        }
        try await Task.sleep(for: wait)
        return try await op()
    }

    /// Saved response for the same request (or the same slot, e.g. the last nearby board).
    private func offlineCopy<T: Decodable>(_ key: String, url: URL, policy: CachePolicy) async -> T? {
        guard policy.persist, let e = cache.stale(key),
              Date().timeIntervalSince(e.date) <= (policy.maxAge >= 3600 ? 7 * 24 * 3600 : 24 * 3600),
              Self.sameOfflineRequest(savedURL: e.url, requestedURL: url, slot: policy.slot),
              let value = try? decoder.decode(T.self, from: e.data) else { return nil }
        await Connectivity.shared.servedOffline(from: e.date)
        return value
    }

    /// Tiny GPS refinements do not invalidate a 20-second board. All other parameters must match.
    static func sameNearbyRequest(savedURL: String, requestedURL: URL, maxDistance: Double = 150) -> Bool {
        func parts(_ url: URL) -> (LatLon, [String: String])? {
            guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let center = components.queryItems?.first(where: { $0.name == "center" })?.value.flatMap(LatLon.init(apiValue:)) else { return nil }
            var fields: [String: String] = [:]
            for item in components.queryItems ?? [] where item.name != "center" { fields[item.name] = item.value ?? "" }
            return (center, fields)
        }
        guard let saved = URL(string: savedURL), saved.host == requestedURL.host, saved.path == requestedURL.path,
              let a = parts(saved), let b = parts(requestedURL), a.1 == b.1 else { return false }
        return a.0.distance(to: b.0) < maxDistance
    }

    static func sameOfflineRequest(savedURL: String, requestedURL: URL, slot: String?) -> Bool {
        if savedURL == requestedURL.absoluteString { return true }
        guard slot?.hasPrefix("nearby") == true else { return false }
        func center(_ url: String) -> LatLon? {
            URLComponents(string: url)?.queryItems?.first { $0.name == "center" }?.value.flatMap(LatLon.init(apiValue:))
        }
        guard let a = center(savedURL), let b = center(requestedURL.absoluteString) else { return false }
        return a.distance(to: b) < 400
    }

    /// No connection (as opposed to a cancelled request or a server answer).
    static func isOffline(_ error: Error) -> Bool {
        guard let e = error as? URLError else { return false }
        switch e.code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost,
             .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff:
            return true
        default:
            return false
        }
    }
}

enum DateParsing {
    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func parse(_ s: String) -> Date? { fastUTC(s) ?? plain.date(from: s) ?? fractional.date(from: s) }

    /// `2026-10-12T14:05:00Z` (optionally with fractional seconds), the form MOTIS sends for every time.
    /// A route response has thousands of these; reading them directly is many times faster than
    /// ISO8601DateFormatter. Anything else (offsets, odd lengths) falls back to the formatters.
    static func fastUTC(_ s: String) -> Date? {
        s.utf8.withContiguousStorageIfAvailable { b -> Date? in
            let n = b.count
            guard n >= 20, b[4] == 45, b[7] == 45, b[10] == 84, b[13] == 58, b[16] == 58, b[n - 1] == 90 else { return nil }
            func num(_ from: Int, _ len: Int) -> Int? {
                var v = 0
                for i in from..<(from + len) {
                    let d = Int(b[i]) - 48
                    guard d >= 0, d <= 9 else { return nil }
                    v = v * 10 + d
                }
                return v
            }
            guard let y = num(0, 4), let mo = num(5, 2), let d = num(8, 2),
                  let h = num(11, 2), let mi = num(14, 2), let sec = num(17, 2),
                  (1...12).contains(mo), (1...31).contains(d), h < 24, mi < 60, sec < 61 else { return nil }
            var fraction = 0.0
            if n > 20 {
                // ".123Z"
                guard b[19] == 46, n > 21 else { return nil }
                var scale = 0.1
                for i in 20..<(n - 1) {
                    let digit = Int(b[i]) - 48
                    guard digit >= 0, digit <= 9 else { return nil }
                    fraction += Double(digit) * scale
                    scale /= 10
                }
            }
            // Days from civil (Howard Hinnant), proleptic Gregorian, UTC.
            let yy = mo <= 2 ? y - 1 : y
            let era = (yy >= 0 ? yy : yy - 399) / 400
            let yoe = yy - era * 400
            let mp = (mo + 9) % 12
            let doy = (153 * mp + 2) / 5 + d - 1
            let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
            let days = era * 146097 + doe - 719468
            // In Double: on 32-bit watches (arm64_32) `days * 86400` overflows Int for dates outside 1901–2038,
            // such as `.distantPast` saved for "never synced", and the app crashed on every launch (#80).
            let seconds = Double(days) * 86400 + Double(h * 3600 + mi * 60 + sec) + fraction
            return Date(timeIntervalSince1970: seconds)
        } ?? nil
    }
    static func format(_ d: Date) -> String { plain.string(from: d) }
}

/// Shares downloads by URL. Each caller can leave immediately on cancellation;
/// only abandoning the last waiter cancels the underlying URLSession request.
actor RequestCoalescer {
    typealias Result = (Data, Int)
    private struct Flight {
        let id: UUID
        let task: Task<Void, Never>
        var waiters: [UUID: CheckedContinuation<Result, Error>]
    }
    private var running: [String: Flight] = [:]

    func run(_ key: String, _ load: @escaping @Sendable () async throws -> Result) async throws -> Result {
        try Task.checkCancellation()
        let waiter = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard !Task.isCancelled else { continuation.resume(throwing: CancellationError()); return }
                if running[key] != nil {
                    running[key]!.waiters[waiter] = continuation
                } else {
                    let id = UUID()
                    let task = Task {
                        let result: Swift.Result<Result, Error>
                        do { result = .success(try await load()) } catch { result = .failure(error) }
                        finish(key, id: id, result: result)
                    }
                    running[key] = Flight(id: id, task: task, waiters: [waiter: continuation])
                }
            }
        } onCancel: {
            Task { await self.cancel(key, waiter: waiter) }
        }
    }

    private func finish(_ key: String, id: UUID, result: Swift.Result<Result, Error>) {
        guard let flight = running[key], flight.id == id else { return }
        running[key] = nil
        for waiter in flight.waiters.values { waiter.resume(with: result) }
    }

    private func cancel(_ key: String, waiter: UUID) {
        guard let continuation = running[key]?.waiters.removeValue(forKey: waiter) else { return }
        continuation.resume(throwing: CancellationError())
        if let flight = running[key], flight.waiters.isEmpty {
            running[key] = nil
            flight.task.cancel()
        }
    }

    var count: Int { running.count }
}

/// Remembers that Transitous failed, so the next requests go to the backup server first.
/// After `holdOff` Transitous is asked first again; an answer from it ends the failover.
final class ServerFailover: @unchecked Sendable {
    static let holdOff: TimeInterval = 180
    private let lock = NSLock()
    private var primaryDownSince: Date?

    func primaryFirst(now: Date = Date()) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let since = primaryDownSince else { return true }
        return now.timeIntervalSince(since) >= Self.holdOff
    }

    func primaryFailed(now: Date = Date()) {
        lock.lock(); primaryDownSince = now; lock.unlock()
    }

    func primaryAnswered() {
        lock.lock(); primaryDownSince = nil; lock.unlock()
    }

    func reset() { primaryAnswered() }

    /// Requests go to the backup server right now.
    var onBackup: Bool { !primaryFirst() }
}

/// How far a place search is pulled towards where you are. Reported from Milan: a major street in
/// the centre could not be found from home, because the strong bias towards the phone's position
/// filled the list with nearer, partly matching places.
enum SearchBias {
    /// "Via Dante, Milano": the town is named, so the position does not pull the results.
    static func position(for text: String, location: LatLon?) -> LatLon? {
        text.contains(",") ? nil : location
    }

    /// No result carries every word of the query: worth asking again without the position.
    static func needsWiderSearch(_ text: String, results: [GeocodeMatch]) -> Bool {
        let words = Self.words(text)
        guard !words.isEmpty else { return false }
        return !results.contains { m in
            let hay = Self.words([m.name, m.street ?? ""].joined(separator: " ")).joined(separator: " ")
            return words.allSatisfy { hay.contains($0) }
        }
    }

    /// Wider results after the near ones, without repeating a place.
    static func merge(_ near: [GeocodeMatch], _ wide: [GeocodeMatch]) -> [GeocodeMatch] {
        var seen = Set(near.map(\.id))
        let extra = wide.filter { seen.insert($0.id).inserted }
        // The ones that carry every word of the query belong on top.
        return extra + near
    }

    /// The house number in the query ("Hauptstraße 12", "12a Main Street", "Via Roma 7/2"), lowercased.
    static func houseNumber(in text: String) -> String? {
        text.lowercased()
            .components(separatedBy: CharacterSet(charactersIn: " ,;"))
            .first { t in
                t.first?.isNumber == true && t.count <= 6
                    && t.allSatisfy { $0.isNumber || $0.isLetter || $0 == "/" || $0 == "-" }
            }
    }

    /// 0: every word and the house number match, 1: every word matches, 2: the rest.
    static func rank(_ m: GeocodeMatch, words: [String], number: String?) -> Int {
        let hay = Self.words([m.name, m.street ?? "", m.subtitle].joined(separator: " ")).joined(separator: " ")
        guard !words.isEmpty, words.allSatisfy({ hay.contains($0) }) else { return 2 }
        guard let number else { return 0 }
        let own = (m.houseNumber ?? "").lowercased()
        let inName = m.name.lowercased().components(separatedBy: CharacterSet(charactersIn: " ,")).contains(number)
        return own == number || inName ? 0 : 1
    }

    /// Transitous and Apple hits in one list. Transitous first (it knows the stops), same place
    /// under the same name only once; then the hits that carry every word of the query, and
    /// for an address with a house number the one with that number, move to the top.
    static func combine(_ transit: [GeocodeMatch], _ apple: [GeocodeMatch], query: String, limit: Int = 20) -> [GeocodeMatch] {
        let all = GeocodeMatch.merged(transit, apple, limit: 60)
        let words = Self.words(query)
        let number = houseNumber(in: query)
        let ranked = all.enumerated().map { (rank($0.element, words: words, number: number), $0.offset, $0.element) }
        return Array(ranked.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2).prefix(limit))
    }

    /// Lowercased words without accents; "Straße", "Strasse" and "Str." all become "str", so the
    /// query "Friedrichstraße" matches the Berlin stop "S+U Friedrichstr. Bhf" (#112).
    static func words(_ s: String) -> [String] {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "ß", with: "ss")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .map { $0.hasSuffix("strasse") ? String($0.dropLast(4)) : $0 }
            .filter { $0.count >= 3 }
    }

    /// Farther than this from where the search is anchored, a hit is in another town (#112: "Torstr"
    /// in Berlin listed the stops in Ulm, Lübeck and Merzig first).
    static let farDistance: Double = 40_000

    /// The hit lies far from `near` (never when there is no anchor).
    static func isFar(_ m: GeocodeMatch, from near: LatLon?) -> Bool {
        guard let near, near.isValidCoordinate else { return false }
        return near.distance(to: LatLon(lat: m.lat, lon: m.lon)) > farDistance
    }

    /// Where the search is anchored: the position, else Home, Work or another saved place, so a
    /// search without location access (setting Home in onboarding) still prefers your town.
    static func anchor(location: LatLon?, saved: [LatLon]) -> LatLon? {
        if let location, location.isValidCoordinate { return location }
        return saved.first { $0.isValidCoordinate }
    }

    /// The query with "straße"/"strasse" written "str." as many timetables name their stops
    /// ("Friedrichstraße" → "Friedrichstr."); nil when there is nothing to shorten.
    static func abbreviated(_ text: String) -> String? {
        let pattern = "(?i)(stra(ß|ss)e)(?=$|[^\\p{L}])"
        let short = text.replacingOccurrences(of: pattern, with: "str.", options: .regularExpression)
        return short == text ? nil : short
    }

    /// The stops found under the short spelling after the first answer, without repeating a place.
    static func adding(_ extra: [GeocodeMatch], to list: [GeocodeMatch]) -> [GeocodeMatch] {
        var seen = Set(list.map(\.id))
        return list + extra.filter { seen.insert($0.id).inserted }
    }
}

/// Stop IDs for the start and destination of a route search, where they are stops (see `TransitousClient.plan`).
struct PlanStops: Hashable, Sendable {
    /// A stop the routes must pass through (wish #35, MOTIS `via`), and how long to stay there at least
    /// (`viaMinimumStay`, minutes; 0 = riding through counts).
    struct Via: Hashable, Sendable {
        var stopId: String
        var stay = 0
    }

    /// MOTIS `/plan` takes at most two via stops.
    static let maxVias = 2

    var from: String?
    var to: String?
    /// The stops in between, in the order they are passed.
    var vias: [Via] = []
    static let none = PlanStops(from: nil, to: nil)

    init(from: String?, to: String?, vias: [Via] = []) {
        self.from = from
        self.to = to
        self.vias = vias
    }

    /// One stop in between (or none).
    init(from: String?, to: String?, via: String?, viaStay: Int = 0) {
        self.init(from: from, to: to, vias: via.map { [Via(stopId: $0, stay: viaStay)] } ?? [])
    }

    /// The first stop in between, if any.
    var via: String? { vias.first?.stopId }
    var isEmpty: Bool { from == nil && to == nil }
    /// Start and destination by their coordinates, the stops in between kept.
    var viaOnly: PlanStops { PlanStops(from: nil, to: nil, vias: vias) }
    /// Cycling or driving to the first stop starts at a front door, not at a platform: no start stop then.
    func forFirstMile(_ mode: FirstMile) -> PlanStops {
        mode == .walk ? self : PlanStops(from: nil, to: to, vias: vias)
    }
}


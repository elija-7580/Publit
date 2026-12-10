import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct APIError: LocalizedError {
    let message: String
    /// The server code behind the message, when it came from one (`TransitGraphMapping.error(for:)`); read by
    /// `ApiMessages.textOr(for:screenGeneric:)`.
    var code: String? = nil
    var errorDescription: String? { message }
}

/// Publit's client for the map (TransitGraphAPI). The name is kept while the callers use it; it is backed by TransitGraph,
/// not by Transitous (09.12.2026, as on the `sherlane-backend` branch and in the Android app). Every call goes to the map
/// through `TransitGraphClient.shared`, with no session and no account. No other server is asked, and a failed call is an
/// error the screen shows, never another server's answer.
///
/// Where a screen asks for something no route of the map gives yet, the call throws an `APIError` that says so. It never
/// answers "nothing found" in its place.
final class TransitousClient: @unchecked Sendable {
    static let shared = TransitousClient()

    private let mapApi: TransitGraphClient
    let cache: ResponseCache
    let decoder: JSONDecoder
    private let mapStopCache = MapStopCache()
    private let lock = NSLock()
    /// The last nearby board per modes filter, for an instant first screen.
    private var lastBoards: [String: (response: StopTimesResponse, center: LatLon, date: Date)] = [:]
    /// Routes planned in this run, by id: a refresh by id (`refresh(itineraryId:)`) finds the route it is asked about here.
    private var knownRoutes: [String: Itinerary] = [:]
    /// The ids of `knownRoutes`, oldest first.
    private var knownRouteOrder: [String] = []
    /// One download for identical requests that overlap (two screens or a quick reload asking for the same board).
    private let running = RequestCoalescer()
    /// The downloaded offline timetables (the app sets them at launch; the watch and widgets have none). Asked only when a
    /// board got no answer and the phone is really offline (`OfflineDecision`).
    private var offlineBoards: (any OfflineBoards)?

    /// Lets the boards fall back to the downloaded offline timetables (`OfflineTimetable`, set by the app at launch).
    func useOfflineBoards(_ boards: (any OfflineBoards)?) { withLock { offlineBoards = boards } }

    /// A nearby board reads this many stations, the nearest first.
    static let nearbyStationLimit = 5
    /// Routes kept for `refresh(itineraryId:)` at most; the oldest go first.
    static let knownRouteLimit = 300

    init(map: TransitGraphClient = .shared, cache: ResponseCache = ResponseCache()) {
        mapApi = map
        self.cache = cache
        decoder = TransitousClient.makeDecoder()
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

    // MARK: Endpoints

    /// Places and stops for a search text (`search`), biased towards `near` (to about 1 km) when given.
    /// - Parameter type: `STOP`, `ADDRESS` or `PLACE` to keep only those; nil for everything.
    /// `language` is not sent: the map answers with the names it holds.
    func geocode(_ text: String, near: LatLon?, type: String? = nil,
                 language: String? = Locale.current.language.languageCode?.identifier) async throws -> [GeocodeMatch] {
        var query = [URLQueryItem(name: "q", value: text)]
        if let near {
            query.append(URLQueryItem(name: "lat", value: LatLon.format(near.lat, 2)))
            query.append(URLQueryItem(name: "lon", value: LatLon.format(near.lon, 2)))
        }
        let answer = try await get("search", query, cache: .search)
        let search = try TransitGraphMapping.decodeWire(TransitGraphMapping.SearchWire.self, answer.data, decoder: decoder)
        let matches = try TransitGraphMapping.geocodes(search, decoder: decoder)
        return Array(matches.filter { type == nil || $0.type == type }.prefix(15))
    }

    /// A rider's pick of a search row (`POST search/pick`), so the map's search learns which place a text means.
    /// Fire-and-forget: the map answers 204 whether or not it counted anything; nothing waits for it, it is never retried,
    /// and a failure is ignored. The body is `SearchPick`: the typed text, the place, and this run's caller only. (Generic, so
    /// the widget and watch targets, which share this file, need not carry `SearchPick`.)
    func sendSearchPick<Pick: Encodable & Sendable>(_ pick: Pick) {
        guard let json = try? JSONEncoder().encode(pick) else { return }
        let map = mapApi
        Task.detached(priority: .utility) { _ = try? await map.postAnswer("search/pick", json: json) }
    }

    /// Walking limits for the first and last leg and for walk-only routes (seconds). The map sets its own walk limits;
    /// these are kept for the request helpers below and the wider search steps (`Reach.walkSteps`).
    static let walkLimits = (prePost: 1800, direct: 3600)
    /// Second attempt when nothing was found; further steps in `Reach.walkSteps`.
    static var widerWalkLimit: Int { Reach.walkSteps[1] }

    /// Routes (`POST plan`). Start and destination are sent as their coordinates; `maxWalk` and the stop ids in `stops`
    /// are not sent (the map plans its own walks from the coordinates). The next vehicles per ride (`legAlternatives`)
    /// are not in the map's answer. The "most changes" limit is applied here, after the answer.
    ///
    /// Later routes (`pageCursor`), stops in between, own bike on board and Bike or Park & Ride have no route of the map
    /// yet: asking for them throws, never answers without them.
    func plan(from: LatLon, to: LatLon, time: Date?, arriveBy: Bool, pageCursor: String? = nil,
              maxWalk: Int = TransitousClient.walkLimits.prePost, options: RouteOptions = RouteOptions(),
              stops: PlanStops = .none, legAlternatives: Bool? = nil) async throws -> PlanResponse {
        if pageCursor != nil { throw APIError(message: L10n.t("No more routes to show.")) }
        if !stops.vias.isEmpty { throw APIError(message: L10n.t("Stops in between are not available yet.")) }
        if options.bikeAlong { throw APIError(message: L10n.t("Bike on board is not available yet.")) }
        if options.firstMile != .walk { throw APIError(message: L10n.t("Park and ride is not available yet.")) }

        let body = try JSONSerialization.data(withJSONObject: Self.planBody(from: from, to: to, time: time, arriveBy: arriveBy, options: options),
                                              options: [.sortedKeys])
        // "Now" searches change by the minute; planned ones can be reused a little longer.
        let answer = try await post("plan", json: body, query: [Self.aiActs], cache: CachePolicy(maxAge: time == nil ? 20 : 60, persist: true))
        var itineraries = try TransitGraphMapping.itineraries(answer.data, decoder: decoder)
        if let most = options.maxTransfers { itineraries = itineraries.filter { $0.transfers <= most } }
        // The map says when a list is not the whole answer (a leg it could not plan, a cap it reached).
        let partial = answer.headers["x-plan-partial"] == "true" || answer.headers["x-plan-truncated"] != nil
        let response = PlanResponse(direct: [], itineraries: itineraries, previousPageCursor: nil, nextPageCursor: nil,
                                    partial: partial ? true : nil)
        let usable = Self.usable(response, from: from, to: to, options: options)
        remember(usable.itineraries)
        return usable
    }

    /// The map's plan request (`PlanRequest`). Shared bikes and scooters are asked only when the rider picked them.
    static func planBody(from: LatLon, to: LatLon, time: Date?, arriveBy: Bool, options: RouteOptions) -> [String: Any] {
        var body: [String: Any] = [
            "fromLat": from.lat,
            "fromLon": from.lon,
            "toLat": to.lat,
            "toLon": to.lon,
            "arriveBy": arriveBy,
            "wheelchair": options.wheelchair,
            "includeSharedMobility": options.sharing,
        ]
        // Without a time the map plans from now.
        if let time { body["departAt"] = DateParsing.format(time) }
        let modes = (options.transitModesValue ?? "").split(separator: ",").map { String($0) }.filter { !$0.isEmpty }
        if !modes.isEmpty { body["transitModes"] = modes }
        return body
    }

    /// Dec 2026, "requests time out, planning got slow": the next vehicles per ride made every MOTIS answer nearly three
    /// times as large, so only a search leaving within `legAlternativesWindow` asked for them. The map sends none; the
    /// rule stays for the request shapes below and their tests.
    static let legAlternativesWindow: TimeInterval = 2 * 3600

    static func wantsLegAlternatives(time: Date?, now: Date = Date()) -> Bool {
        guard let time else { return true }
        return time.timeIntervalSince(now) < legAlternativesWindow
    }

    /// The server's answer without what must never be listed: routes that run the wrong way round
    /// (`Itinerary.runsBackwards`) and, with own tickets, rides they do not cover. Paging cursors stay.
    /// The line of each ride comes without the server's detours over other tracks (`LegShape`, #114).
    static func usable(_ res: PlanResponse, from: LatLon, to: LatLon, options: RouteOptions = RouteOptions()) -> PlanResponse {
        var list = res.itineraries.facing(from: from, to: to)
        if options.filtersRides { list = list.filter(options.allows) }
        return res.replacingItineraries(list.map { $0.tidyingShapes() })
    }

    /// The MOTIS query of a route search. Nothing sends it since the map took over (09.12.2026); it is kept with its
    /// tests as the record of what each option asked of the router.
    static func planQuery(from: LatLon, to: LatLon, time: Date?, arriveBy: Bool,
                          pageCursor: String? = nil, maxWalk: Int = walkLimits.prePost,
                          options: RouteOptions = RouteOptions(),
                          smart: SmartRouting.Request = .current, stops: PlanStops = .none,
                          legAlternatives: Bool = true) -> [URLQueryItem] {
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
        q += smart.queryItems(arriveBy: arriveBy, legAlternatives: legAlternatives)
        return q
    }

    /// "Anywhere within N km" (#223) needs a search the map does not offer yet.
    func planArea(from: LatLon, to: LatLon, time: Date?, arriveBy: Bool, legs: AreaPlan.StreetLegs,
                  options: RouteOptions = RouteOptions()) async throws -> PlanResponse {
        throw APIError(message: L10n.t("Routes from anywhere nearby are not available yet."))
    }

    /// Cycling or driving the whole way, for the comparison under the routes: the map does not route on the streets alone.
    func streetRoutes(from: LatLon, to: LatLon, time: Date?, arriveBy: Bool, mode: String) async throws -> [Itinerary] {
        throw APIError(message: L10n.t("Cycling and driving routes are not available yet."))
    }

    /// The MOTIS query of a whole-way bike or car route. Nothing sends it since the map took over; kept with its tests.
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

    /// Fresh live state of a route planned in this run, by the id the plan gave it (`refresh(itinerary:)`). A ride started
    /// from a vehicle (`OnBoardPlan`) is cut again out of that vehicle's trip as read now. A route from before a restart says
    /// so; it is never answered with the old times.
    func refresh(itineraryId: String) async throws -> Itinerary {
        if let ride = OnBoardPlan.parseRide(itineraryId) {
            let trip = try await trip(id: ride.tripId)
            guard let cut = OnBoardPlan.refreshed(itineraryId, trip: trip) else { throw RouteBuilder.NoLongerTheSame() }
            return cut
        }
        guard let planned = withLock({ knownRoutes[itineraryId] }) else {
            throw APIError(message: L10n.t("This route is no longer known. Plan it again."))
        }
        return try await refresh(itinerary: planned)
    }

    /// The MOTIS refresh query. Nothing sends it since the map took over; kept with its tests.
    static func refreshQuery(itineraryId: String, smart: Bool = SmartRouting.isEnabled) -> [URLQueryItem] {
        var q = [URLQueryItem(name: "itineraryId", value: itineraryId), URLQueryItem(name: "withFares", value: "false")]
        if smart { q.append(URLQueryItem(name: "numLegAlternatives", value: "2")) }
        return q
    }

    /// The most legs `journeys/status` checks in one call (the map refuses more).
    static let statusLegLimit = 20

    /// Live status of a route's transit legs (`journeys/status`): cancellations and estimated times. A leg without its
    /// operator or trip id cannot be asked, and keeps its times. The answer lists the legs asked, in order, so each leg is
    /// matched by its position in its own call (at most `statusLegLimit` legs per call).
    func refresh(itinerary: Itinerary) async throws -> Itinerary {
        let asked = Self.askedLegs(itinerary)
        var current = itinerary
        for start in stride(from: 0, to: asked.count, by: Self.statusLegLimit) {
            let chunk = Array(asked[start..<Swift.min(start + Self.statusLegLimit, asked.count)])
            let legs = chunk.map { Self.statusRequest(current.legs[$0]) }
            let body = try JSONSerialization.data(withJSONObject: ["legs": legs], options: [.sortedKeys])
            let answer = try await post("journeys/status", json: body, query: [Self.aiActs], cache: .noStore)
            current = try TransitGraphMapping.applyStatus(answer.data, to: current, asked: chunk, decoder: decoder)
        }
        return current
    }

    /// The indices of the transit legs the map can check: an operator and a trip id on the leg.
    static func askedLegs(_ itinerary: Itinerary) -> [Int] {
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

    /// Stations inside a map rectangle, for the station map: `stations?format=geojson`, the list TransitGraph's map page
    /// reads, with every kind of transport at each station and its station type (up to the map's 5,000), read round the
    /// rectangle's centre and kept inside it. `zoom` is not sent. Until 09.12.2026 the paged list (500 stations, only the
    /// main kind) was read, so a train and bus station showed one symbol.
    func mapStops(min: LatLon, max: LatLon, zoom: Int) async throws -> [MapStop] {
        if let cached = mapStopCache.covering(min: min, max: max, zoom: zoom) { return cached }
        var query = Self.areaQuery(min: min, max: max, slackKm: Self.geoJsonCentreSlackKm)
        query.insert(URLQueryItem(name: "format", value: "geojson"), at: 0)
        let answer = try await get("stations", query, cache: .search)
        let collection = try TransitGraphMapping.decodeWire(TransitGraphMapping.StationsGeoJsonWire.self, answer.data, decoder: decoder)
        if collection.truncated { HangLog.shared.note("map stations: the map's 5,000-station limit cut the list") }
        let stops = TransitGraphMapping.mapStops(geoJson: collection).filter { stop in
            stop.coordinate.isValidCoordinate && Self.inBox(stop.coordinate, min: min, max: max)
        }
        mapStopCache.store(stops, min: min, max: max, zoom: zoom)
        return stops
    }

    /// Departures around a point, from the nearest stations (`stations`, then each station's board, in parallel).
    /// `radius` is metres. The first `nearbyStationLimit` stations are read; each board is cut to `count`, and the rows are
    /// sorted by departure time. A board that fails leaves its station out; all of them failing is an error.
    /// - Parameter modes: only these modes (`ModeFilter.apiValue`); nil for all.
    func departures(near center: LatLon, radius: Int, count: Int, modes: String? = nil) async throws -> StopTimesResponse {
        let board: StopTimesResponse
        do {
            board = try await nearbyBoard(center: center, radius: radius, count: count, from: nil, to: nil, modes: modes)
        } catch {
            return Self.boardFiltered(try await offlineBoard(after: error) { try await $0.nearby(center: center, radius: radius, count: count) },
                                      modes: modes)
        }
        withLock { lastBoards[modes ?? ""] = (board, center, Date()) }
        return board
    }

    /// Departures at a saved stop: `stations/{id}/departures` for the stop's number or permanent id
    /// (`stationKey(fromSaved:)`). The board holds every platform of the station, so `radius` is not sent. A stop id from
    /// the old routing service is refused with a message, never read as another station.
    func departures(stopId: String, count: Int, radius: Int? = nil, modes: String? = nil) async throws -> StopTimesResponse {
        do {
            let station = try await savedStation(stopId)
            let board = try await boardOf(station: station, count: count, from: nil, to: nil, cache: .live)
            return Self.boardFiltered(board, modes: modes)
        } catch {
            return Self.boardFiltered(try await offlineBoard(after: error) { try await $0.board(stopId: stopId, from: Date(), count: count, window: nil) },
                                      modes: modes)
        }
    }

    /// A board from the downloaded timetables after `failure`. Only when no answer came at all and the phone is really
    /// offline (`OfflineDecision`): otherwise the failure itself is thrown, and the screen shows it with Retry. Offline, a stop
    /// no pack holds says so, never an empty list.
    private func offlineBoard(after failure: Error,
                              _ read: @Sendable (any OfflineBoards) async throws -> StopTimesResponse?) async throws -> StopTimesResponse {
        let noAnswer = Self.isOffline(failure) || (failure as? APIError)?.code == ApiProblem.networkCode
        guard noAnswer, let boards = withLock({ offlineBoards }) else { throw failure }
        let deviceOffline = await boards.deviceOffline()
        guard OfflineDecision.board(failedWithoutAnswer: true, deviceOffline: deviceOffline, packHolds: true) != .showError else { throw failure }
        let answer = try await read(boards)
        switch OfflineDecision.board(failedWithoutAnswer: true, deviceOffline: deviceOffline, packHolds: answer != nil) {
        case .usePack: return answer!
        case .noPack: throw APIError(message: L10n.t("No offline map for this area. Download one in Settings → Data → Offline maps."))
        case .showError: throw failure
        }
    }

    /// Departures over a time span, e.g. a whole day for a line timetable or the lines around a place.
    /// - Parameters:
    ///   - window: seconds from `time`; the board is asked from `time` to `time + window`.
    ///   - modes: only these modes.
    func departures(stopId: String? = nil, center: LatLon? = nil, radius: Int? = nil, time: Date, window: Int,
                    modes: String? = nil, count: Int = 20, maxAge: TimeInterval) async throws -> StopTimesResponse {
        let to = time.addingTimeInterval(TimeInterval(window))
        if let stopId {
            let station = try await savedStation(stopId)
            // Departures are never kept on disk: offline, the downloaded timetables answer instead (10.12.2026).
            let board = try await boardOf(station: station, count: count, from: time, to: to,
                                          cache: CachePolicy(maxAge: maxAge, persist: false))
            return Self.boardFiltered(board, modes: modes)
        }
        guard let center else { throw APIError(message: L10n.t("This stop's timetable is not available right now.")) }
        return try await nearbyBoard(center: center, radius: radius ?? 500, count: count, from: time, to: to, modes: modes)
    }

    /// The live vehicles in a map rectangle (`realtime/vehicles`, the box of all four bounds, rounded to hundredths as the
    /// map page rounds them), each at the position the map last reported. The answer has no shapes and no next stop, so a
    /// vehicle is drawn where it was reported and never moved along a route. A failed call is an error the caller shows;
    /// an empty answer is an empty list.
    func mapTrips(min: LatLon, max: LatLon) async throws -> [LiveVehicle] {
        let query = [
            URLQueryItem(name: "minLat", value: Self.hundredths(Swift.min(min.lat, max.lat))),
            URLQueryItem(name: "minLon", value: Self.hundredths(Swift.min(min.lon, max.lon))),
            URLQueryItem(name: "maxLat", value: Self.hundredths(Swift.max(min.lat, max.lat))),
            URLQueryItem(name: "maxLon", value: Self.hundredths(Swift.max(min.lon, max.lon))),
        ]
        let answer = try await get("realtime/vehicles", query, cache: CachePolicy(maxAge: 15, persist: false))
        return try TransitGraphMapping.liveVehicles(answer.data, decoder: decoder)
    }

    /// A coordinate rounded to hundredths, as text (the map page's own rounding of its box).
    static func hundredths(_ value: Double) -> String {
        LatLon.format((value * 100).rounded() / 100, 2)
    }

    /// Bike and scooter sharing stations and free vehicles in a map rectangle (`mobility/stations`, `mobility/vehicles`).
    func rentals(min: LatLon, max: LatLon) async throws -> RentalsResponse {
        let query = Self.areaQuery(min: min, max: max)
        let policy = CachePolicy(maxAge: 60, persist: false)
        async let stationsAnswer = get("mobility/stations", query, cache: policy)
        async let vehiclesAnswer = get("mobility/vehicles", query, cache: policy)
        let stationsData = try await stationsAnswer.data
        // Free vehicles are a second call: its failure leaves the docks standing (10.12.2026; one failing call used to drop both).
        let vehiclesData = try? await vehiclesAnswer.data
        let stations: [TransitGraphMapping.MobilityStationWire]
        if let bare = try? decoder.decode([TransitGraphMapping.MobilityStationWire].self, from: stationsData) {
            stations = bare
        } else {
            stations = try TransitGraphMapping.decodeWire(TransitGraphMapping.PagedMobilityWire.self, stationsData, decoder: decoder).data
        }
        let vehicles = vehiclesData.flatMap {
            try? TransitGraphMapping.decodeWire([TransitGraphMapping.MobilityVehicleWire].self, $0, decoder: decoder)
        } ?? []
        return try TransitGraphMapping.rentals(
            stations.filter { Self.inBox(LatLon(lat: $0.latitude, lon: $0.longitude), min: min, max: max) },
            vehicles: vehicles.filter { vehicle in
                guard let lat = vehicle.latitude, let lon = vehicle.longitude else { return false }
                return Self.inBox(LatLon(lat: lat, lon: lon), min: min, max: max)
            },
            decoder: decoder)
    }

    /// The live counts of saved docks by their durable keys (`mobility/stations/live`, 1 to 50 keys), one answer per key. Asked
    /// straight from the map every time: no cached or offline copy stands in for a live count (10.12.2026, saved docks). A 404
    /// here is a missing route, not a missing dock, so it is a failure, never "gone".
    func dockLive(keys: [String]) async throws -> [DockLiveWire] {
        guard let data = try await direct("mobility/stations/live", [URLQueryItem(name: "keys", value: keys.joined(separator: ","))]) else {
            throw APIError(message: L10n.t("Couldn't load this dock."))
        }
        return try TransitGraphMapping.decodeWire([DockLiveWire].self, data, decoder: decoder)
    }

    /// A dock's recorded history (`mobility/stations/{id}/history`), or nil when the map has no such dock (404).
    func dockHistory(id: Int) async throws -> DockHistoryWire? {
        guard let data = try await direct("mobility/stations/\(id)/history", []) else { return nil }
        return try TransitGraphMapping.decodeWire(DockHistoryWire.self, data, decoder: decoder)
    }

    /// The durable key of a dock tapped on the station map, which the box list does not carry: the area's docks as the map
    /// page reads them (`mobility/stations?format=geojson`, 2 km round the dock, which covers the server's rounded centre),
    /// matched by the dock's GBFS id and, when two operators share it, its name. Nil when no single dock fits.
    func dockKey(stationId: String, name: String, at: LatLon) async throws -> String? {
        let query = [URLQueryItem(name: "format", value: "geojson"),
                     URLQueryItem(name: "lat", value: LatLon.format(at.lat, 6)),
                     URLQueryItem(name: "lon", value: LatLon.format(at.lon, 6)),
                     URLQueryItem(name: "radiusKm", value: "2")]
        guard let data = try await direct("mobility/stations", query) else { return nil }
        let collection = try TransitGraphMapping.decodeWire(DocksGeoJsonWire.self, data, decoder: decoder)
        return DockKeys.match(collection.features, stationId: stationId, name: name)?.dockKey
    }

    // MARK: Notices (10.12.2026)

    /// The notices of the agencies serving a station (`stations/{id}/notices`, by the station's number; a saved permanent id
    /// is read first). Kept two minutes in memory, never on disk: a failure is thrown for the screen to say, never an old copy.
    /// Empty when no agency has anything to say there.
    func stationNotices(stopId: String) async throws -> [NoticeGroup] {
        let station = try await savedStation(stopId)
        let answer = try await get("stations/\(station.id)/notices", [], cache: CachePolicy(maxAge: 120, persist: false))
        let wire = try TransitGraphMapping.decodeWire([TransitGraphMapping.AgencyNoticesWire].self, answer.data, decoder: decoder)
        return TransitGraphMapping.noticeGroups(wire)
    }

    /// An agency's whole notice list (`operator-notices/{operatorGlobalId}`). An agency the map does not know says so.
    func agencyNotices(operatorGlobalId: String) async throws -> AgencyNoticeList {
        do {
            let path = "operator-notices/\(Self.pathSegment(operatorGlobalId))"
            let api = mapApi
            // Diagnostics name the request type only, never the agency's id.
            let answer = try await ask("GET " + path + "?", kind: "operator-notices", policy: CachePolicy(maxAge: 120, persist: false)) {
                try await api.getAnswer(path, query: [])
            }
            let wire = try TransitGraphMapping.decodeWire(TransitGraphMapping.AgencyNoticeListWire.self, answer.data, decoder: decoder)
            return TransitGraphMapping.agencyNoticeList(wire, asked: operatorGlobalId)
        } catch let error as APIError where error.code == "OPERATOR_NOT_FOUND" {
            throw APIError(message: L10n.t("This agency is no longer on the map."), code: error.code)
        }
    }

    /// The general events (roadworks, rail works, weather, airports, ports) within `radiusKm` of a point (`general-events`, 1 to
    /// 50 km). Warnings only: nothing here changes a departure.
    func generalEvents(near center: LatLon, radiusKm: Double) async throws -> [RideNote] {
        let radius = Swift.min(50, Swift.max(1, radiusKm))
        let query = [URLQueryItem(name: "lat", value: LatLon.format(center.lat, 5)),
                     URLQueryItem(name: "lon", value: LatLon.format(center.lon, 5)),
                     URLQueryItem(name: "radiusKm", value: LatLon.format(radius, 1))]
        let answer = try await get("general-events", query, cache: CachePolicy(maxAge: 300, persist: false))
        let wire = try TransitGraphMapping.decodeWire(TransitGraphMapping.GeneralEventsWire.self, answer.data, decoder: decoder)
        return TransitGraphMapping.generalEventNotes(wire)
    }

    /// The stops notices change within `radiusKm` of a point (`notices/effects`, 1 to 50 km; the map's notice layer, UI
    /// rework step 9). Kept half a minute in memory, never on disk: a failure is thrown for the map to say, never an old copy,
    /// so an undone notice leaves at the next load.
    func noticeEffects(near center: LatLon, radiusKm: Double) async throws -> NoticeEffects {
        let radius = Swift.min(50, Swift.max(1, radiusKm))
        let query = [URLQueryItem(name: "lat", value: LatLon.format(center.lat, 5)),
                     URLQueryItem(name: "lon", value: LatLon.format(center.lon, 5)),
                     URLQueryItem(name: "radiusKm", value: LatLon.format(radius, 1))]
        let answer = try await get("notices/effects", query, cache: CachePolicy(maxAge: 30, persist: false))
        let wire = try TransitGraphMapping.decodeWire(TransitGraphMapping.NoticeEffectsWire.self, answer.data, decoder: decoder)
        return TransitGraphMapping.noticeEffects(wire)
    }

    /// One GET to the map without the response cache; nil for a 404, any other refusal as the rider's words.
    private func direct(_ path: String, _ query: [URLQueryItem]) async throws -> Data? {
        do {
            return try await mapApi.getAnswer(path, query: query).data
        } catch let problem as ApiProblem {
            if problem.status == 404 { return nil }
            HangLog.shared.error("request docks", problem)
            throw TransitGraphMapping.error(for: problem)
        }
    }

    /// A ride's whole trip as one transit leg, by its id. A `veh:` id (`vehicleTripId`) is a live vehicle, read from
    /// `realtime/vehicles/{feedId}/{vehicleId}/trip`. A planned leg's MOTIS trip id is read from `realtime/rides?tripId=`
    /// with its live estimates. Any other id (the old routing service's) is refused; a timetable that no longer holds the
    /// trip says so.
    func trip(id: String) async throws -> Itinerary {
        if id.hasPrefix(Self.vehiclePrefix) {
            guard let vehicle = Self.vehicleKey(id) else {
                throw APIError(message: L10n.t("This ride can't be followed by its old id. Start it again."))
            }
            let path = "realtime/vehicles/\(Self.pathSegment(vehicle.feedId))/\(Self.pathSegment(vehicle.vehicleId))/trip"
            let answer = try await get(path, [Self.aiActs], cache: CachePolicy(maxAge: 15, persist: true))
            return try await tripFrom(answer.data, id: id, ride: false)
        }
        guard Self.isMotisTripId(id) else {
            throw APIError(message: L10n.t("This ride can't be followed by its old id. Start it again."))
        }
        let answer = try await get("realtime/rides", [URLQueryItem(name: "tripId", value: id), Self.aiActs],
                                   cache: CachePolicy(maxAge: 15, persist: true))
        return try await tripFrom(answer.data, id: id, ride: true)
    }

    /// One `VehicleTripResponse` as a ride, its stations read from the map.
    private func tripFrom(_ data: Data, id: String, ride: Bool) async throws -> Itinerary {
        let ids = try TransitGraphMapping.vehicleTripStationIds(data, decoder: decoder, ride: ride)
        let stations = try await stationsById(ids)
        return try TransitGraphMapping.vehicleTrip(data, id: id, stations: stations, decoder: decoder, ride: ride).tidyingShapes()
    }

    private static let vehiclePrefix = "veh:"

    /// The trip id of a live vehicle, which `trip(id:)` reads back.
    static func vehicleTripId(feedId: String, vehicleId: String) -> String { "\(vehiclePrefix)\(feedId):\(vehicleId)" }

    /// The feed and vehicle of a `vehicleTripId`; nil for any other id. The feed id ends at its first colon, the vehicle id is the rest.
    static func vehicleKey(_ id: String) -> (feedId: String, vehicleId: String)? {
        guard id.hasPrefix(vehiclePrefix) else { return nil }
        let rest = id.dropFirst(vehiclePrefix.count)
        guard let colon = rest.firstIndex(of: ":") else { return nil }
        let feedId = String(rest[..<colon])
        let vehicleId = String(rest[rest.index(after: colon)...])
        guard !feedId.isEmpty, !vehicleId.isEmpty else { return nil }
        return (feedId, vehicleId)
    }

    /// A trip id of the map's router: a MOTIS trip id (`YYYYMMDD_HH:MM_{tag}_{version}:{trip}`), the form a planned leg carries.
    static func isMotisTripId(_ id: String) -> Bool {
        id.range(of: #"^\d{8}_\d{2}:\d{2}_.+:.+$"#, options: .regularExpression) != nil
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

    /// An answer's body and its response headers (lower-cased names), as kept in the cache.
    private struct Answer: Codable {
        let data: Data
        let headers: [String: String]
    }

    private func get(_ path: String, _ query: [URLQueryItem], cache policy: CachePolicy) async throws -> (data: Data, headers: [String: String]) {
        let key = "GET " + path + "?" + query.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&")
        let api = mapApi
        return try await ask(key, kind: Self.requestKind(path), policy: policy) { try await api.getAnswer(path, query: query) }
    }

    private func post(_ path: String, json: Data, query: [URLQueryItem] = [], cache policy: CachePolicy) async throws
        -> (data: Data, headers: [String: String]) {
        let address = query.isEmpty ? path : path + "?" + query.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&")
        let key = "POST " + address + " " + (String(data: json, encoding: .utf8) ?? "")
        let api = mapApi
        return try await ask(key, kind: Self.requestKind(path), policy: policy) { try await api.postAnswer(path, json: json, query: query) }
    }

    /// `aiacts=1` (owner, 10.12.2026): the map then also applies the cancellations, skips and reductions an AI reading of an
    /// agency's notice caused, marked `AiNotice`. The app shows each with the AI badge, "Read by AI and may be wrong" and a link
    /// to the original notice. Sent on the plan, `journeys/status`, the boards, the vehicle trip and `realtime/rides`.
    static let aiActs = URLQueryItem(name: "aiacts", value: "1")

    /// One call to the map, through the cache. A fresh copy (younger than `policy.maxAge`) is reused; identical calls that
    /// overlap share one download. When no answer came at all (no connection), a saved copy of the same call is offered
    /// with the "Offline" note (`Connectivity`), never in silence; any answer from the map, a refusal included, is shown
    /// as it is. A problem answer becomes the message the screen shows.
    private func ask(_ key: String, kind: String, policy: CachePolicy,
                     _ load: @escaping @Sendable () async throws -> (data: Data, headers: [String: String])) async throws
        -> (data: Data, headers: [String: String]) {
        if let hit = cache.fresh(key, maxAge: policy.maxAge), let answer = try? JSONDecoder().decode(Answer.self, from: hit.data) {
            return (answer.data, answer.headers)
        }
        let trace = PerformanceTrace.begin("Transit request")
        defer { PerformanceTrace.end(trace, "Transit request") }
        let started = Date()
        let blob: Data
        do {
            blob = try await running.run(key) {
                let answer = try await load()
                return (try JSONEncoder().encode(Answer(data: answer.data, headers: answer.headers)), 200)
            }.0
        } catch let problem as ApiProblem {
            // Diagnostics: the request type only ("plan", "departures"), never its places or ids.
            HangLog.shared.error("request \(kind)", problem)
            if Self.isOffline(problem), let copy = await offlineCopy(key, policy: policy) { return copy }
            throw TransitGraphMapping.error(for: problem)
        }
        HangLog.shared.note(String(format: "net %@ %.1f s", kind, Date().timeIntervalSince(started)))
        guard let answer = try? JSONDecoder().decode(Answer.self, from: blob) else {
            throw APIError(message: L10n.t("Unexpected response from the routing service."))
        }
        if policy.maxAge > 0 || policy.persist {
            // Live answers (fresh for seconds) go to disk at most every two minutes; the offline copy does not need to
            // be newer, and the flash is spared a write on every refresh.
            cache.store(key, data: blob, url: key, persist: policy.persist,
                        diskInterval: policy.maxAge < 600 ? ResponseCache.minDiskInterval : 0)
        }
        await Connectivity.shared.reachedServer()
        return (answer.data, answer.headers)
    }

    /// The saved answer of the same call, when it is recent enough to be worth offering (a day; a week for station and
    /// search data). Its age is shown with it (`Connectivity.servedOffline`).
    private func offlineCopy(_ key: String, policy: CachePolicy) async -> (data: Data, headers: [String: String])? {
        guard policy.persist, let e = cache.stale(key), e.url == key,
              Date().timeIntervalSince(e.date) <= (policy.maxAge >= 3600 ? 7 * 24 * 3600 : 24 * 3600),
              let answer = try? JSONDecoder().decode(Answer.self, from: e.data) else { return nil }
        await Connectivity.shared.servedOffline(from: e.date)
        return (answer.data, answer.headers)
    }

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    /// Keeps the planned routes for `refresh(itineraryId:)`, the oldest dropped past `knownRouteLimit`.
    private func remember(_ routes: [Itinerary]) {
        withLock {
            for route in routes {
                if knownRoutes.updateValue(route, forKey: route.id) == nil { knownRouteOrder.append(route.id) }
            }
            while knownRouteOrder.count > Self.knownRouteLimit {
                knownRoutes[knownRouteOrder.removeFirst()] = nil
            }
        }
    }

    /// How far the GeoJSON list's centre can lie from the one asked for (the map rounds it to two decimals), in km.
    static let geoJsonCentreSlackKm = 0.75

    /// The point and radius (km, at most 50) that cover a rectangle round its centre; `slackKm` widens the radius.
    private static func areaQuery(min: LatLon, max: LatLon, perPage: Int? = nil, slackKm: Double = 0) -> [URLQueryItem] {
        let center = LatLon(lat: (min.lat + max.lat) / 2, lon: (min.lon + max.lon) / 2)
        let radiusKm = Swift.min(50, Swift.max(0.1, center.distance(to: max) / 1000 + slackKm))
        var query = [
            URLQueryItem(name: "lat", value: LatLon.format(center.lat, 5)),
            URLQueryItem(name: "lon", value: LatLon.format(center.lon, 5)),
            URLQueryItem(name: "radiusKm", value: LatLon.format(radiusKm, 3)),
        ]
        if let perPage { query.append(URLQueryItem(name: "perPage", value: String(perPage))) }
        return query
    }

    private static func inBox(_ p: LatLon, min: LatLon, max: LatLon) -> Bool {
        p.lat >= min.lat && p.lat <= max.lat && p.lon >= min.lon && p.lon <= max.lon
    }

    private func nearbyBoard(center: LatLon, radius: Int, count: Int, from: Date?, to: Date?, modes: String?) async throws -> StopTimesResponse {
        let radiusKm = Swift.min(50, Swift.max(0.1, Double(radius) / 1000))
        let query = [
            URLQueryItem(name: "lat", value: LatLon.format(center.lat, 5)),
            URLQueryItem(name: "lon", value: LatLon.format(center.lon, 5)),
            URLQueryItem(name: "radiusKm", value: LatLon.format(radiusKm, 3)),
            URLQueryItem(name: "perPage", value: String(Self.nearbyStationLimit)),
        ]
        let answer = try await get("stations", query, cache: CachePolicy(maxAge: 300, persist: true))
        let page = try TransitGraphMapping.decodeWire(TransitGraphMapping.PagedStationsWire.self, answer.data, decoder: decoder)
        let nearest = Array(page.data
            .sorted { center.distance(to: LatLon(lat: $0.latitude, lon: $0.longitude)) < center.distance(to: LatLon(lat: $1.latitude, lon: $1.longitude)) }
            .prefix(Self.nearbyStationLimit))
        guard !nearest.isEmpty else { return StopTimesResponse(stopTimes: [], place: nil, nextPageCursor: nil) }
        let policy: CachePolicy = from == nil ? .live : CachePolicy(maxAge: 60, persist: false)
        let boards = await withTaskGroup(of: (Int, Result<StopTimesResponse, Error>).self) { group in
            for (index, station) in nearest.enumerated() {
                group.addTask {
                    do { return (index, .success(try await self.boardOf(station: station, count: count, from: from, to: to, cache: policy))) }
                    catch { return (index, .failure(error)) }
                }
            }
            var results: [(Int, Result<StopTimesResponse, Error>)] = []
            for await result in group { results.append(result) }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
        var rows: [StopTime] = []
        var failure: Error?
        var anyRead = false
        for board in boards {
            switch board {
            case .success(let response):
                rows += response.stopTimes
                anyRead = true
            case .failure(let error):
                failure = failure ?? error
            }
        }
        // A board that fails leaves its station out (never shown as "no departures"); all of them failing is the error.
        if !anyRead, let failure { throw failure }
        // Each board is already cut to `count`. The merged rows are not cut again: a station whose departures fell
        // behind a busier one's would otherwise be listed as having none.
        let sorted = Self.filtered(rows, modes: modes).sorted { $0.departureTime < $1.departureTime }
        return StopTimesResponse(stopTimes: sorted, place: nil, nextPageCursor: nil)
    }

    /// One station's board (`stations/{id}/departures`), read in the zone the board names.
    private func boardOf(station: TransitGraphMapping.StationWire, count: Int, from: Date?, to: Date?,
                         cache policy: CachePolicy) async throws -> StopTimesResponse {
        var query = [URLQueryItem(name: "count", value: String(Swift.min(Swift.max(count, 1), 100)))]
        if let from { query.append(URLQueryItem(name: "from", value: DateParsing.format(from))) }
        if let to { query.append(URLQueryItem(name: "to", value: DateParsing.format(to))) }
        query.append(Self.aiActs)
        let answer = try await get("stations/\(station.id)/departures", query, cache: policy)
        let rows = try TransitGraphMapping.decodeWire([TransitGraphMapping.DepartureWire].self, answer.data, decoder: decoder)
        return try TransitGraphMapping.board(rows, station: station, zone: answer.headers["x-board-timezone"], decoder: decoder)
    }

    /// The station a saved stop id names, read from the map (`stations/{id}`, which takes the number or the permanent id).
    private func savedStation(_ stopId: String) async throws -> TransitGraphMapping.StationWire {
        do {
            return try await station(key: try Self.stationKey(fromSaved: stopId))
        } catch let error as APIError where error.code == "NOT_FOUND" {
            throw APIError(message: L10n.t("This stop is no longer on the map. Search for it again."), code: error.code)
        }
    }

    private func station(key: String) async throws -> TransitGraphMapping.StationWire {
        let answer = try await get("stations/\(Self.pathSegment(key))", [], cache: CachePolicy(maxAge: 300, persist: true))
        return try TransitGraphMapping.decodeWire(TransitGraphMapping.StationWire.self, answer.data, decoder: decoder)
    }

    /// The stations of several ids, read in parallel. One that fails fails the whole read: no trip is shown with a missing stop.
    private func stationsById(_ ids: [Int]) async throws -> [Int: TransitGraphMapping.StationWire] {
        try await withThrowingTaskGroup(of: (Int, TransitGraphMapping.StationWire).self,
                                        returning: [Int: TransitGraphMapping.StationWire].self) { group in
            for id in ids {
                group.addTask { (id, try await self.station(key: String(id))) }
            }
            var stations: [Int: TransitGraphMapping.StationWire] = [:]
            for try await (id, station) in group { stations[id] = station }
            return stations
        }
    }

    /// A board with the modes asked for kept (see `filtered`).
    private static func boardFiltered(_ board: StopTimesResponse, modes: String?) -> StopTimesResponse {
        var filteredBoard = StopTimesResponse(stopTimes: filtered(board.stopTimes, modes: modes), place: board.place, nextPageCursor: nil)
        filteredBoard.offlinePack = board.offlinePack
        return filteredBoard
    }

    /// The rows of the modes asked for (MOTIS names, as the app's filters send them); all rows when nil.
    private static func filtered(_ rows: [StopTime], modes: String?) -> [StopTime] {
        guard let modes else { return rows }
        let wanted = Set(modes.split(separator: ",").map { String($0) })
        return rows.filter { wanted.contains($0.mode) }
    }

    static func encodePlus(_ query: String?) -> String? {
        query?.replacingOccurrences(of: "+", with: "%2B")
    }

    /// "stations/12/departures" → "departures": what kind of request, for the diagnostics steps.
    static func requestKind(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    /// Tries once more after `delay` when the connection dropped or the server answered 502–504,
    /// and after `busyDelay` when the server asked to slow down (429).
    /// Not for timeouts: the user has waited long enough by then. The map's calls are made once
    /// (`TransitGraphClient`); this stays with the tests of its rule.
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

    /// No connection (as opposed to a cancelled request or a server answer): no answer came from the map.
    static func isOffline(_ error: Error) -> Bool {
        if let problem = error as? ApiProblem { return problem.status == 0 && problem.code == ApiProblem.networkCode }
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

    /// The map's and Apple's hits in one list. The map's first (it knows the stops), same place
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


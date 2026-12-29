import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct APIError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

private struct ServerError: Decodable { let error: String }

/// Client for the Transitous MOTIS 2 API (https://transitous.org/api/).
///
/// Usage policy: open-source, non-commercial, identifying User-Agent, visible attribution.
final class TransitousClient: @unchecked Sendable {
    static let shared = TransitousClient(base: routerURL)

    /// Transitous, the default router (non-commercial use only).
    static let transitousURL = URL(string: "https://api.transitous.org")!

    /// Publit's own MOTIS server when `PublitRouterURL` is set in Info.plist (see Publit-core/services/routing), else Transitous.
    /// Same engine and API, and the same data set names, so saved stops and trips stay valid.
    static var routerURL: URL {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "PublitRouterURL") as? String)?
            .trimmingCharacters(in: .whitespaces)
        return router(raw) ?? transitousURL
    }

    /// An own router address is used only when it is a complete https URL (an unset build setting stays "$(…)").
    static func router(_ raw: String?) -> URL? {
        guard let raw, !raw.isEmpty, !raw.hasPrefix("$("), let url = URL(string: raw),
              url.scheme == "https", url.host?.isEmpty == false else { return nil }
        return url
    }

    private let base: URL
    /// Asked only while `base` cannot be reached or fails (see `ServerFailover`).
    private let backups: [URL]
    let failover = ServerFailover()
    private let session: URLSession
    /// Same settings with a 45 s idle timeout, for Park & Ride and sharing searches.
    private let slowSession: URLSession
    private let userAgent: String
    let decoder: JSONDecoder
    let cache: ResponseCache
    private let mapStopCache = MapStopCache()
    /// Downloaded timetables: they answer when the server cannot be reached (docs/offline-timetables.md).
    private let offline: OfflineLibrary
    private let patience = OfflinePatience()

    /// The MOTIS project's Europe server: the same engine (and so the same API), the same data
    /// sets and IDs as Transitous, run separately at TU Darmstadt. Saved stops and trips stay valid.
    static let backupServer = URL(string: "https://europe.motis-project.de")!

    init(base: URL = TransitousClient.transitousURL,
         // No fallback by default: Transitous' policy allows apps only on api.transitous.org,
         // not on the servers behind it (*.motis-project.de). `backupServer` stays for tests.
         backups: [URL] = [],
         userAgent: String = AppInfo.userAgent,
         cache: ResponseCache = ResponseCache(),
         offline: OfflineLibrary = .shared) {
        self.offline = offline
        self.base = base
        self.backups = backups
        self.userAgent = userAgent
        self.cache = cache
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        // The idle timeout alone never ends an answer that trickles in (hotel Wi-Fi, a train's hotspot):
        // the spinner would stay for as long as a byte arrives now and then.
        cfg.timeoutIntervalForResource = 90
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        // Responses are kept by `ResponseCache`; a second copy in URLCache would only cost memory and disk.
        cfg.urlCache = nil
        session = URLSession(configuration: cfg)
        let slow = cfg.copy() as! URLSessionConfiguration
        slow.timeoutIntervalForRequest = 45
        slow.timeoutIntervalForResource = 150
        slowSession = URLSession(configuration: slow)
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

    /// - Parameter type: `STOP`, `ADDRESS` or `PLACE` to search only those; nil for everything.
    func geocode(_ text: String, near: LatLon?, type: String? = nil,
                 language: String? = Locale.current.language.languageCode?.identifier) async throws -> [GeocodeMatch] {
        try await get("/api/v1/geocode", geocodeQuery(text, near, type, language), cache: .search)
    }

    /// Synchronous preview while the keyboard debounce runs. Only reuse the exact, still fresh
    /// decoded answer. Never do I/O or start a request here.
    func cachedGeocode(_ text: String, near: LatLon?, type: String? = nil,
                       language: String? = Locale.current.language.languageCode?.identifier) -> [GeocodeMatch]? {
        let key = requestURL("/api/v1/geocode", geocodeQuery(text, near, type, language)).absoluteString
        return cache.fresh(key, maxAge: CachePolicy.search.maxAge)?.decoded as? [GeocodeMatch]
    }

    private func geocodeQuery(_ text: String, _ near: LatLon?, _ type: String?, _ language: String?) -> [URLQueryItem] {
        var q = [URLQueryItem(name: "text", value: text), URLQueryItem(name: "numResults", value: "15")]
        if let type { q.append(URLQueryItem(name: "type", value: type)) }
        if let near {
            q.append(URLQueryItem(name: "place", value: near.coarseAPIValue))
            q.append(URLQueryItem(name: "placeBias", value: "5"))
        }
        if let language { q.append(URLQueryItem(name: "language", value: language)) }
        return q
    }

    /// What lies at a point: nearest addresses and places first (names a `publit://plan` link's coordinates).
    func reverseGeocode(at point: LatLon,
                        language: String? = Locale.current.language.languageCode?.identifier) async throws -> [GeocodeMatch] {
        var q = [URLQueryItem(name: "place", value: String(format: "%.5f,%.5f", point.lat, point.lon))]
        if let language { q.append(URLQueryItem(name: "language", value: language)) }
        return try await get("/api/v1/reverse-geocode", q, cache: .search, timeout: 3)
    }

    /// Walking limits for the first and last leg and for walk-only routes (seconds).
    /// The server default of 15 min drops many real connections, e.g. to airports or
    /// stations at the edge of town; 30 min matches what people actually walk.
    static let walkLimits = (prePost: 1800, direct: 3600)
    /// Second attempt when nothing was found; further steps in `Reach.walkSteps`.
    static var widerWalkLimit: Int { Reach.walkSteps[1] }

    /// - Parameter stops: when start or destination is a stop, route from/to the stop itself. With only its
    ///   coordinates the server adds a walk from the point to the platform ("Walk 43 m" before the train,
    ///   "Walk 5 m, 2 min" after arriving at the station itself). An ID the server does not know (any more,
    ///   e.g. saved before a yearly feed change) or one that finds nothing falls back to the coordinates.
    func plan(from: LatLon, to: LatLon, time: Date?, arriveBy: Bool, pageCursor: String? = nil,
              maxWalk: Int = TransitousClient.walkLimits.prePost, options: RouteOptions = RouteOptions(),
              stops: PlanStops = .none, legAlternatives: Bool? = nil) async throws -> PlanResponse {
        let legAlternatives = legAlternatives ?? Self.wantsLegAlternatives(time: time)
        if !stops.isEmpty {
            do {
                let res = try await planRequest(from: from, to: to, time: time, arriveBy: arriveBy, pageCursor: pageCursor,
                                                maxWalk: maxWalk, options: options, stops: stops, legAlternatives: legAlternatives)
                if !res.itineraries.isEmpty || pageCursor != nil { return res }
            } catch {
                if error is CancellationError || (error as? URLError)?.code == .cancelled { throw error }
            }
            // A cursor belongs to the stop-ID query; the coordinate query starts on its own first page.
            return try await planRequest(from: from, to: to, time: time, arriveBy: arriveBy, pageCursor: nil,
                                         maxWalk: maxWalk, options: options, stops: stops.viaOnly, legAlternatives: legAlternatives)
        }
        return try await planRequest(from: from, to: to, time: time, arriveBy: arriveBy, pageCursor: pageCursor,
                                     maxWalk: maxWalk, options: options, stops: stops.viaOnly, legAlternatives: legAlternatives)
    }

    /// Dec 2026, "requests time out, planning got slow": the next vehicles per ride (`numLegAlternatives`) made every
    /// answer nearly three times as large, and Plan in sections asks several at once. They serve the live trip
    /// (missed change: the next one), so only a search leaving within `legAlternativesWindow` asks for them.
    static let legAlternativesWindow: TimeInterval = 2 * 3600

    static func wantsLegAlternatives(time: Date?, now: Date = Date()) -> Bool {
        guard let time else { return true }
        return time.timeIntervalSince(now) < legAlternativesWindow
    }

    private func planRequest(from: LatLon, to: LatLon, time: Date?, arriveBy: Bool, pageCursor: String?,
                             maxWalk: Int, options: RouteOptions, stops: PlanStops, legAlternatives: Bool) async throws -> PlanResponse {
        // "Now" searches change by the minute; planned ones can be reused a little longer.
        let res: PlanResponse = try await get("/api/v6/plan", Self.planQuery(from: from, to: to, time: time, arriveBy: arriveBy,
                                                     pageCursor: pageCursor, maxWalk: maxWalk, options: options, stops: stops,
                                                     legAlternatives: legAlternatives),
                      cache: CachePolicy(maxAge: time == nil ? 20 : 60, persist: true),
                      timeout: options.isSlowSearch ? 45 : nil)
        // "Arrive by" with slower direct rides: the server adds routes from the destination to the start (#188).
        // Own tickets: rides they do not cover (an IC filed as plain RAIL, a train abroad) come out here.
        let list = Self.usable(res, from: from, to: to, options: options)
        return legAlternatives ? list : list.replacingItineraries(list.itineraries.map(\.withoutAskedAlternatives))
    }

    /// The server's answer without what must never be listed: routes that run the wrong way round
    /// (`Itinerary.runsBackwards`) and, with own tickets, rides they do not cover. Paging cursors stay.
    /// The line of each ride comes without the server's detours over other tracks (`LegShape`, #114).
    static func usable(_ res: PlanResponse, from: LatLon, to: LatLon, options: RouteOptions = RouteOptions()) -> PlanResponse {
        var list = res.itineraries.facing(from: from, to: to)
        if options.filtersRides { list = list.filter(options.allows) }
        let speed = SmartRouting.Request.current.pedestrianSpeed
        return res.replacingItineraries(list.map { TransferTime.natural($0.tidyingShapes(), speed: speed) })
    }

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
            // At least two minutes for every change (`TransferTime`): no bus one timetable minute after the U-Bahn.
            URLQueryItem(name: "minTransferTime", value: String(TransferTime.minimumMinutes)),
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

    /// "Anywhere within N km" (#223): the usual plan search with the area ends' street legs (`AreaPlan.query`).
    func planArea(from: LatLon, to: LatLon, time: Date?, arriveBy: Bool, legs: AreaPlan.StreetLegs,
                  options: RouteOptions = RouteOptions()) async throws -> PlanResponse {
        let alternatives = Self.wantsLegAlternatives(time: time)
        let base = Self.planQuery(from: from, to: to, time: time, arriveBy: arriveBy, options: options, legAlternatives: alternatives)
        let res: PlanResponse = try await get("/api/v6/plan", AreaPlan.query(base, legs: legs),
                                              cache: CachePolicy(maxAge: time == nil ? 20 : 60, persist: true), timeout: 45)
        let list = Self.usable(res, from: from, to: to, options: options)
        return alternatives ? list : list.replacingItineraries(list.itineraries.map(\.withoutAskedAlternatives))
    }

    /// Cycling or driving the whole way, for the comparison under the routes. Without transit
    /// (`transitModes` empty), so the server only routes on the streets. Street routes do not
    /// follow the timetable: they are reused for a quarter of an hour.
    func streetRoutes(from: LatLon, to: LatLon, time: Date?, arriveBy: Bool, mode: String) async throws -> [Itinerary] {
        let query = Self.streetQuery(from: from, to: to, time: time, arriveBy: arriveBy, mode: mode)
        var res: PlanResponse = try await get("/api/v6/plan", query, cache: CachePolicy(maxAge: 900, persist: true))
        // An answer that cannot be true (tester feedback 12.12.2026: 1 min by car for a 15 min drive, right
        // again half an hour later) is asked once more past the cache, and never shown.
        if res.direct.contains(where: { !Self.plausibleStreetRoute($0, from: from, to: to, mode: mode) }) {
            res = try await get("/api/v6/plan", query, cache: .noStore)
        }
        return res.direct.filter { Self.plausibleStreetRoute($0, from: from, to: to, mode: mode) }
    }

    /// No street route is faster door to door than this in a straight line (m/s): 160 km/h by car,
    /// 54 km/h by bike, 14 km/h on foot. Under a kilometre anything goes (rounding, a start snapped to the road).
    static func plausibleStreetRoute(_ it: Itinerary, from: LatLon, to: LatLon, mode: String) -> Bool {
        let metres = from.distance(to: to)
        guard metres > 1_000 else { return true }
        let top: Double = mode == "CAR" ? 45 : mode == "BIKE" ? 15 : 4
        return Double(it.duration) >= metres / top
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

    /// Fresh real-time state of a saved route (same vehicles, current delays and cancellations).
    /// Without fares: they do not change, `TripStore.update` keeps the ones saved with the trip,
    /// and the answer is smaller (this runs every minute or two for a Live Activity).
    func refresh(itineraryId: String) async throws -> Itinerary {
        let fresh: Itinerary = try await get("/api/v6/refresh-itinerary", Self.refreshQuery(itineraryId: itineraryId), cache: .noStore)
        // Where the feed has no live times (Austria, Venice, Stockholm …), other operators' data.
        return await LiveOverlay.apply(TransferTime.natural(fresh.tidyingShapes(), speed: SmartRouting.Request.current.pedestrianSpeed), budget: 3)
    }

    /// With smart routing the next vehicles per ride come with the refresh (searches far ahead and Plan in
    /// sections leave them out, `wantsLegAlternatives`), so a missed change still shows its backup (before,
    /// the first refresh dropped them). About 85 instead of 26 KB compressed for a route with one change.
    static func refreshQuery(itineraryId: String, smart: Bool = SmartRouting.isEnabled) -> [URLQueryItem] {
        var q = [URLQueryItem(name: "itineraryId", value: itineraryId), URLQueryItem(name: "withFares", value: "false")]
        if smart { q.append(URLQueryItem(name: "numLegAlternatives", value: "2")) }
        return q
    }

    /// Stops inside a map rectangle, for the interactive station map.
    func mapStops(min: LatLon, max: LatLon, zoom: Int) async throws -> [MapStop] {
        if let cached = mapStopCache.covering(min: min, max: max, zoom: zoom) { return cached }
        let stops: [MapStop] = try await get("/api/v6/map/stops", [
            URLQueryItem(name: "min", value: min.apiValue),
            URLQueryItem(name: "max", value: max.apiValue),
            URLQueryItem(name: "zoom", value: String(zoom)),
        ], cache: .search)
        let valid = stops.filter { $0.coordinate.isValidCoordinate }
        mapStopCache.store(valid, min: min, max: max, zoom: zoom)
        return valid
    }

    /// - Parameter modes: only these modes (`ModeFilter.apiValue`); nil for all.
    /// - Parameter overlay: false = without the extra live sources; the caller adds them with
    ///   `LiveOverlay.applyInStages`, so the board shows before slow sources answer.
    func departures(near center: LatLon, radius: Int, count: Int, modes: String? = nil, overlay: Bool = true) async throws -> StopTimesResponse {
        var q = [
            URLQueryItem(name: "center", value: center.apiValue),
            URLQueryItem(name: "withAlerts", value: "true"),
            URLQueryItem(name: "radius", value: String(radius)),
            URLQueryItem(name: "n", value: String(count)),
            // The next stops say which way a line goes better than a destination nobody knows.
            URLQueryItem(name: "fetchStops", value: "true"),
        ]
        if let modes { q.append(URLQueryItem(name: "mode", value: modes)) }
        // A filtered board has its own slot: "only trams" must not come back as the full board offline.
        let res: StopTimesResponse = try await get("/api/v6/stoptimes", q,
                                                   cache: CachePolicy(maxAge: 20, persist: true, slot: modes.map { "nearby|\($0)" } ?? "nearby"))
        return overlay && !res.isFromOfflineTimetable ? await LiveOverlay.apply(res) : res
    }

    /// Departures at a stop. `radius` (metres) also includes nearby platforms of the same station.
    /// - Parameter overlay: see `departures(near:)`.
    func departures(stopId: String, count: Int, radius: Int? = nil, modes: String? = nil, overlay: Bool = true) async throws -> StopTimesResponse {
        var q = [
            URLQueryItem(name: "stopId", value: stopId),
            URLQueryItem(name: "n", value: String(count)),
            URLQueryItem(name: "withAlerts", value: "true"),
            URLQueryItem(name: "fetchStops", value: "true"),
        ]
        if let radius { q.append(URLQueryItem(name: "radius", value: String(radius))) }
        if let modes { q.append(URLQueryItem(name: "mode", value: modes)) }
        let res: StopTimesResponse = try await get("/api/v6/stoptimes", q, cache: .live)
        return overlay && !res.isFromOfflineTimetable ? await LiveOverlay.apply(res) : res
    }

    /// Departures over a time span, e.g. a whole day for a line timetable or the lines around a place.
    /// - Parameters:
    ///   - window: seconds from `time`; the server returns every departure in it.
    ///   - modes: only these modes; keeps busy stations' answers small.
    func departures(stopId: String? = nil, center: LatLon? = nil, radius: Int? = nil, time: Date, window: Int,
                    modes: String? = nil, count: Int = 20, maxAge: TimeInterval) async throws -> StopTimesResponse {
        var q: [URLQueryItem] = []
        if let stopId { q.append(URLQueryItem(name: "stopId", value: stopId)) }
        if let center { q.append(URLQueryItem(name: "center", value: center.apiValue)) }
        if let radius { q.append(URLQueryItem(name: "radius", value: String(radius))) }
        q += [
            URLQueryItem(name: "time", value: DateParsing.format(time)),
            URLQueryItem(name: "window", value: String(window)),
            URLQueryItem(name: "n", value: String(count)),
            URLQueryItem(name: "withAlerts", value: "false"),
        ]
        if let modes { q.append(URLQueryItem(name: "mode", value: modes)) }
        return try await get("/api/v6/stoptimes", q, cache: CachePolicy(maxAge: maxAge, persist: maxAge >= 600))
    }

    /// Vehicles running in a map rectangle between `start` and `end`, stop to stop with their shapes.
    /// Answers are a few hundred KB: asked only for what is on screen, a few minutes ahead.
    func mapTrips(min: LatLon, max: LatLon, zoom: Int, start: Date, end: Date) async throws -> [TripSegment] {
        do {
            return try await mapTripsOnce(min: min, max: max, zoom: zoom, start: start, end: end)
        } catch let e as APIError where Self.isTooManyTrips(e) {
            // A busy area (Vienna in the city view): the server refuses more vehicles than it counts in one answer
            // ("too many trips", HTTP 422; diagnostics 07. and 10.12.2026, "Live layer unavailable"). Half the time
            // ahead has about half of them; it is still longer than the map's next refresh.
            return try await mapTripsOnce(min: min, max: max, zoom: zoom, start: start, end: start.addingTimeInterval(end.timeIntervalSince(start) / 2))
        }
    }

    static func isTooManyTrips(_ error: APIError) -> Bool { error.message.lowercased().contains("too many trips") }

    /// The server's error text for diagnostics: every quoted value (stop IDs and names, times, cursors) and every
    /// number removed, so nothing points to a place or a person's search. Only a parameter's name stays.
    static func diagnosticReason(_ message: String) -> String {
        var text = message.replacingOccurrences(of: #"parameter "([A-Za-z]+)""#, with: "parameter <$1>", options: .regularExpression)
        text = text.replacingOccurrences(of: #""[^"]*""#, with: "\"…\"", options: .regularExpression)
        text = text.replacingOccurrences(of: #"[0-9]+([.:\-][0-9]+)*"#, with: "#", options: .regularExpression)
        return String(text.prefix(100))
    }

    /// HTTP 400 "query time … is outside of loaded timetable window" (Transitous keeps about a year).
    static func isOutsideTimetable(_ message: String) -> Bool { message.lowercased().contains("outside of loaded timetable") }

    /// HTTP 400 "invalid page cursor": the page link no longer fits; the list simply has no further page.
    static func isBadPageCursor(_ error: Error) -> Bool {
        (error as? APIError)?.message.lowercased().contains("page cursor") == true
    }

    private func mapTripsOnce(min: LatLon, max: LatLon, zoom: Int, start: Date, end: Date) async throws -> [TripSegment] {
        try await get("/api/v6/map/trips", [
            URLQueryItem(name: "min", value: min.apiValue),
            URLQueryItem(name: "max", value: max.apiValue),
            URLQueryItem(name: "zoom", value: String(zoom)),
            URLQueryItem(name: "startTime", value: DateParsing.format(start)),
            URLQueryItem(name: "endTime", value: DateParsing.format(end)),
            URLQueryItem(name: "precision", value: zoom >= 14 ? "5" : "4"),
        ], cache: CachePolicy(maxAge: 15, persist: false))
    }

    /// Bike and scooter sharing stations and free vehicles in a map rectangle.
    func rentals(min: LatLon, max: LatLon) async throws -> RentalsResponse {
        try await get("/api/v1/rentals", [
            URLQueryItem(name: "min", value: min.apiValue),
            URLQueryItem(name: "max", value: max.apiValue),
            URLQueryItem(name: "withProviders", value: "false"),
            URLQueryItem(name: "withStations", value: "true"),
            URLQueryItem(name: "withVehicles", value: "true"),
            URLQueryItem(name: "withZones", value: "false"),
        ], cache: CachePolicy(maxAge: 60, persist: false))
    }

    /// The whole trip of one vehicle, with all stops and real-time times.
    func trip(id: String) async throws -> Itinerary {
        let trip: Itinerary = try await get("/api/v6/trip", [URLQueryItem(name: "tripId", value: id)], cache: CachePolicy(maxAge: 15, persist: true))
        return trip.tidyingShapes()
    }

    // MARK: Transport

    /// Memory warning: drop all kept answers. Background: keep only the newest few MB.
    func releaseMemory(background: Bool) {
        cache.releaseMemory(keepingBytes: background ? 4 * 1024 * 1024 : 0)
        mapStopCache.clear()
    }

    /// Last "departures near me" response and where it was asked, for an instant first screen.
    func lastNearby(maxAge: TimeInterval, modes: String? = nil) async -> (response: StopTimesResponse, center: LatLon, date: Date)? {
        let key = modes.map { "nearby|\($0)" } ?? "nearby"
        guard let e = cache.stale(key), Date().timeIntervalSince(e.date) < maxAge,
              let center = URLComponents(string: e.url)?.queryItems?.first(where: { $0.name == "center" })?.value
                .flatMap(LatLon.init(apiValue:)) else { return nil }
        if let res = e.decoded as? StopTimesResponse { return (res, center, e.date) }
        guard let res = try? decoder.decode(StopTimesResponse.self, from: e.data) else { return nil }
        cache.remember(key, decoded: res, for: e)
        return (res, center, e.date)
    }

    private func requestURL(_ path: String, _ query: [URLQueryItem]) -> URL {
        var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        comps.queryItems = query
        // URLComponents leaves "+" as it is, and the server reads it as a space: itinerary and trip
        // IDs (base64) then come back as HTTP 400. Encoded, "+" stays a plus.
        comps.percentEncodedQuery = Self.encodePlus(comps.percentEncodedQuery)
        return comps.url!
    }

    private func get<T: Decodable>(_ path: String, _ query: [URLQueryItem], cache policy: CachePolicy,
                                   timeout: TimeInterval? = nil) async throws -> T {
        let trace = PerformanceTrace.begin("Transit request")
        defer { PerformanceTrace.end(trace, "Transit request") }
        let url = requestURL(path, query)
        let key = policy.slot ?? url.absoluteString
        // Routes and vehicles from a downloaded timetable, and the pages after them: only the phone knows them.
        let timetable = offline.request(url)
        if OfflineAnswers.Request(url)?.offlineID != nil {
            if let timetable, let value: T = await fromTimetable(timetable, note: false) { return value }
            throw APIError(message: L10n.t("The offline timetable was updated or deleted. Search again."))
        }
        if let hit = cache.fresh(key, maxAge: policy.maxAge),
           hit.url == url.absoluteString || (policy.slot?.hasPrefix("nearby") == true && Self.sameNearbyRequest(savedURL: hit.url, requestedURL: url)) {
            // Decoded once per answer: back navigation and a second screen reuse the models.
            if let value = hit.decoded as? T { return value }
            if let value = try? decoder.decode(T.self, from: hit.data) {
                cache.remember(key, decoded: value, for: hit)
                return value
            }
        }
        // Stations/search data are static enough to reuse a fresh disk copy after relaunch.
        if policy.persist, policy.maxAge >= 600, let hit = cache.stale(key), hit.url == url.absoluteString,
           Date().timeIntervalSince(hit.date) < policy.maxAge,
           let value = try? decoder.decode(T.self, from: hit.data) {
            cache.store(key, data: hit.data, url: hit.url, persist: false, now: hit.date, decoded: value)
            return value
        }
        var req = URLRequest(url: url)
        // The server computes Park & Ride before sending a byte; the default 20 s would cut it off.
        if let timeout { req.timeoutInterval = timeout }
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let status: Int
        // Diagnostics: the request type only ("plan", "stoptimes"), never its places or IDs.
        let kind = Self.requestKind(path)
        let started = Date()
        do {
            // An extra may wait for its allowance (`PlanBudget`): nobody is waiting for it, so no timetable steps in.
            switch try await fetchWithin(patience.current, req, kind: kind, timetable: PlanBudget.extra ? nil : timetable) {
            case .server(let d, let s): (data, status) = (d, s)
            case .timetable(let answer):
                HangLog.shared.note("offline timetable \(kind), slow connection")
                patience.ranOut()
                if let value = answer.value as? T {
                    await Connectivity.shared.servedOffline(by: answer.area)
                    return value
                }
                throw URLError(.timedOut)
            case .waited: throw URLError(.timedOut)
            }
        } catch {
            HangLog.shared.error("request \(kind)", error)
            if Self.isOffline(error), let value: T = await withoutServer(key, url: url, policy: policy, timetable: timetable) { return value }
            throw error
        }
        HangLog.shared.note(String(format: "net %@ %d %.1f s", kind, status, Date().timeIntervalSince(started)))
        guard (200..<300).contains(status) else {
            let serverError = try? JSONDecoder().decode(ServerError.self, from: data)
            // The server's reason without places, IDs or times, so a refused request can be told apart in diagnostics.
            HangLog.shared.error("request \(kind)", APIError(message: "HTTP \(status)"
                + (serverError.map { ": " + Self.diagnosticReason($0.error) } ?? "")))
            if status >= 500, let value: T = await withoutServer(key, url: url, policy: policy, timetable: timetable) { return value }
            // Still too many requests after the retry: say so in words, not as a status code.
            if status == 429 { throw APIError(message: L10n.t("Transitous is busy right now. Try again in a moment.")) }
            if let err = serverError {
                // A date the server has no timetable for (it keeps about a year): in words, not the server's English.
                if Self.isOutsideTimetable(err.error) {
                    throw APIError(message: L10n.t("There is no timetable for this date. Choose a date closer to today."))
                }
                throw APIError(message: err.error)
            }
            throw APIError(message: L10n.f("Server error (HTTP %lld).", status))
        }
        let value: T
        do {
            let decodeTrace = PerformanceTrace.begin("Decode transit response")
            defer { PerformanceTrace.end(decodeTrace, "Decode transit response") }
            value = try decoder.decode(T.self, from: data)
        } catch {
            HangLog.shared.error("answer \(kind)", error)
            throw APIError(message: L10n.t("Unexpected response from the routing service."))
        }
        // Live answers (fresh for seconds) go to disk at most every two minutes; the offline copy
        // does not need to be newer, and the flash is spared a write on every refresh.
        cache.store(key, data: data, url: url.absoluteString, persist: policy.persist, now: started, decoded: value,
                    diskInterval: policy.maxAge < 600 ? ResponseCache.minDiskInterval : 0)
        patience.reached()
        await Connectivity.shared.reachedServer()
        return value
    }

    private enum Reply: Sendable { case server(Data, Int), timetable(OfflineLibrary.Answer), waited }

    /// The server's answer. Where a downloaded timetable knows the area and the connection is too slow to be of use
    /// (one bar in a valley), the timetable answers after `patience`.
    private func fetchWithin(_ patience: TimeInterval, _ req: URLRequest, kind: String, timetable: OfflineAnswers.Request?) async throws -> Reply {
        guard let timetable else {
            let (data, status) = try await fetchFailingOver(req, kind: kind)
            return .server(data, status)
        }
        return try await withThrowingTaskGroup(of: Reply.self) { group in
            defer { group.cancelAll() }
            group.addTask { [self] in
                let (data, status) = try await fetchFailingOver(req, kind: kind)
                return .server(data, status)
            }
            group.addTask {
                try await Task.sleep(for: .seconds(patience))
                return .waited
            }
            while let reply = try await group.next() {
                guard case .waited = reply else { return reply }
                if let answer = offline.answer(timetable) { return .timetable(answer) }
            }
            throw URLError(.timedOut)
        }
    }

    /// Without the server: times come from the downloaded timetable first (an old copy of a board shows what has
    /// left), names and places from the copy, which also knows addresses.
    private func withoutServer<T: Decodable>(_ key: String, url: URL, policy: CachePolicy, timetable: OfflineAnswers.Request?) async -> T? {
        let copyFirst = timetable?.kind == .geocode || timetable?.kind == .stops
        if copyFirst, let value: T = await offlineCopy(key, url: url, policy: policy) { return value }
        if let timetable, let value: T = await fromTimetable(timetable, note: true) { return value }
        return copyFirst ? nil : await offlineCopy(key, url: url, policy: policy)
    }

    private func fromTimetable<T: Decodable>(_ request: OfflineAnswers.Request, note: Bool) async -> T? {
        guard let answer = offline.answer(request), let value = answer.value as? T else { return nil }
        if note { await Connectivity.shared.servedOffline(by: answer.area) }
        return value
    }

    static func encodePlus(_ query: String?) -> String? {
        query?.replacingOccurrences(of: "+", with: "%2B")
    }

    /// "/api/v5/plan" → "plan": what kind of request, for the diagnostics steps.
    static func requestKind(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    private let running = RequestCoalescer()

    /// One download for identical requests that overlap (two screens or a quick reload asking for
    /// the same board), and one retry for a dropped connection or a busy server.
    private func fetch(_ req: URLRequest) async throws -> (Data, Int) {
        let session = req.timeoutInterval > 20 && req.timeoutInterval < 60 ? slowSession : session
        // Route searches and map vehicles: Transitous' allowance per IP (`PlanBudget`).
        let limited = PlanBudget.isLimited(req.url)
        let extra = PlanBudget.extra
        @Sendable func download(extra: Bool) async throws -> (Data, Int) {
            try await Self.withRetry {
                if limited { try await PlanBudget.shared.enter(extra: extra) }
                do {
                    let (d, response) = try await session.data(for: req)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if limited { await PlanBudget.shared.leave(status: status) }
                    return (d, status)
                } catch {
                    if limited { await PlanBudget.shared.leave(status: nil) }
                    throw error
                }
            }
        }
        // An extra never shares its download with the person's search: an extra may wait for allowance (up to 20 s).
        let key = (req.url?.absoluteString ?? "") + (limited && extra ? "#extra" : "")
        return try await running.run(key) { try await download(extra: extra) }
    }

    /// Transitous first; while it is down the backup first (for `ServerFailover.holdOff`), so not
    /// every request waits for a dead server. Cache keys and offline copies keep Transitous' URL.
    private func fetchFailingOver(_ req: URLRequest, kind: String) async throws -> (Data, Int) {
        guard let url = req.url, !backups.isEmpty else { return try await fetch(req) }
        let servers = failover.primaryFirst() ? [base] + backups : backups + [base]
        var lastAnswer: (Data, Int)?
        var lastError: Error?
        for (index, server) in servers.enumerated() {
            var attempt = req
            attempt.url = Self.moved(url, to: server)
            // A second server is a fallback, not a reason to keep someone waiting twice as long.
            if index > 0 { attempt.timeoutInterval = min(req.timeoutInterval, Self.backupTimeout) }
            let isPrimary = server == base
            do {
                let answer = try await fetch(attempt)
                if Self.serverFailed(status: answer.1) {
                    if isPrimary { failover.primaryFailed() }
                    lastAnswer = answer
                    continue
                }
                if isPrimary { failover.primaryAnswered() } else { HangLog.shared.note("backup server \(kind)") }
                return answer
            } catch {
                guard Self.shouldFailOver(error) else { throw error }
                if isPrimary { failover.primaryFailed() }
                lastError = error
            }
        }
        if let lastAnswer { return lastAnswer }
        // No server could be reached: most likely the iPhone's connection, not Transitous.
        // Asking the backup first next time would only add its wait to every request.
        failover.reset()
        throw lastError ?? URLError(.cannotConnectToHost)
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
        return sameNearbyRequest(savedURL: savedURL, requestedURL: requestedURL, maxDistance: 400)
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

extension StopTimesResponse {
    /// Worked out on the phone from a downloaded timetable.
    var isFromOfflineTimetable: Bool { OfflineAnswers.isOffline(stopTimes.first?.tripId) }
}

/// How long a search waits for the server before a downloaded timetable answers: most answers take one to three
/// seconds. Once a connection turned out too slow, the next searches in the same valley do not wait as long again.
final class OfflinePatience: @unchecked Sendable {
    static let usual: TimeInterval = 10, short: TimeInterval = 3, remembered: TimeInterval = 120
    private let lock = NSLock()
    private var ranOutAt: Date?

    var current: TimeInterval {
        lock.lock(); defer { lock.unlock() }
        return ranOutAt.map { Date().timeIntervalSince($0) < Self.remembered } == true ? Self.short : Self.usual
    }

    func ranOut() { lock.lock(); ranOutAt = Date(); lock.unlock() }
    func reached() { lock.lock(); ranOutAt = nil; lock.unlock() }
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
        guard !words.isEmpty else { return 2 }
        let hay = Self.words([m.name, m.street ?? "", m.subtitle].joined(separator: " ")).joined(separator: " ")
        guard words.allSatisfy({ hay.contains($0) }) else { return 2 }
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

    /// No stop near the anchor carries every word of the query: the geocoder ranks a bare word
    /// ("Campus") by name alone and lists stops across Europe before "Universität Campus,
    /// Saarbrücken" (wish #75, #453). Worth asking again with the town's name.
    static func needsTownSearch(_ text: String, results: [GeocodeMatch], near: LatLon?) -> Bool {
        guard let near, near.isValidCoordinate, !text.contains(",") else { return false }
        let words = Self.words(text)
        guard !words.isEmpty else { return false }
        return !results.contains { $0.isStop && !isFar($0, from: near) && carries(words, $0) }
    }

    /// The town at the anchor (the default area of what lies there), nil when the query names it already.
    static func town(of places: [GeocodeMatch], notIn text: String) -> String? {
        guard let name = places.lazy.compactMap({ $0.areas.first { $0.default == true }?.name }).first else { return nil }
        let town = Self.words(name)
        let asked = Self.words(text)
        guard !town.isEmpty, !town.allSatisfy({ t in asked.contains { $0.contains(t) } }) else { return nil }
        return name
    }

    /// From the search with the town's name: the stops near the anchor that carry every word of
    /// what was typed, first; the rest of the list after them, each place once.
    static func addingTownStops(_ found: [GeocodeMatch], to list: [GeocodeMatch], query: String, near: LatLon?) -> [GeocodeMatch] {
        let words = Self.words(query)
        let local = found.filter { $0.isStop && !isFar($0, from: near) && carries(words, $0) }
        var seen = Set(local.map(\.id))
        return local + list.filter { seen.insert($0.id).inserted }
    }

    private static func carries(_ words: [String], _ m: GeocodeMatch) -> Bool {
        let hay = Self.words([m.name, m.street ?? ""].joined(separator: " ")).joined(separator: " ")
        return words.allSatisfy { hay.contains($0) }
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


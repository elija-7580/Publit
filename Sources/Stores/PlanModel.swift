import Foundation
import Observation

enum Endpoint: Hashable, Codable, Sendable {
    case currentLocation
    case place(SavedPlace)

    var title: String {
        switch self {
        case .currentLocation: return L10n.t("Current location")
        case .place(let p): return p.name
        }
    }

    var key: String {
        switch self {
        case .currentLocation: return "here"
        case .place(let p): return p.id
        }
    }

    func coordinate(current: LatLon?) -> LatLon? {
        switch self {
        case .currentLocation: return current
        case .place(let p): return p.coordinate
        }
    }

    /// A stop is routed by its ID, so the route starts/ends at the station, not with a walk to its platform.
    var stopId: String? {
        switch self {
        case .currentLocation: return nil
        case .place(let p): return p.stopId
        }
    }
}

enum TimeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case now = "Now"
    case departAt = "Depart"
    case arriveBy = "Arrive"
    /// The last connection of the day: routes that still arrive tonight (see `LastConnection`).
    case lastConnection = "Last"
    var id: String { rawValue }
    /// Searched backwards from an arrival time, so later pages are earlier routes.
    var searchesBackwards: Bool { self == .arriveBy || self == .lastConnection }
}

/// A station the routes must pass through (wish #35 "Via"), and how long to stay there at least.
/// 0 minutes: riding through it counts (a train that stops there and goes on).
struct PlanVia: Hashable, Sendable {
    var place: SavedPlace
    var stopId: String
    var stayMinutes = 0

    static let stayChoices = [0, 5, 10, 15, 30, 60, 120, 180]

    var key: String { "|via\(stopId)-\(stayMinutes)" }
    /// What the server is asked for.
    var stop: PlanStops.Via { PlanStops.Via(stopId: stopId, stay: stayMinutes) }
    /// "Stay 15 min" / "Ride through" in one short word group, for the compact menu in the From/To card.
    static func stayShort(_ minutes: Int) -> String {
        minutes == 0 ? L10n.t("Ride through") : L10n.f("Stay %@", Fmt.duration(seconds: minutes * 60))
    }

    /// Where a route passes this stop: a stop of one of its rides (getting on, off or riding through) or
    /// the end of a walk, matched by stop ID (or its station) and else by name. nil when it does not.
    func passage(in it: Itinerary) -> Place? {
        let wanted = StopGrouping.normalizedName(place.name)
        func matches(_ p: Place) -> Bool {
            if p.stopId == stopId || p.parentId == stopId { return true }
            return !wanted.isEmpty && StopGrouping.normalizedName(p.name) == wanted
        }
        for leg in it.legs {
            if matches(leg.from) { return leg.from }
            if let hit = (leg.intermediateStops ?? []).first(where: matches) { return hit }
            if matches(leg.to) { return leg.to }
        }
        return nil
    }

    /// When a route is at this stop: arriving (the first time it gets there) and leaving again (the last
    /// ride that leaves from it), so a stay shows as "11:15 – 11:47". nil when the route does not pass it.
    func window(in it: Itinerary) -> (place: Place, arrival: Date?, departure: Date?)? {
        let wanted = StopGrouping.normalizedName(place.name)
        func matches(_ p: Place) -> Bool {
            if p.stopId == stopId || p.parentId == stopId { return true }
            return !wanted.isEmpty && StopGrouping.normalizedName(p.name) == wanted
        }
        var first: Place?
        var arrival: Date?
        var departure: Date?
        for leg in it.legs {
            if matches(leg.from) {
                if first == nil { first = leg.from }
                departure = leg.from.departure ?? leg.startTime
            }
            if let hit = (leg.intermediateStops ?? []).first(where: matches) {
                if first == nil { first = hit }
                if arrival == nil { arrival = hit.arrival }
                departure = hit.departure ?? hit.arrival
            }
            if matches(leg.to) {
                if first == nil { first = leg.to }
                if arrival == nil { arrival = leg.to.arrival ?? leg.endTime }
            }
        }
        guard let first else { return nil }
        return (first, arrival, departure)
    }

    /// "11:15", or "11:15 – 11:47" with a stay of a minute or more.
    static func times(_ w: (place: Place, arrival: Date?, departure: Date?)) -> String? {
        let tz = w.place.tz
        switch (w.arrival, w.departure) {
        case let (a?, d?) where d.timeIntervalSince(a) >= 60: return "\(Fmt.time(a, tz: tz)) – \(Fmt.time(d, tz: tz))"
        case let (a?, _): return Fmt.time(a, tz: tz)
        case let (nil, d?): return Fmt.time(d, tz: tz)
        default: return nil
        }
    }

    /// The stops in between a route passes, each with its time, for the route row:
    /// "St. Pölten Hbf 10:02 · Linz Hbf 11:15 – 11:47". nil when it passes none.
    static func timedLine(_ vias: [PlanVia], on it: Itinerary) -> String? {
        let parts = vias.compactMap { via -> String? in
            guard let w = via.window(in: it) else { return nil }
            return [via.place.name, times(w)].compactMap { $0 }.joined(separator: " ")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "Via Linz Hbf" or "Via Linz Hbf, Wels Hbf" for a route row: the stops in between it passes, in order.
    static func line(_ vias: [PlanVia], on it: Itinerary) -> String? {
        let names = vias.filter { $0.passage(in: it) != nil }.map(\.place.name)
        return names.isEmpty ? nil : L10n.f("Via %@", names.joined(separator: ", "))
    }

    /// "Ride through", "Stay at least 15 min", "Stay at least 2 h".
    static func stayTitle(_ minutes: Int) -> String {
        minutes == 0 ? L10n.t("Ride through") : L10n.f("Stay at least %@", Fmt.duration(seconds: minutes * 60))
    }

    /// The server routes via stop IDs only. A station keeps its own; any other place (an address, a
    /// point on the map, Home) goes via the nearest stop within about a kilometre, nil when there is none.
    static func resolve(_ place: SavedPlace, stay: Int) async -> PlanVia? {
        if let id = TransitLabels.clean(place.stopId) { return PlanVia(place: place, stopId: id, stayMinutes: stay) }
        let c = place.coordinate
        let d = 0.01
        guard let stops = try? await TransitousClient.shared.mapStops(min: LatLon(lat: c.lat - d, lon: c.lon - d),
                                                                      max: LatLon(lat: c.lat + d, lon: c.lon + d), zoom: 16),
              let near = nearest(stops, to: c) else { return nil }
        var named = place
        named.name = near.name
        named.stopId = near.parentId ?? near.stopId
        return PlanVia(place: named, stopId: near.parentId ?? near.stopId, stayMinutes: stay)
    }

    /// The closest stop within 1.2 km.
    static func nearest(_ stops: [MapStop], to c: LatLon) -> MapStop? {
        stops.map { ($0, $0.coordinate.distance(to: c)) }.filter { $0.1 <= 1200 }.min { $0.1 < $1.1 }?.0
    }
}

@MainActor
@Observable
final class PlanModel {
    var from: Endpoint = .currentLocation { didSet { if oldValue.key != from.key { fromRadiusKm = nil } } }
    var to: Endpoint? {
        didSet {
            if to == nil { searchStarted = false }
            if oldValue?.key != to?.key { toRadiusKm = nil }
            // Another destination: the calendar event no longer belongs to the search.
            if let a = appointment, to?.key != CalendarTrips.placePrefix + a.id { appointment = nil }
            // Another destination: the flight belonged to the airport (#381).
            if oldValue?.key != to?.key { flight = nil }
        }
    }
    /// "To my flight" (#381): the flight from the destination airport; the routes arrive early enough for it.
    var flight: FlightInfo?
    /// Stations the routes must pass through, in order, each with the time to stay there at least
    /// (wish #35). At most `PlanStops.maxVias`, what the server takes.
    var vias: [PlanVia] = []
    /// "Only routes with this line" (wish #48, #323): the line the rider wants to ride ("4", "U3", "S45"),
    /// nil = any line. Kept for this search like the stops in between, not between launches.
    var line: String?
    /// No route with `line` was found, though there are routes without it: the list offers to clear it.
    private(set) var lineNotFound = false
    /// "Anywhere within N km" of the start or the destination (#223); nil = the place itself. Another place
    /// starts exact again.
    var fromRadiusKm: Int?
    var toRadiusKm: Int?
    /// The areas the routes on screen were found for: they end (or start) at a stop in it, not at the place.
    private(set) var fromArea: AreaPlan.Area?
    private(set) var toArea: AreaPlan.Area?
    var isAreaSearch: Bool { fromRadiusKm != nil || toRadiusKm != nil }
    /// The calendar event the destination came from: the routes say when to leave to be there on time.
    var appointment: CalendarAppointment?
    /// Plan tab: routes load after "Search routes"; from then on, changes search again by themselves.
    /// Clearing the destination starts over.
    var searchStarted = false
    /// Where the destination was picked, kept in the history with an icon.
    var source: RecentSearch.Source = .search
    var timeMode: TimeMode = .now
    /// Set to about now (on opening, or picked as now): the departure time keeps following the clock,
    /// so coming back later shows routes from then, not from when the search was made.
    var date = Date() { didSet { dateFollowsNow = abs(date.timeIntervalSinceNow) < 90 } }
    private(set) var dateFollowsNow = true
    /// "Depart now": searched for the current time and refreshed live (delays, departed trips).
    var isLive: Bool { timeMode == .now || (timeMode == .departAt && dateFollowsNow) }
    /// When the routes on screen were fetched.
    private(set) var updatedAt: Date?

    /// Filters and comparison, shared by Plan and Nearby → "Where to now?" (set through AppState).
    var options = RouteOptions.load()

    private(set) var itineraries: [Itinerary] = []
    /// Walking, cycling and driving the whole way, when asked for (`options.compareStreetModes`).
    private(set) var comparisons: [StreetComparison] = []
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var errorMessage: String?
    /// The last search failed because there is no network (and no downloaded timetable knew the way).
    private(set) var failedOffline = false

    /// A message instead of routes (a shared place that could not be found).
    func showError(_ message: String) {
        itineraries = []
        waitingRoutes = []
        errorMessage = message
    }
    /// Said above the routes when they were only found with a longer walk than usual (the stop is far).
    private(set) var walkNote: String?

    private var nextCursor: String?
    /// The page before the first route: "Earlier connections" always above the list, "Later
    /// connections" always under it, for "Arrive by" too (feedback 1 Dec 2026).
    private var earlierCursor: String?
    /// Earlier routes were loaded: a live refresh keeps them instead of starting at the searched time again.
    @ObservationIgnored private var keepsEarlier = false
    @ObservationIgnored private var lastRequest: (from: LatLon, to: LatLon, time: Date?, arriveBy: Bool, maxWalk: Int, stops: PlanStops)?
    @ObservationIgnored private var lastOptions = RouteOptions()
    /// Drive to the nearest station in the last Park & Ride search: later pages keep to the same stations.
    @ObservationIgnored private var parkAndRideNearest: Int?
    @ObservationIgnored private var token = UUID()
    /// "Later connections" were added to the routes on screen (`loadMore`).
    @ObservationIgnored private var loadedMore = false
    @ObservationIgnored private var resultsKey: String?
    @ObservationIgnored private var completedAt: Date?
    /// Cycling and driving the whole way for `streetKey`, fetched after the routes.
    @ObservationIgnored private var streetRoutes: [Itinerary] = []
    @ObservationIgnored private var streetKey: String?
    @ObservationIgnored var history: SearchHistoryStore = .shared

    /// The routes in time order, always: the list reads like a timetable, later routes further down.
    /// What fits best (recommended, fastest, fewest changes, least walking) is marked, not sorted
    /// to the top. Smart routing drops routes another one beats on everything.
    var sortedItineraries: [Itinerary] {
        // Area routes come best first (`AreaPlan.ranked`): the point is which stop works best.
        if fromArea != nil || toArea != nil { return itineraries }
        let list = SmartRouting.isEnabled ? SmartRouting.pruned(itineraries) : itineraries
        // Earlier departures that only wait longer (`LongerWait`) join after pruning: pruning would drop them again.
        let known = Set(list.map(\.rideKey))
        let waits = RouteLineFilter.filter(waitingRoutes.filter { !known.contains($0.rideKey) }, line: line)
        return Self.timetableOrder(list + waits, arriveBy: timeMode == .arriveBy)
    }

    /// Earlier departures the router leaves out because they wait longer at a change (`LongerWait`),
    /// for the routes on screen; each marked with the wait. Not ranked, not counted for the labels.
    private(set) var waitingRoutes: [Itinerary] = []
    private(set) var waitMarks: [String: LongerWait.Mark] = [:]
    func waitMark(for it: Itinerary) -> LongerWait.Mark? { waitMarks[it.routeKey] }


    /// Departure order when searching by departure, arrival order when searching "Arrive by":
    /// the time the user asked about is the one that always grows down the list. Ties fall back to
    /// the other time, then to the server's order.
    nonisolated static func timetableOrder(_ list: [Itinerary], arriveBy: Bool) -> [Itinerary] {
        list.enumerated().sorted { a, b in
            let (x, y) = (a.element, b.element)
            let first = arriveBy ? (x.endTime, y.endTime) : (x.startTime, y.startTime)
            if first.0 != first.1 { return first.0 < first.1 }
            let second = arriveBy ? (x.startTime, y.startTime) : (x.endTime, y.endTime)
            if second.0 != second.1 { return second.0 < second.1 }
            return a.offset < b.offset
        }.map(\.element)
    }

    var canLoadMore: Bool { nextCursor != nil && !itineraries.isEmpty }
    var canLoadEarlier: Bool { earlierCursor != nil && !itineraries.isEmpty }

    /// Changes whenever a new search is needed.
    var queryKey: String {
        let t = timeMode == .lastConnection ? LastConnection.dayKey(for: date)
            : isLive ? "now" : String(Int(date.timeIntervalSince1970 / 60))
        let area = isAreaSearch ? "|area\(fromRadiusKm ?? 0)-\(toRadiusKm ?? 0)" : ""
        return "\(from.key)|\(to?.key ?? "-")|\(timeMode.rawValue)|\(t)|\(options.key)\(area)\(vias.map(\.key).joined())\(RouteLineFilter.key(line))"
    }

    /// What was offered, to learn from the route that gets saved (smart routing).
    private func offerForLearning() {
        SmartRouting.offered = itineraries
        // Past delays give the chance of each change, which a route shows with smart routing off too.
        DelayHistoryStore.shared.refresh(for: itineraries)
        SmartRouting.offeredArriveBy = timeMode.searchesBackwards
    }

    func swap() {
        guard let t = to else { return }
        let (fromRadius, toRadius) = (fromRadiusKm, toRadiusKm)
        to = from
        from = t
        (fromRadiusKm, toRadiusKm) = (toRadius, fromRadius)
        // The way back passes the stops in between the other way round.
        vias.reverse()
    }

    // MARK: Stops in between

    var canAddVia: Bool { vias.count < PlanStops.maxVias }

    /// Keep a visible entry even when the next stop needs the section editor.
    var nextStopEntry: (title: String, inSections: Bool) {
        if vias.isEmpty || !canAddVia { return (L10n.t("Add stop"), !canAddVia) }
        return (L10n.t("Stop in between") + " \(vias.count + 1)", false)
    }

    /// A stop in between, after the others (the same station twice is ignored).
    func addVia(_ via: PlanVia) {
        guard !vias.contains(where: { $0.stopId == via.stopId }) else { return }
        if canAddVia { vias.append(via) }
    }

    /// Another place for the stop at `index`, keeping its stay.
    func replaceVia(at index: Int, with via: PlanVia) {
        guard vias.indices.contains(index) else { return addVia(via) }
        guard !vias.enumerated().contains(where: { $0.offset != index && $0.element.stopId == via.stopId }) else { return }
        var new = via
        new.stayMinutes = vias[index].stayMinutes
        vias[index] = new
    }

    func removeVia(at index: Int) {
        guard vias.indices.contains(index) else { return }
        vias.remove(at: index)
    }

    func setViaStay(_ minutes: Int, at index: Int) {
        guard vias.indices.contains(index) else { return }
        vias[index].stayMinutes = max(0, minutes)
    }

    /// Moves a stop in between one place earlier (-1) or later (+1); nothing at either end.
    func moveVia(at index: Int, by step: Int) {
        let target = index + step
        guard vias.indices.contains(index), vias.indices.contains(target) else { return }
        vias.swapAt(index, target)
    }

    /// The way back after `outbound` (DB-style "Return trip"): start and destination swapped, leaving
    /// from the time the outbound route arrives, so the list shows every connection back from then on.
    func planReturn(after outbound: Itinerary) {
        guard to != nil else { return }
        swap()
        timeMode = .departAt
        date = outbound.endTime
        searchStarted = true
    }

    /// Every connection of the searched day (`DayOverview`): from midnight, or from now today, to the end
    /// of the day, with the same route options and via station as the list.
    func dayRoutes(current: LatLon?) async throws -> [Itinerary] {
        guard let to, let f = from.coordinate(current: current), let t = to.coordinate(current: current) else { return [] }
        let window = DayOverview.window(day: isLive ? .now : date)
        let stops = PlanStops(from: from.stopId, to: to.stopId, vias: vias.map(\.stop))
            .forFirstMile(options.firstMile)
        let options = options
        let line = line
        let all = try await DayOverview.collect(start: window.start, end: window.end) { cursor in
            try await TransitousClient.shared.plan(from: f, to: t, time: window.start, arriveBy: false, pageCursor: cursor,
                                                   maxWalk: options.maxWalkMinutes * 60, options: options, stops: stops)
        }
        return RouteLineFilter.filter(all, line: line)
    }

    /// - Parameter silent: refresh in place without a spinner (periodic live update).
    /// The airport this plan goes to, for "To my flight" (#381); nil for any other destination.
    var destinationAirport: Airport? {
        guard case .place(let p)? = to else { return nil }
        return FlightPlan.airport(at: p.coordinate, name: p.name)
    }

    /// "To my flight": arrive at the airport early enough for `flight`, then search again.
    func apply(_ flight: FlightInfo, now: Date = .now) {
        self.flight = flight
        timeMode = .arriveBy
        date = max(flight.arriveBy, now.addingTimeInterval(60))
        searchStarted = true
    }

    func search(current: LatLon?, locationDenied: Bool = false, silent: Bool = false) async {
        #if DEBUG && os(iOS) && !SWIFT_PACKAGE
        // Repro for #471. Both searches use the real UI. Return two departures so that
        // the first result in Plan offers Save/Calendar/Start instead of End trip.
        if ProcessInfo.processInfo.environment["PUBLIT_LAYOUT_471"] == "1",
           case .place(let work)? = to, work.id == "layout-work" {
            let nearby = timeMode == .now
            let sample = DesignSampleTrip.munich.replacingOccurrences(of: "design-sample",
                                                                      with: nearby ? "layout-now" : "layout-later")
            let base = DesignSamples.base.addingTimeInterval(nearby ? 14 * 60 : 24 * 60)
            itineraries = [DesignSampleTrip.itinerary(sample, base: base)]
            resultsKey = queryKey
            updatedAt = .now
            return
        }
        #endif
        guard let to else {
            itineraries = []; comparisons = []; waitingRoutes = []; errorMessage = nil; return
        }
        guard let f = from.coordinate(current: current), let t = to.coordinate(current: current) else {
            itineraries = []; comparisons = []; waitingRoutes = []
            errorMessage = locationDenied
                ? L10n.t("Location is off. Choose a start point, or allow location access in Settings.")
                : L10n.t("Waiting for your location…")
            return
        }
        if !silent, resultsKey == queryKey, !itineraries.isEmpty,
           let completedAt, Date().timeIntervalSince(completedAt) < 45,
           let lastRequest, f.distance(to: lastRequest.from) < 150 { return }
        // Results of another query (new destination or time) must not stay on screen without a spinner.
        if !silent, resultsKey != queryKey { itineraries = []; comparisons = []; waitingRoutes = []; nextCursor = nil; earlierCursor = nil }
        if !silent { keepsEarlier = false }
        // Following the clock: the picker shows the time the routes are for.
        if timeMode == .departAt, dateFollowsNow, abs(date.timeIntervalSinceNow) > 30 { date = .now }
        let searchedFrom = from
        let searchedMode = timeMode
        let searchedDate = date
        let myToken = UUID()
        token = myToken
        if !silent { isLoading = true }
        defer { if token == myToken { isLoading = false } }
        errorMessage = nil
        failedOffline = false
        lineNotFound = false
        if !silent { walkNote = nil }
        let lastMode = timeMode == .lastConnection
        let time: Date? = lastMode ? LastConnection.deadline(for: date) : isLive ? nil : date
        let arriveBy = timeMode.searchesBackwards
        let options = options
        let stops = PlanStops(from: from.stopId, to: to.stopId, vias: vias.map(\.stop))
        if isAreaSearch {
            await areaSearch(from: f, to: t, time: time, arriveBy: arriveBy, token: myToken) {
                if !silent { self.history.record(from: searchedFrom, to: to, mode: searchedMode, date: searchedDate, source: self.source) }
            }
            return
        }
        do {
            var maxWalk = options.maxWalkMinutes * 60
            var res: PlanResponse
            /// The options the routes on screen were found with (Park & Ride may stand in for a long walk).
            var used = options
            var parkAndRide = false
            if options.firstMile == .car {
                // Park & Ride: drive to a station near home, then ride. When every route the server finds
                // drives most of the way (the destination is a short drive off), the usual routes are shown
                // instead; driving the whole way is in the comparison below.
                let drive = min(maxWalk, ParkAndRide.maxDriveSeconds)
                if let car = try await parkAndRideSearch(from: f, to: t, time: time, arriveBy: arriveBy, limit: drive,
                                                         options: options, stops: stops.forFirstMile(.car)) {
                    res = car.res
                    maxWalk = car.drive
                    parkAndRide = true
                } else {
                    used.firstMile = .walk
                    res = try await walkingSearch(from: f, to: t, time: time, arriveBy: arriveBy, maxWalk: maxWalk, options: used,
                                                stops: stops.forFirstMile(used.firstMile))
                }
            } else {
                res = try await walkingSearch(from: f, to: t, time: time, arriveBy: arriveBy, maxWalk: maxWalk, options: used,
                                                stops: stops.forFirstMile(used.firstMile))
            }
            try Task.checkCancellation()
            // Nothing within 30 min walk of a stop: try again with a longer walk (45 min, then 2 h),
            // so a stop beyond the usual limit shows up as a route with a long walk, not as "no connections".
            // Before a two-hour walk: drive to the nearest station instead, when there is one (Park & Ride).
            // Not when the user chose a shorter walk: that limit is theirs.
            if !parkAndRide, used.maxWalkMinutes == RouteOptions.defaultWalkMinutes {
                var triedCar = false
                while res.itineraries.isEmpty, let wider = Reach.nextWalkStep(after: maxWalk) {
                    try Task.checkCancellation()
                    guard token == myToken else { return }
                    if !triedCar, wider > Reach.walkSteps[1] {
                        triedCar = true
                        var car = used
                        car.firstMile = .car
                        if let found = try? await parkAndRideSearch(from: f, to: t, time: time, arriveBy: arriveBy,
                                                                    limit: ParkAndRide.maxDriveSeconds, options: car,
                                                                    stops: stops.forFirstMile(.car)) {
                            res = found.res
                            used = car
                            maxWalk = found.drive
                            parkAndRide = true
                            break
                        }
                        try Task.checkCancellation()
                        guard token == myToken else { return }
                    }
                    maxWalk = wider
                    res = try await TransitousClient.shared.plan(from: f, to: t, time: time, arriveBy: arriveBy,
                                                                 maxWalk: maxWalk, options: used, stops: stops.forFirstMile(used.firstMile))
                }
            }
            try Task.checkCancellation()
            guard token == myToken else { return }
            var transit = res.itineraries.withoutDetours
            // Standing at the first stop: board there, no "walk 1 min" first.
            if case .currentLocation = searchedFrom { transit = Reach.boardingHere(transit, here: f) }
            // After dropping the walk, the short- and long-walk copies of a ride are identical: list it once.
            transit = transit.uniqueRides
            // Only routes with the chosen line (#323): the page is filtered, and later pages are asked for
            // (at most `RouteLineFilter.extraPages`) while too few routes ride it.
            let foundAny = !transit.isEmpty
            var cursor = res.nextPageCursor
            if let line {
                transit = RouteLineFilter.filter(transit, line: line)
                var asked = 0
                while RouteLineFilter.needsMore(found: transit.count, pagesAsked: asked, hasCursor: cursor != nil), let c = cursor {
                    try Task.checkCancellation()
                    guard token == myToken else { return }
                    asked += 1
                    let page = try await TransitousClient.shared.plan(from: f, to: t, time: time, arriveBy: arriveBy, pageCursor: c,
                                                                      maxWalk: maxWalk, options: used,
                                                                      stops: stops.forFirstMile(used.firstMile))
                    var fresh = page.itineraries.withoutDetours
                    if case .currentLocation = searchedFrom { fresh = Reach.boardingHere(fresh, here: f) }
                    if used.firstMile == .car { fresh = ParkAndRide.nearStations(ParkAndRide.sensible(fresh), nearest: parkAndRideNearest) }
                    let known = Set(transit.map(\.rideKey))
                    transit += RouteLineFilter.filter(fresh.uniqueRides, line: line).filter { !known.contains($0.rideKey) }
                    cursor = page.nextPageCursor
                }
                try Task.checkCancellation()
                guard token == myToken else { return }
                transit = Self.timetableOrder(transit, arriveBy: arriveBy)
            }
            // A live refresh keeps the delays already on screen until the live times come in again, and a
            // late train the server no longer lists stays while it has not left (`LateTrains`).
            if silent, isLive, !lastMode { transit = LateTrains.carry(transit, previous: itineraries, now: Date()) }
            // Earlier connections the user loaded stay on a live refresh (it only searches from the set time).
            if silent, keepsEarlier { transit = Self.keepingEarlier(transit, previous: itineraries) }
            // "Later connections" already loaded stay through a refresh of the same search: the list
            // must not snap back to its first page under the reader.
            let laterPages = silent && loadedMore && resultsKey == queryKey && !lastMode
                ? Self.laterPages(of: itineraries, after: transit, arriveBy: arriveBy) : []
            transit += laterPages
            // Last connection: only what has not left yet; walking the whole way is not a connection.
            // Walking the whole way rides no line: not listed with a line filter.
            itineraries = lastMode ? LastConnection.upcoming(transit)
                : Self.merge(transit: transit, direct: line == nil ? res.direct : [])
            (fromArea, toArea) = (nil, nil)
            offerForLearning()
            walkNote = parkAndRide && options.firstMile != .car ? ParkAndRide.fallbackNote
                : maxWalk > RouteOptions.defaultWalkMinutes * 60 ? Reach.longWalkNote(res.itineraries) : nil
            let key = queryKey
            if streetKey != key { streetRoutes = [] }
            comparisons = Self.comparisons(direct: res.direct + streetRoutes, listed: itineraries, enabled: options.compareStreetModes)
            resultsKey = queryKey
            completedAt = Date()
            updatedAt = completedAt
            // With later pages kept, paging goes on from where it was.
            // Later pages go down, earlier ones up, whatever was searched by. The last connection has
            // nothing after it.
            if laterPages.isEmpty {
                nextCursor = lastMode ? nil : cursor
                loadedMore = false
            }
            if !(silent && keepsEarlier) { earlierCursor = res.previousPageCursor }
            lastRequest = (f, t, time, arriveBy, maxWalk, stops.forFirstMile(used.firstMile))
            lastOptions = used
            if !silent { history.record(from: searchedFrom, to: to, mode: searchedMode, date: searchedDate, source: source) }
            if itineraries.isEmpty, let line, foundAny {
                // Routes there are, just none on this line: say so and offer all routes (the view).
                lineNotFound = true
                errorMessage = L10n.f("No route with line %@ found.", line)
            } else if itineraries.isEmpty, lastMode, !transit.isEmpty {
                errorMessage = L10n.t("The last connection there has already left. Choose another day.")
            } else if itineraries.isEmpty {
                errorMessage = options.isDefault ? L10n.t("No connections found.")
                    : !options.tickets.isEmpty ? L10n.t("No connection is fully covered by your tickets. Change them in Route options to see all.")
                    : options.maxWalkMinutes < RouteOptions.defaultWalkMinutes ? Reach.ownLimitNote(minutes: options.maxWalkMinutes)
                    : L10n.t("No connections found with these filters.")
                // Say so when the area has no timetable at all (Athens, Malta, Minsk …), not just no route.
                if let gap = await Self.coverageGap(from: f, to: t), token == myToken, itineraries.isEmpty {
                    errorMessage = gap
                }
            }
            // The routes are on screen; cycling and driving follow when the server has them.
            isLoading = false
            applyLiveSources(token: myToken)
            if !silent { (waitingRoutes, waitMarks) = ([], [:]) }
            let here: LatLon? = { if case .currentLocation = searchedFrom { return f } else { return nil } }()
            Task { [weak self] in await self?.addWaitingRoutes(token: myToken, here: here) }
            if !options.comparisonModes.isEmpty, streetKey != key {
                await loadStreetRoutes(from: f, to: t, time: time, arriveBy: arriveBy, walking: res.direct,
                                       modes: options.comparisonModes, key: key, token: myToken)
            }
        } catch {
            guard token == myToken, !Self.isCancellation(error) else { return }
            // A failed refresh of the same search keeps the routes already on screen (a busy server
            // must not empty the list); only a new query or an empty list shows the error.
            if itineraries.isEmpty || (!silent && resultsKey != queryKey) {
                itineraries = []
                comparisons = []
                if options.isSlowSearch, (error as? URLError)?.code == .timedOut {
                    errorMessage = L10n.t("This search took too long. Try again, or choose walking to the first stop.")
                } else {
                    errorMessage = error.localizedDescription
                    failedOffline = TransitousClient.isOffline(error)
                }
            }
        }
    }

    /// "Anywhere within N km" (#223): routes to (or from) any stop in the area, best first, ending (or starting)
    /// at the stop. No paging, live overlays or street comparison: the routes stop short of the place.
    private func areaSearch(from f: LatLon, to t: LatLon, time: Date?, arriveBy: Bool, token myToken: UUID,
                            record: () -> Void) async {
        let start = fromRadiusKm.map { AreaPlan.Area(center: f, radiusKm: $0) }
        let end = toRadiusKm.map { AreaPlan.Area(center: t, radiusKm: $0) }
        do {
            let lists = try await AreaPlan.search(from: f, to: t, time: time, arriveBy: arriveBy, start: start, end: end,
                                                  options: options)
            guard token == myToken else { return }
            let all = AreaPlan.merge(lists, from: start, to: end, arriveBy: arriveBy)
            itineraries = RouteLineFilter.filter(all, line: line)
            (fromArea, toArea) = (start, end)
            comparisons = []; streetRoutes = []; waitingRoutes = []; nextCursor = nil; earlierCursor = nil; walkNote = nil; lastRequest = nil
            resultsKey = queryKey
            completedAt = Date()
            updatedAt = completedAt
            offerForLearning()
            record()
            lineNotFound = itineraries.isEmpty && !all.isEmpty && line != nil
            errorMessage = lineNotFound ? L10n.f("No route with line %@ found.", line ?? "")
                : itineraries.isEmpty ? L10n.t("No stop in this area has a connection. Try a larger radius.") : nil
        } catch {
            guard token == myToken, !Self.isCancellation(error) else { return }
            itineraries = []
            comparisons = []
            errorMessage = error.localizedDescription
        }
    }

    /// Walking to the first stop: a comfortable walk and the usual one asked at once; a long walk wins
    /// only when it arrives clearly earlier (the server alone prefers walking 30 min to save one).
    /// Park & Ride: drive to a station near the start, then ride. First up to 15 min; then, when the
    /// nearest station is more than 5 min away, once more up to that drive + 10 min, so a second station
    /// on another line competes too. Routes that drive most of the way are dropped; nil when none is left.
    private func parkAndRideSearch(from f: LatLon, to t: LatLon, time: Date?, arriveBy: Bool, limit: Int,
                                   options: RouteOptions, stops: PlanStops) async throws -> (res: PlanResponse, drive: Int)? {
        let first = try await TransitousClient.shared.plan(from: f, to: t, time: time, arriveBy: arriveBy,
                                                           maxWalk: limit, options: options, stops: stops)
        var res = first
        var kept = ParkAndRide.sensible(first.itineraries)
        var drive = limit
        var nearest = ParkAndRide.nearestDrive(kept)
        // Not when the user chose a shorter walk (the drive limit follows it): that limit is theirs.
        if limit == ParkAndRide.maxDriveSeconds,
           let wider = ParkAndRide.widerLimit(firstSearch: first.itineraries, kept: kept) {
            try Task.checkCancellation()
            if let second = try? await TransitousClient.shared.plan(from: f, to: t, time: time, arriveBy: arriveBy,
                                                                    maxWalk: wider, options: options, stops: stops) {
                let sensible = ParkAndRide.sensible(second.itineraries)
                // The station nearest by car among both searches (a stop round the corner does not count).
                let near = ParkAndRide.nearestDrive(kept + sensible)
                let more = ParkAndRide.nearStations(sensible, nearest: near)
                if !more.isEmpty { res = second; kept = more; drive = wider; nearest = near }
            }
        }
        parkAndRideNearest = nearest
        return kept.isEmpty ? nil : (res.replacingItineraries(kept), drive)
    }

    private func walkingSearch(from f: LatLon, to t: LatLon, time: Date?, arriveBy: Bool, maxWalk: Int,
                               options: RouteOptions, stops: PlanStops = .none) async throws -> PlanResponse {
        guard options.maxWalkMinutes == RouteOptions.defaultWalkMinutes else {
            return try await TransitousClient.shared.plan(from: f, to: t, time: time, arriveBy: arriveBy,
                                                          maxWalk: maxWalk, options: options, stops: stops)
        }
        async let shortRes = TransitousClient.shared.plan(from: f, to: t, time: time, arriveBy: arriveBy,
                                                          maxWalk: Reach.shortWalkSeconds, options: options, stops: stops)
        async let longRes = TransitousClient.shared.plan(from: f, to: t, time: time, arriveBy: arriveBy,
                                                         maxWalk: maxWalk, options: options, stops: stops)
        let long = try await longRes
        if let short = try? await shortRes, !short.itineraries.isEmpty {
            return long.replacingItineraries(Reach.preferShortWalks(short: short.itineraries, long: long.itineraries))
        }
        return long
    }

    /// Live times and disruptions from other operators (ÖBB, Wiener Linien, search.ch, VRR, ACTV, SL, TfL) where
    /// Transitous has none. The routes are already on screen; corrected copies replace them.
    private func applyLiveSources(token myToken: UUID) {
        let snapshot = itineraries
        guard LiveOverlay.enabled, !snapshot.isEmpty else { return }
        Task { [weak self] in
            let enriched = await LiveOverlay.apply(snapshot, budget: 5)
            guard let self, self.token == myToken else { return }
            self.itineraries = LiveOverlay.replace(self.itineraries, with: enriched)
            await self.addEarlierWays(token: myToken)
            await self.addLateTrains(token: myToken)
        }
    }

    /// The earlier departures that only wait longer at a change (`LongerWait`): for leaving the house
    /// and still knowing a tram goes. Departure searches only (not "Arrive by", "Last", areas, Park & Ride
    /// or via a stop). A refresh keeps the ones on screen until the new ones are in.
    private func addWaitingRoutes(token myToken: UUID, here: LatLon?) async {
        guard let req = lastRequest, !req.arriveBy, timeMode != .lastConnection, fromArea == nil, toArea == nil,
              lastOptions.firstMile != .car, req.stops.vias.isEmpty else {
            (waitingRoutes, waitMarks) = ([], [:])
            return
        }
        let earliest = max(req.time ?? Date(), Date().addingTimeInterval(-60))
        let options = lastOptions
        let start = (point: req.from, stopId: req.stops.from, maxWalk: req.maxWalk)
        // Extras (`PlanBudget`): the person's next search goes first.
        let list = itineraries
        let found = await PlanBudget.$extra.withValue(true) { await LongerWait.search(list, earliest: earliest) { outgoing, readyAt in
            let res = try? await TransitousClient.shared.plan(
                from: start.point, to: outgoing.from.coordinate, time: readyAt, arriveBy: true, maxWalk: start.maxWalk,
                options: options, stops: PlanStops(from: start.stopId, to: outgoing.from.stopId))
            let ways = res?.itineraries.withoutDetours ?? []
            return here.map { Reach.boardingHere(ways, here: $0) } ?? ways
        } }
        guard token == myToken else { return }
        waitingRoutes = found.map(\.0)
        waitMarks = Dictionary(found.map { ($0.0.routeKey, $0.1) }, uniquingKeysWith: { a, _ in a })
    }

    /// Trains due before the searched time that run late enough to be caught: the server plans with the
    /// timetable here and leaves them out, so a second search starts `LateTrains.lookback` earlier and
    /// keeps those that, with live times, have not left yet. Not for "Arrive by" and "Last".
    private func addLateTrains(token myToken: UUID) async {
        guard let req = lastRequest, !req.arriveBy, timeMode != .lastConnection else { return }
        let now = Date()
        let base = req.time ?? now
        // An extra (`PlanBudget`): only while enough of Transitous' allowance is left for the person's next search.
        let options = lastOptions
        guard let res = try? await PlanBudget.$extra.withValue(true, operation: {
                  try await TransitousClient.shared.plan(from: req.from, to: req.to, time: base.addingTimeInterval(-LateTrains.lookback),
                                                         arriveBy: false, maxWalk: req.maxWalk, options: options, stops: req.stops)
              }),
              token == myToken else { return }
        let candidates = LateTrains.candidates(res.itineraries.withoutDetours.uniqueRides, base: base,
                                               known: Set(itineraries.map(\.rideKey)))
        guard !candidates.isEmpty else { return }
        let enriched = await LiveOverlay.apply(candidates, budget: 4)
        guard token == myToken else { return }
        let late = LateTrains.stillReachable(enriched, base: base, now: Date(), known: Set(itineraries.map(\.rideKey)))
        guard !late.isEmpty else { return }
        itineraries = Self.timetableOrder(itineraries + RouteLineFilter.filter(late, line: line), arriveBy: false)
    }

    /// Live times broke a change on a route that has not started yet: the earlier way that still
    /// catches the same connection joins the list (`CatchEarlier`). The server never lists it by
    /// itself: it leaves earlier and arrives at the same time, so it looks like the worse route.
    private func addEarlierWays(token myToken: UUID) async {
        // Via a station: the earlier way is planned without it and could miss it.
        guard timeMode != .lastConnection, lastRequest?.stops.vias.isEmpty != false else { return }
        let now = Date()
        // One search per connection to catch: routes that only differ after it would find the same way there.
        var seen = Set<String>()
        let broken = itineraries.filter {
            guard let t = CatchEarlier.target($0, changes: SmartRouting.changes($0, at: now), at: now) else { return false }
            return seen.insert(t.key).inserted
        }
        guard !broken.isEmpty else { return }
        // A couple of searches at most, side by side; the plan cache answers the same ones on the next refresh.
        let options = lastOptions
        // Extras (`PlanBudget`): the person's next search goes first.
        let found: [Itinerary] = await PlanBudget.$extra.withValue(true) {
            await withTaskGroup(of: Itinerary?.self) { group in
                for it in broken.prefix(2) {
                    group.addTask { await CatchEarlier.search(it, at: now, options: options)?.route }
                }
                var out: [Itinerary] = []
                for await r in group { if let r { out.append(r) } }
                return out
            }
        }
        guard token == myToken else { return }
        var known = Set(itineraries.map(\.rideKey))
        let fresh = RouteLineFilter.filter(found, line: line).filter { known.insert($0.rideKey).inserted }
        guard !fresh.isEmpty else { return }
        itineraries = Self.timetableOrder(itineraries + fresh, arriveBy: lastRequest?.arriveBy ?? false)
    }

    /// One request per mode, side by side: cycling comes back in about a second, driving
    /// through a big city can take ten. Each shows as soon as it arrives; a failed one is asked
    /// again on the next refresh, the others then come from the cache.
    private func loadStreetRoutes(from f: LatLon, to t: LatLon, time: Date?, arriveBy: Bool, walking: [Itinerary],
                                  modes: [String], key: String, token myToken: UUID) async {
        var complete = true
        await withTaskGroup(of: [Itinerary]?.self) { group in
            for mode in modes {
                group.addTask {
                    // An extra (`PlanBudget`): cached for 15 min, asked again on the next refresh if dropped.
                    try? await PlanBudget.$extra.withValue(true) {
                        try await TransitousClient.shared.streetRoutes(from: f, to: t, time: time, arriveBy: arriveBy, mode: mode)
                    }
                }
            }
            for await found in group {
                guard token == myToken, !Task.isCancelled else { complete = false; continue }
                guard let found else { complete = false; continue }
                streetRoutes += found
                comparisons = Self.comparisons(direct: walking + streetRoutes, listed: itineraries, enabled: true)
            }
        }
        if complete, token == myToken { streetKey = key }
    }

    func loadMore() async {
        guard let req = lastRequest, let cursor = nextCursor, !isLoadingMore else { return }
        // The search these results belong to. A refresh of the same search meanwhile (every minute
        // for "now") is no reason to drop the page the user just asked for.
        let key = resultsKey
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            var page: String? = cursor
            var fresh: [Itinerary] = []
            var asked = 0
            // With a line filter (#323) a page may hold no route with the line: up to `extraPages` more.
            repeat {
                guard let c = page else { break }
                let res: PlanResponse
                do {
                    res = try await TransitousClient.shared.plan(from: req.from, to: req.to, time: req.time,
                                                                 arriveBy: req.arriveBy, pageCursor: c, maxWalk: req.maxWalk,
                                                                 options: lastOptions, stops: req.stops)
                } catch where TransitousClient.isBadPageCursor(error) {
                    // The page link no longer fits (HTTP 400): no further page, keep what was found so far.
                    page = nil
                    break
                }
                // Another search started meanwhile: these results belong to the old query.
                guard resultsKey == key, queryKey == key else { return }
                let known = Set(itineraries.map(\.id))
                let knownRides = Set((itineraries + fresh).map(\.rideKey))
                var more = res.itineraries.withoutDetours.uniqueRides
                    .filter { !known.contains($0.id) && !knownRides.contains($0.rideKey) }
                if lastOptions.firstMile == .car {
                    more = ParkAndRide.nearStations(ParkAndRide.sensible(more), nearest: parkAndRideNearest)
                }
                if timeMode == .lastConnection { more = LastConnection.upcoming(more.filter { !$0.isDirect }) }
                fresh += RouteLineFilter.filter(more, line: line)
                page = res.nextPageCursor
                asked += 1
            } while line != nil && fresh.isEmpty && asked <= RouteLineFilter.extraPages
            guard resultsKey == key, queryKey == key else { return }
            itineraries = Self.timetableOrder(itineraries + fresh, arriveBy: req.arriveBy)
            offerForLearning()
            nextCursor = page
            loadedMore = true
        } catch {
            if !Self.isCancellation(error) { errorMessage = error.localizedDescription }
        }
    }

    /// Routes from further pages ("Later connections") that a refresh of the first page does not bring
    /// again: the rides beyond the fresh page's last one (searching by departure: leaving later;
    /// "Arrive by": arriving later). Walks and rides the fresh page lists are left out.
    nonisolated static func laterPages(of previous: [Itinerary], after fresh: [Itinerary], arriveBy: Bool) -> [Itinerary] {
        let rides = fresh.filter { !$0.isDirect }
        var known = Set(fresh.map(\.rideKey))
        if arriveBy {
            guard let edge = rides.map(\.endTime).max() else { return [] }
            return previous.filter { !$0.isDirect && $0.endTime > edge && known.insert($0.rideKey).inserted }
        }
        guard let edge = rides.map(\.startTime).max() else { return [] }
        return previous.filter { !$0.isDirect && $0.startTime > edge && known.insert($0.rideKey).inserted }
    }

    /// Loads the page before the first route ("Earlier connections", above the list): trains that left
    /// before the searched time, or ("Arrive by", "Last") that arrive earlier.
    func loadEarlier() async {
        guard let req = lastRequest, let cursor = earlierCursor, !isLoadingMore else { return }
        let myToken = token
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let res = try await TransitousClient.shared.plan(from: req.from, to: req.to, time: req.time,
                                                             arriveBy: req.arriveBy, pageCursor: cursor, maxWalk: req.maxWalk,
                                                             options: lastOptions, stops: req.stops)
            guard token == myToken else { return }
            let known = Set(itineraries.map(\.id))
            let knownRides = Set(itineraries.map(\.rideKey))
            var fresh = RouteLineFilter.filter(res.itineraries.withoutDetours.uniqueRides, line: line)
                .filter { !known.contains($0.id) && !knownRides.contains($0.rideKey) && !$0.isDirect }
            if lastOptions.firstMile == .car {
                fresh = ParkAndRide.nearStations(ParkAndRide.sensible(fresh), nearest: parkAndRideNearest)
            }
            if timeMode == .lastConnection { fresh = LastConnection.upcoming(fresh) }
            itineraries = Self.timetableOrder(itineraries + fresh, arriveBy: timeMode == .arriveBy)
            keepsEarlier = true
            offerForLearning()
            earlierCursor = res.previousPageCursor
        } catch {
            // The page link no longer fits (HTTP 400): no earlier page instead of an error, for this search only.
            if TransitousClient.isBadPageCursor(error) { if token == myToken { earlierCursor = nil }; return }
            if !Self.isCancellation(error) { errorMessage = error.localizedDescription }
        }
    }

    /// A live refresh after "Earlier connections": the earlier routes already on screen stay above the
    /// refreshed ones (the refresh itself starts at the searched time).
    nonisolated static func keepingEarlier(_ fresh: [Itinerary], previous: [Itinerary]) -> [Itinerary] {
        guard let first = fresh.filter({ !$0.isDirect }).map(\.startTime).min() else { return fresh }
        let known = Set(fresh.map(\.rideKey))
        return previous.filter { !$0.isDirect && $0.startTime < first && !known.contains($0.rideKey) } + fresh
    }

    /// Walking there is listed first when it is a real choice (`StreetComparison.walkIsAChoice`):
    /// about as fast as the best ride, the only way, or there before any ride door to door.
    nonisolated static func merge(transit: [Itinerary], direct: [Itinerary]) -> [Itinerary] {
        // Only walking joins the list; cycling and driving are shown as a comparison.
        guard let walk = StreetComparison.walk(in: direct) else { return transit }
        guard !transit.isEmpty else { return [walk] }
        return StreetComparison.walkIsAChoice(walk, transit: transit) ? [walk] + transit : transit
    }

    /// Street modes to compare. Walking is left out when it is already in the list of routes.
    nonisolated static func comparisons(direct: [Itinerary], listed: [Itinerary], enabled: Bool) -> [StreetComparison] {
        guard enabled else { return [] }
        let listedIds = Set(listed.map(\.id))
        let best = listed.filter { !$0.isDirect }.map(\.duration).min()
        return StreetComparison.from(direct).filter {
            !($0.mode == "WALK" && listedIds.contains($0.itinerary.id)) && $0.isRealistic(bestTransit: best)
        }
    }

    /// No route found: is there any departure within 2 km of the start and of the destination?
    /// Stops alone are not enough (Athens has stops but no trips in the data). An unanswered
    /// check counts as covered: no claim without evidence.
    nonisolated static func coverageGap(from: LatLon, to: LatLon) async -> String? {
        async let start = hasService(near: from)
        async let end = hasService(near: to)
        let (s, e) = await (start, end)
        return coverageMessage(startCovered: s, destinationCovered: e)
    }

    nonisolated static func hasService(near point: LatLon) async -> Bool {
        guard let res = try? await TransitousClient.shared.departures(near: point, radius: 2000, count: 1) else { return true }
        return !res.stopTimes.isEmpty
    }

    nonisolated static func coverageMessage(startCovered: Bool, destinationCovered: Bool) -> String? {
        switch (startCovered, destinationCovered) {
        case (false, false): return L10n.t("No timetable data for this area yet. Publit uses open timetables (Transitous), and none are published here.")
        case (false, true): return L10n.t("No timetable data around the start yet. Publit uses open timetables (Transitous), and none are published there.")
        case (true, false): return L10n.t("No timetable data around the destination yet. Publit uses open timetables (Transitous), and none are published there.")
        case (true, true): return nil
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let e = error as? URLError, e.code == .cancelled { return true }
        return false
    }
}

struct SharedTicketFile: Identifiable {
    let id = UUID()
    let url: URL
}

enum AppTab: Hashable { case nearby, plan, tickets, favorites }

/// Which tabs the tab bar shows (wish #44 "Menu bar configurable"): Tickets can be left out by
/// people who keep no tickets in Publit. Nearby, Plan and Saved always stay.
enum TabBar {
    static let ticketsKey = "tabBarTickets"
    static var showsTickets: Bool { UserDefaults.standard.object(forKey: ticketsKey) as? Bool ?? true }
}

@MainActor
@Observable
final class AppState {
    var tab: AppTab = .nearby
    /// Plan tab: trips for later (tonight, next week).
    let plan: PlanModel = {
        let m = PlanModel()
        m.timeMode = .departAt
        return m
    }()
    /// Nearby tab: "from here, now".
    let goNow = PlanModel()
    /// Set by publit:// links (calendar events, Live Activity buttons).
    var deepLink: DeepLink?
    /// PDF/image handed to the app by iOS Open In / Copy to Publit.
    var sharedTicketFile: SharedTicketFile?
    /// A GTFS timetable (.zip) handed to the app by iOS Open In / Copy to Publit (#171).
    var sharedTimetableFile: SharedTicketFile?
    /// Nearby shows "Where to now?" results (also opened by Siri: "Take me home").
    var showGoNow = false
    /// The first departure board is on screen (or could not load): the launch animation may end.
    var firstBoardReady = false
    /// Raised when a shared place arrives: sheets (settings, place search) close themselves.
    var dismissToken = 0
    /// Where the person is now, for names in links (`publit://place?name=…`, `publit://plan?to=…`):
    /// "mega mall" means the one nearby. Set by the app once the location manager is there.
    @ObservationIgnored var nearHere: @MainActor () async -> LatLon? = { nil }

    func open(_ url: URL) {
        if url.isFileURL, url.pathExtension.lowercased() == "zip" {
            deepLink = nil
            sharedTimetableFile = SharedTicketFile(url: url)
            return
        }
        if url.isFileURL, Features.passes {
            deepLink = nil
            tab = .tickets
            sharedTicketFile = SharedTicketFile(url: url)
            return
        }
        guard let link = DeepLink(url: url) else { return }
        if !Features.passes, case .ticket = link { return }
        if !Features.passes, case .tripTickets = link { return }
        // The default ticket link opens the Tickets tab.
        if case .ticket(nil) = link { tab = .tickets; deepLink = nil; return }
        switch link {
        case .trip, .route: tab = .plan
        case .stop: tab = .nearby
        case .ticket, .tripTickets, .go: break
        case .alternatives(let from, let to):
            // A change at risk: other routes from the change stop (or from here) to the destination, leaving now.
            deepLink = nil
            func place(_ s: DeepLink.Spot, _ kind: String) -> SavedPlace {
                SavedPlace(id: "\(kind)|\(s.lat),\(s.lon)", name: s.name, subtitle: nil, lat: s.lat, lon: s.lon, stopId: s.stopId)
            }
            routeShared(to: place(to, "dest"))
            if let from { plan.from = .place(place(from, "stop")) }
            return
        case .place(let name, let lat, let lon):
            // Shared from Google Maps or another map app: the Plan tab with routes there from here, leaving now.
            deepLink = nil
            if let lat, let lon {
                routeShared(to: SavedPlace(id: "shared|\(lat),\(lon)", name: name, subtitle: nil, lat: lat, lon: lon, stopId: nil))
            } else {
                routeShared(to: nil)
                Task {
                    if let m = try? await TransitousClient.shared.geocode(name, near: await nearHere()).first {
                        routeShared(to: SavedPlace(match: m))
                    } else {
                        plan.showError(L10n.f("No place found for “%@”.", name))
                    }
                }
            }
            return
        case .plan(let from, let to):
            // A link from the Shortcuts app or another app: routes leaving now, from here unless it names a start.
            deepLink = nil
            routeShared(to: nil)
            Task {
                let here = await nearHere()
                // A start at the current position (Shortcuts' "Current Location") stays "Current location".
                let atHere = from?.at.flatMap { a in here.map { Self.sameSpot(a, $0) } } ?? false
                let start: SavedPlace?
                if let from, !atHere {
                    guard let s = await resolve(from, near: here, kind: "from") else { return }
                    start = s
                } else {
                    start = nil
                }
                guard let dest = await resolve(to, near: start?.coordinate ?? here, kind: "to") else { return }
                routeShared(to: dest)
                if let start { plan.from = .place(start) }
            }
            return
        }
        deepLink = link
    }

    /// One end of a `publit://plan` link as a place: coordinates as they are, a name searched near `near`.
    private func resolve(_ end: DeepLink.PlanEnd, near: LatLon?, kind: String) async -> SavedPlace? {
        if let at = end.at {
            // Named after its street when the system knows it: "48.20849, 16.37315" says nothing in a route.
            let name = await Self.streetName(at: at) ?? String(format: "%.5f, %.5f", at.lat, at.lon)
            return SavedPlace(id: "\(kind)|\(at.apiValue)", name: name,
                              subtitle: nil, lat: at.lat, lon: at.lon, stopId: nil)
        }
        if let m = try? await TransitousClient.shared.geocode(end.text, near: near).first { return SavedPlace(match: m) }
        plan.showError(L10n.f("No place found for “%@”.", end.text))
        return nil
    }

    /// Street and number at a point, nil when unknown or offline. Asked from the transit server, which gets
    /// these coordinates with the route search of the same link anyway: a link opens without the person
    /// choosing the point, so it goes to nobody else (review of #415; Android: `PlanViewModel.addressAt`).
    nonisolated static func streetName(at point: LatLon) async -> String? {
        // At most 2.5 s (as on Android): a slow answer must not hold up opening the link.
        await withTaskGroup(of: String?.self) { group in
            group.addTask { streetName(in: (try? await TransitousClient.shared.reverseGeocode(at: point)) ?? []) }
            group.addTask { try? await Task.sleep(nanoseconds: 2_500_000_000); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// The nearest address, else the nearest named place that is not a stop (`MapPick.label` on Android).
    nonisolated static func streetName(in matches: [GeocodeMatch]) -> String? {
        guard let m = matches.first(where: { $0.type == "ADDRESS" })
                ?? matches.first(where: { !$0.isStop && !$0.name.isEmpty }) else { return nil }
        let street = [m.street, m.houseNumber].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        return street.isEmpty ? (m.name.isEmpty ? nil : m.name) : street
    }

    /// Two positions less than about 150 m apart (a phone's fix moves a little between two readings).
    nonisolated static func sameSpot(_ a: LatLon, _ b: LatLon) -> Bool {
        abs(a.lat - b.lat) < 0.0014 && abs(a.lon - b.lon) < 0.0014 / max(0.2, cos(a.lat * .pi / 180))
    }

    /// A place shared from another app: always the Plan tab, from the current location, leaving now,
    /// with nothing left open on top (settings, place search, "Where to now?").
    /// `nil` while the place is still being looked up: the tab is already there.
    func routeShared(to place: SavedPlace?) {
        dismissToken &+= 1
        showGoNow = false
        tab = .plan
        guard let place else { return }
        plan.from = .currentLocation
        plan.to = .place(place)
        plan.source = .shared
        plan.timeMode = .now
        plan.date = .now
        plan.searchStarted = true
    }

    /// A calendar event as the destination: the Plan tab from here, arriving a few minutes before it
    /// starts, with the routes searched at once. The routes then say when to leave.
    func route(to appointment: CalendarAppointment, place: SavedPlace, now: Date = .now) {
        dismissToken &+= 1
        showGoNow = false
        plan.from = .currentLocation
        plan.to = .place(place)
        plan.appointment = appointment
        plan.source = .calendar
        plan.timeMode = .arriveBy
        plan.date = max(appointment.arriveBy, now.addingTimeInterval(60))
        plan.searchStarted = true
        tab = .plan
    }

    /// Routes from the current location to `place`, leaving now (Nearby → "Where to now?").
    func goNow(to place: SavedPlace, source: RecentSearch.Source = .map) {
        goNow.from = .currentLocation
        goNow.to = .place(place)
        goNow.source = source
        goNow.timeMode = .now
        tab = .nearby
        showGoNow = true
    }

    /// Route filters apply to Plan and to "Where to now?" alike, and are kept for the next launch.
    var routeOptions: RouteOptions { plan.options }

    func setRouteOptions(_ options: RouteOptions) {
        plan.options = options
        goNow.options = options
        options.save()
    }

    func route(to place: SavedPlace, source: RecentSearch.Source = .map) {
        if plan.from == .place(place) { plan.from = .currentLocation }
        plan.to = .place(place)
        plan.source = source
        tab = .plan
    }

    /// A saved connection (#28): the Plan tab from its start to its destination, leaving now.
    func route(_ connection: SavedConnection) {
        dismissToken &+= 1
        showGoNow = false
        plan.from = .place(connection.from)
        plan.to = .place(connection.to)
        plan.source = .favorite
        plan.timeMode = .now
        plan.date = .now
        plan.searchStarted = true
        tab = .plan
    }

    /// A commute (#444): the Plan tab from its start to its destination, arriving by the commute's time,
    /// so the connection Publit picked is among the routes (card on Nearby).
    func route(_ connection: SavedConnection, arriveBy target: Date, departs: Bool = false, now: Date = .now) {
        route(connection)
        plan.timeMode = departs ? .departAt : .arriveBy
        plan.date = departs ? max(target, now) : max(target, now.addingTimeInterval(60))
    }

    /// A commute's next day (or now, when there is none within a week): Plan with its "Arrive by" or "Leave at".
    func route(_ connection: SavedConnection, commute: Commute, now: Date = .now) {
        guard let at = CommuteSchedule.next(commute, after: now) else { route(connection); return }
        route(connection, arriveBy: at, departs: commute.departs, now: now)
    }

    /// Plan tab with tonight's last connection to `place`, from here.
    func lastConnection(to place: SavedPlace, source: RecentSearch.Source = .favorite) {
        route(to: place, source: source)
        plan.timeMode = .lastConnection
        plan.date = .now
        plan.searchStarted = true
    }

    /// Plan tab from one stop to another (a stop picked on a line's trip).
    func route(from start: SavedPlace, to place: SavedPlace, source: RecentSearch.Source = .line) {
        plan.from = .place(start)
        plan.to = .place(place)
        plan.source = source
        tab = .plan
    }

    /// Plan tab with `place` as the start; the destination stays unless it is the same place.
    func route(from place: SavedPlace, source: RecentSearch.Source = .map) {
        if plan.to == .place(place) { plan.to = nil }
        plan.source = source
        plan.from = .place(place)
        tab = .plan
    }

    /// A shared route that can no longer be fetched: the same places in the Plan tab, at the shared time
    /// if it is still ahead, otherwise now.
    func searchAgain(_ r: SharedRoute, now: Date = .now) {
        let key = "\(Int64(r.departure.timeIntervalSince1970))"
        plan.from = .place(SavedPlace(id: "shared-from-\(key)", name: r.fromName, subtitle: nil, lat: r.from.lat, lon: r.from.lon, stopId: nil))
        plan.to = .place(SavedPlace(id: "shared-to-\(key)", name: r.toName, subtitle: nil, lat: r.to.lat, lon: r.to.lon, stopId: nil))
        plan.timeMode = .departAt
        plan.date = max(r.departure, now)
        plan.searchStarted = true
        deepLink = nil
        tab = .plan
    }

    /// Preset state for UI tests and store screenshots (`PUBLIT_DEMO=munich`, or `carinthia` for a trip where data is missing).
    func applyDemo(_ name: String?) {
        switch name {
        case "munich":
            plan.from = .place(SavedPlace(id: "demo-marienplatz", name: "Marienplatz", subtitle: "München",
                                          lat: 48.1372, lon: 11.5755, stopId: nil))
            plan.to = .place(SavedPlace(id: "demo-muc", name: "Flughafen München", subtitle: nil,
                                        lat: 48.3537, lon: 11.7861, stopId: nil))
        case "carinthia":
            // Where data is missing: the plan says so before the connections.
            plan.from = .place(SavedPlace(id: "demo-klagenfurt", name: "Klagenfurt Hbf", subtitle: "Kärnten",
                                          lat: 46.6177, lon: 14.3113, stopId: nil))
            plan.to = .place(SavedPlace(id: "demo-villach", name: "Villach Hbf", subtitle: "Kärnten",
                                        lat: 46.6167, lon: 13.8483, stopId: nil))
        case "vienna-bratislava":
            // Marketing shots: door to door across the border.
            plan.from = .place(SavedPlace(id: "demo-karlsplatz", name: "Karlsplatz", subtitle: "Wien",
                                          lat: 48.2003, lon: 16.3699, stopId: nil))
            plan.to = .place(SavedPlace(id: "demo-bratislava", name: "Hlavné námestie", subtitle: "Bratislava",
                                        lat: 48.1435, lon: 17.1088, stopId: nil))
            // Next weekday morning, so a night run still finds the regular trains.
            var day = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
            while Calendar.current.isDateInWeekend(day) { day = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day }
            plan.timeMode = .departAt
            plan.date = Calendar.current.date(bySettingHour: 8, minute: 30, second: 0, of: day) ?? day
        case "vienna-via", "via-handoff":
            // Two stops on the way, one ridden through and one with a stay: how "Add stop" looks.
            plan.from = .place(SavedPlace(id: "demo-wien-hbf", name: "Wien Hbf", subtitle: "Wien",
                                          lat: 48.1852, lon: 16.3775, stopId: nil))
            plan.to = .place(SavedPlace(id: "demo-salzburg", name: "Salzburg Hbf", subtitle: "Salzburg",
                                        lat: 47.8128, lon: 13.0457, stopId: nil))
            let stops = [(SavedPlace(id: "demo-stpoelten", name: "St. Pölten Hbf", subtitle: nil, lat: 48.2079, lon: 15.6248, stopId: nil), 0),
                         (SavedPlace(id: "demo-linz", name: "Linz Hbf", subtitle: nil, lat: 48.2903, lon: 14.2913, stopId: nil), 30)]
            #if DEBUG
            // Resolve neither stop over the network when testing the handoff itself.
            if name == "via-handoff" {
                for ((place, stay), id) in zip(stops, ["at-Railway-Current-Reference-Data-2026_Pat:43:4848",
                                                       "at-Railway-Current-Reference-Data-2026_Pat:44:41164"]) {
                    plan.addVia(PlanVia(place: place, stopId: id, stayMinutes: stay))
                }
                return
            }
            #endif
            Task { @MainActor in
                for (place, stay) in stops {
                    if let via = await PlanVia.resolve(place, stay: stay) { plan.addVia(via) }
                }
                plan.searchStarted = true
            }
            return
        default:
            return
        }
        plan.searchStarted = true
    }
}

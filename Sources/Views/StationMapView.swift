import SwiftUI
import MapKit

/// State of the transit map: stations, line shapes and moving vehicles for what is on screen.
/// Heavy work (grouping, polyline decoding) runs off the main thread; the 2-second tick only
/// interpolates positions along already decoded shapes.
@MainActor
@Observable
final class TransitMapModel {
    var content = TransitMapContent()
    var stationsHidden = false
    var liveHidden = false
    /// Zoomed out past the detail view: the city view or only trains, thin lines (see `citySpan`).
    var liveOverview = false
    /// What the live layer shows at the current zoom (detail, city view, trains only).
    @ObservationIgnored private var liveTier = LiveMap.Tier.detail
    var isLoadingLive = false
    var liveError: String?
    var stationsError: String?
    /// A failed station download is tried again by the 2 s tick (before, only moving the map did).
    @ObservationIgnored private var stationsRetryAt: Date?
    /// The first live layer arrived; later refreshes update silently.
    var hasLive = false
    @ObservationIgnored private var liveRetryAt: Date?

    var filter = ModeFilter() { didSet { if filter != oldValue { rebuildLive(); bumpStations() } } }
    var showStations = true { didSet { if showStations != oldValue { bumpStations(); rebuildLive(); noticeBox = nil; queueNotices(force: true) } } }
    var showLines = true { didSet { if showLines != oldValue { publishShapes() } } }
    var showVehicles = true { didSet { if showVehicles != oldValue { tick() } } }
    /// Settings → Map: lines and vehicles also when zoomed out past the detail view (trains only).
    var overviewLines = true { didSet { if overviewLines != oldValue { publishShapes() } } }
    var overviewVehicles = false { didSet { if overviewVehicles != oldValue { tick() } } }
    private var linesShown: Bool { showLines && (!liveOverview || overviewLines) }
    /// Over a city vehicles follow the normal "Vehicles" switch (Dec 2026: buses and trams move there
    /// too); only over a region and wider the "Vehicles when zoomed out" switch decides.
    private var vehiclesShown: Bool { showVehicles && (liveTier != .overview || overviewVehicles) }
    var showSharing = false { didSet { if showSharing != oldValue { Task { await loadRentals(force: true) } } } }
    /// The "Notices" layer (UI rework step 9): the stops notices change, from the map's `notices/effects`, as the map page
    /// draws them. Loaded for the same view as the stations, and only while the stations are shown.
    var showNotices = false { didSet { if showNotices != oldValue { noticeBox = nil; queueNotices(force: true) } } }
    /// The notice layer could not be loaded for this view: said over the map, and the layer shows nothing (never the last view's pins).
    var noticesError: String?
    /// The map cut the notice layer at its cap: said over the map, never shown as "no notices".
    var noticesTruncated = false

    @ObservationIgnored private var region: MKCoordinateRegion?
    @ObservationIgnored private var allStations: [MapStation] = []
    /// The map's live vehicles of the last answer, at their reported positions (`realtime/vehicles`).
    @ObservationIgnored private var liveVehicles: [LiveVehicle] = []
    @ObservationIgnored private var shapes: [String: LineShape] = [:]
    @ObservationIgnored private var liveBox: (min: LatLon, max: LatLon, at: Date)?
    @ObservationIgnored private var rentalBox: (min: LatLon, max: LatLon, at: Date)?
    @ObservationIgnored private var regionTask: Task<Void, Never>?
    @ObservationIgnored private var stationsTask: Task<Void, Never>?
    @ObservationIgnored private var liveTask: Task<Void, Never>?
    @ObservationIgnored private var rentalsTask: Task<Void, Never>?
    @ObservationIgnored private var stationsBusy = false
    @ObservationIgnored private var rentalsBusy = false
    @ObservationIgnored private var stationsQueued = false
    @ObservationIgnored private var liveQueued = false
    @ObservationIgnored private var rentalsQueued = false
    @ObservationIgnored private var noticeBox: (min: LatLon, max: LatLon, at: Date)?
    @ObservationIgnored private var noticesTask: Task<Void, Never>?
    @ObservationIgnored private var noticesBusy = false
    @ObservationIgnored private var noticesQueued = false
    @ObservationIgnored private var noticesRetryAt: Date?
    @ObservationIgnored private var active = true
    @ObservationIgnored private var stationCoverage: MapStopCache.Coverage?
    @ObservationIgnored private var rawStops: [MapStop] = []
    @ObservationIgnored private var separation = MapStation.Separation.none

    /// Spans (degrees latitude) above which a layer is not loaded: too much to show or download.
    static let maxStationSpan = 0.08
    static let maxLiveSpan = 0.06
    /// Up to this span (a city and its outskirts, about 40 km) the map looks like Apple Maps' transit
    /// view: metros and trains in colour, trams as grey lines, the big stations named. From server
    /// zoom 10 on, map/trips sends every mode; all of Vienna is about 600 KB a minute (measured 2.12.2026).
    /// Dec 2026: 0.6 (was 0.35, about 40 km): on a phone the span is the tall side, so at 0.35 the metros
    /// already vanished at the zoom Apple Maps still shows a whole city's network. Measured over Vienna,
    /// 0.65 costs about 10 % more download than 0.35 (the outskirts are sparse).
    static let citySpan = 0.6
    /// Buses join the city view's grey lines up to this span. Dec 2026: the whole city view (was 0.15),
    /// quieter than the trams (`LiveMap.lineAlpha`): people want every line on the map and hide what
    /// they do not need with the mode filter at the top. The server sends them anyway from zoom 10.
    static let cityBusSpan = citySpan
    /// Up to this span (about a region, 300 km) trains stay on the map, as dots on thin lines.
    /// The server sends only rail at that zoom: one answer of a few hundred KB a minute.
    static let regionalSpan = 3.0
    /// Up to this span (a large country or several, about 1000 km) long-distance trains stay on the
    /// map. Asked for at zoom 6, the server sends only high-speed, long-distance and night trains
    /// (and coaches, dropped here): about 1 MB every two minutes. All of Europe would be 4–11 MB
    /// an answer (measured 29.11.2026); wider than this the rail network alone is shown.
    static let maxOverviewSpan = 10.0
    static let maxRentalSpan = 0.03
    // How far ahead trips are asked for depends on the zoom: `LiveMap.window` (5 min close in, 15 over a
    // city, 30 over a region), so the zoomed-out network is drawn whole, not only where a vehicle runs now.
    static var refreshEvery: TimeInterval { Energy.interval(30) }
    /// Zoomed out a dot moves a pixel in minutes: fetch less often, it saves battery and data.
    static var overviewRefreshEvery: TimeInterval { Energy.interval(60) }
    /// Long-distance trains across countries: a dot moves a pixel in several minutes.
    static var wideRefreshEvery: TimeInterval { Energy.interval(120) }
    private var liveRefreshEvery: TimeInterval {
        guard liveOverview else { return Self.refreshEvery }
        return (region?.span.latitudeDelta ?? 0) > Self.regionalSpan ? Self.wideRefreshEvery : Self.overviewRefreshEvery
    }
    static var tickSeconds: TimeInterval { Energy.interval(2) }
    /// Height of the map in points for the badge spacing (`LiveMap.declutter`): about an iPhone's.
    static let assumedMapHeight = 700.0
    /// Over a region, the biggest stations stay named up to this span (about 110 km); wider, the base
    /// map's town names are enough.
    static let overviewHubSpan = 1.0
    static var glideSeconds: TimeInterval { LiveMap.glide(tick: tickSeconds) }

    func regionChanged(_ r: MKCoordinateRegion) {
        region = r
        regionTask?.cancel()
        regionTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            guard self.active else { return }
            self.queueLoads()
            self.tick()
        }
    }

    /// A new camera rectangle only replaces the debounce, not the already running downloads.
    /// One flight per layer finishes; if the camera moved, fetch just the latest interest next.
    private func queueLoads() {
        guard active, let region else { return }
        if stationsBusy { stationsQueued = true }
        else { stationsTask = Task { await loadStations(region) } }
        if isLoadingLive { liveQueued = true }
        else { liveTask = Task { await loadLive(force: false) } }
        if rentalsBusy { rentalsQueued = true }
        else { rentalsTask = Task { await loadRentals(force: false) } }
        queueNotices(force: false)
    }

    /// One notice download at a time; a newer view waits for it and is read next.
    private func queueNotices(force: Bool) {
        // Off and nothing left on the map: nothing to load or clear.
        guard active, showNotices || !content.notices.isEmpty || noticesError != nil || noticesTruncated else { return }
        if noticesBusy { noticesQueued = true; return }
        noticesTask = Task { await loadNotices(force: force) }
    }

    func pause() {
        active = false
        regionTask?.cancel(); stationsTask?.cancel(); liveTask?.cancel(); rentalsTask?.cancel(); noticesTask?.cancel()
        buildGeneration = UUID()
        // A cancelled download or build leaves nothing new: load the live layer again on resume
        // instead of waiting out the 30 s refresh.
        liveBox = nil
        noticeBox = nil
    }

    func resume() {
        active = true
        if let region { regionChanged(region) }
    }

    /// Called every `tickSeconds` while the map is open. Positions are for the end of the glide
    /// (`glideSeconds` ahead): the pin glides there and arrives just when the vehicle does.
    func tick(now: Date = .now) {
        guard active, let r = region else { return }
        let (lo, hi) = Self.box(r, grow: 0.1)
        // The map gives positions, not runs along a shape: a vehicle stands where it was last reported.
        let tier = liveTier, f = filter
        var list: [LiveVehicle] = !vehiclesShown || liveHidden ? [] : liveVehicles.filter {
            $0.coordinate.lat >= lo.lat && $0.coordinate.lat <= hi.lat && $0.coordinate.lon >= lo.lon && $0.coordinate.lon <= hi.lon
                && f.allows($0.mode) && LiveMap.moves($0.mode, tier: tier)
        }.map { v -> LiveVehicle in
            var v = v
            v.compact = tier != .detail
            v.dotSize = LiveMap.dotSize(tier)
            return v
        }
        if list.count > LiveMap.maxVehicles {
            list = Array(list.sorted { LiveMap.rank($0.mode) > LiveMap.rank($1.mode) }.prefix(LiveMap.maxVehicles))
        }
        // Every vehicle is a dot in its kind's colour (`MapPalette`, as on TransitGraph's map page). Only Publit's vehicle
        // pictures (#32) thin out: close in, a picture that would touch another stays a dot.
        if liveTier == .detail { list = LiveMap.declutter(list, metersPerPoint: r.span.latitudeDelta * 111_000 / Self.assumedMapHeight) }
        if list.isEmpty && content.vehicles.isEmpty { return }
        content.vehicles = list
        content.vehiclesVersion += 1
    }

    func refreshIfDue() async {
        if let stationsRetryAt, Date() >= stationsRetryAt, !stationsBusy, let region {
            self.stationsRetryAt = nil
            stationsTask = Task { await loadStations(region) }
        }
        if let liveRetryAt, Date() >= liveRetryAt, !isLoadingLive {
            self.liveRetryAt = nil
            liveTask = Task { await loadLive(force: true) }
        }
        if let box = liveBox, !isLoadingLive, Date().timeIntervalSince(box.at) >= liveRefreshEvery {
            liveTask = Task { await loadLive(force: true) }
        }
        if showSharing, let box = rentalBox, Date().timeIntervalSince(box.at) >= 60 { await loadRentals(force: true) }
        // The notice layer: a failed load is tried again after a while, and a loaded one is read again every few minutes
        // (a notice read or undone in the meantime).
        if let noticesRetryAt, Date() >= noticesRetryAt, !noticesBusy {
            self.noticesRetryAt = nil
            queueNotices(force: true)
        } else if showNotices, let box = noticeBox, !noticesBusy, Date().timeIntervalSince(box.at) >= Self.noticesRefreshEvery {
            queueNotices(force: true)
        }
    }

    /// How often the notice layer is read again while the map stays on one view.
    static var noticesRefreshEvery: TimeInterval { Energy.interval(300) }

    // MARK: Loading

    private func loadStations(_ r: MKCoordinateRegion) async {
        guard active, !Task.isCancelled, !stationsBusy else { return }
        stationsBusy = true
        defer {
            stationsBusy = false
            if stationsQueued, active {
                stationsQueued = false
                if let region { stationsTask = Task { await loadStations(region) } }
            }
        }
        guard r.span.latitudeDelta <= Self.maxStationSpan else {
            stationsHidden = true
            if !content.stations.isEmpty { allStations = []; bumpStations() }
            return
        }
        stationsHidden = false
        // A margin around the screen: stations at the edge have all their platforms, so their pins stay put.
        let (viewLo, viewHi) = Self.box(r, grow: 0)
        let zoom = max(14, min(16, Self.zoom(r)))
        let separate = MapStation.separation(span: r.span.latitudeDelta)
        if (separate != separation || allStations.isEmpty), !rawStops.isEmpty {
            let cached = rawStops
            let grouped = await Task.detached(priority: .userInitiated) { MapStation.group(cached, separation: separate) }.value
            guard !Task.isCancelled else { return }
            separation = separate; allStations = grouped; bumpStations()
        }
        if let stationCoverage, stationCoverage.contains(min: viewLo, max: viewHi, zoom: zoom) { return }
        let (lo, hi) = Self.box(r, grow: 0.3)
        let stops: [MapStop]
        do {
            stops = try await TransitousClient.shared.mapStops(min: lo, max: hi, zoom: zoom)
        } catch {
            if !Task.isCancelled && !(error is CancellationError) && (error as? URLError)?.code != .cancelled {
                stationsError = L10n.t("Stations could not be loaded.")
                stationsRetryAt = Date().addingTimeInterval(5)
            }
            return
        }
        guard !Task.isCancelled else { return }
        stationsError = nil
        rawStops = stops
        let currentSeparate = MapStation.separation(span: region?.span.latitudeDelta ?? r.span.latitudeDelta)
        let grouped = await Task.detached(priority: .userInitiated) { MapStation.group(stops, separation: currentSeparate) }.value
        guard !Task.isCancelled else { return }
        separation = currentSeparate
        allStations = grouped
        // Marked as covered only once its pins are on the map: a download or grouping cut off
        // halfway (map closed, app in the background) used to leave the area "covered" but empty.
        stationCoverage = MapStopCache.Coverage(min: lo, max: hi, zoom: zoom)
        bumpStations()
    }

    /// Centre of what is on screen: the map search prefers places around it.
    var center: LatLon? { region.map { LatLon(lat: $0.center.latitude, lon: $0.center.longitude) } }

    private func bumpStations() {
        let f = filter
        content.stations = !showStations ? [] : f.isActive ? allStations.filter { $0.modes.contains { f.allows($0) } } : allStations
        content.stationsVersion += 1
    }

    private func loadLive(force: Bool) async {
        guard active, !Task.isCancelled, !isLoadingLive, let r = region else { return }
        guard r.span.latitudeDelta <= Self.maxOverviewSpan else {
            liveHidden = true
            liveVehicles = []
            if !content.shapes.isEmpty { content.shapes = []; content.shapesVersion += 1 }
            if !content.hubs.isEmpty { content.hubs = []; content.hubsVersion += 1 }
            return
        }
        // Between detail and overview the answers differ (all modes and fine shapes, or trains only
        // and coarse ones): start over instead of mixing them.
        let span = r.span.latitudeDelta
        let tier: LiveMap.Tier = span <= Self.maxLiveSpan ? .detail : span <= Self.citySpan ? .city : .overview
        let overview = tier != .detail
        if tier != liveTier {
            liveTier = tier
            liveOverview = overview
            liveBox = nil
            liveVehicles = []
            shapes = [:]
            publishShapes()
            tick()
        }
        let wasHidden = liveHidden
        liveHidden = false
        if wasHidden, !liveVehicles.isEmpty { rebuildLive() }
        // Zoomed out with both switched off in Settings: nothing to download.
        guard linesShown || vehiclesShown else { return }
        let (vlo, vhi) = Self.box(r, grow: 0)
        // Small pans stay inside the last (larger) box: no new request.
        if !force, let b = liveBox, vlo.lat >= b.min.lat, vlo.lon >= b.min.lon, vhi.lat <= b.max.lat, vhi.lon <= b.max.lon,
           Date().timeIntervalSince(b.at) < liveRefreshEvery { return }
        let (lo, hi) = Self.box(r, grow: 0.25)
        let now = Date()
        liveBox = (lo, hi, now)
        isLoadingLive = true
        defer {
            isLoadingLive = false
            if liveQueued, active { liveQueued = false; liveTask = Task { await loadLive(force: false) } }
        }
        // The map's live vehicles at their reported positions (`realtime/vehicles`): its answer has no line shapes and
        // no timetable runs, so the lines under the vehicles and the city view's stations are not drawn.
        guard let found = try? await TransitousClient.shared.mapTrips(min: lo, max: hi) else {
            liveBox = nil
            if !Task.isCancelled { liveError = L10n.t("Live layer unavailable. Stations still work."); liveRetryAt = Date().addingTimeInterval(10) }
            return
        }
        guard !Task.isCancelled, tier == liveTier else { liveBox = nil; return }
        liveError = nil; liveRetryAt = nil
        hasLive = true
        liveVehicles = found
        rebuildLive()
    }

    /// The vehicles of the last answer drawn again (also when the filter changes). The map's answer has no line shapes
    /// and no stations of the city view, so none are kept.
    private func rebuildLive() {
        if !shapes.isEmpty { shapes = [:]; publishShapes() }
        if !content.hubs.isEmpty { content.hubs = []; content.hubsVersion += 1 }
        tick()
    }

    private func publishShapes() {
        content.shapes = linesShown && !liveHidden
            ? shapes.values.sorted { LiveMap.rank($0.mode) != LiveMap.rank($1.mode) ? LiveMap.rank($0.mode) < LiveMap.rank($1.mode) : $0.id < $1.id }
            : []
        content.overview = liveOverview
        content.shapesVersion += 1
        // Station names of the city view go with its lines.
        if (!linesShown || liveHidden || liveTier == .detail), !content.hubs.isEmpty { content.hubs = []; content.hubsVersion += 1 }
    }

    private func loadRentals(force: Bool) async {
        guard active, !Task.isCancelled, !rentalsBusy else { return }
        rentalsBusy = true
        defer {
            rentalsBusy = false
            if rentalsQueued, active { rentalsQueued = false; rentalsTask = Task { await loadRentals(force: false) } }
        }
        guard showSharing, let r = region, r.span.latitudeDelta <= Self.maxRentalSpan else {
            if !content.rentals.stations.isEmpty || !content.rentals.vehicles.isEmpty {
                content.rentals = RentalsResponse(); content.rentalsVersion += 1
            }
            rentalBox = nil
            return
        }
        let (vlo, vhi) = Self.box(r, grow: 0)
        if !force, let b = rentalBox, vlo.lat >= b.min.lat, vlo.lon >= b.min.lon, vhi.lat <= b.max.lat, vhi.lon <= b.max.lon { return }
        let (lo, hi) = Self.box(r, grow: 0.25)
        rentalBox = (lo, hi, Date())
        guard let res = try? await TransitousClient.shared.rentals(min: lo, max: hi) else { rentalBox = nil; return }
        guard !Task.isCancelled, showSharing else { return }
        // The whole loaded box: panning inside it does not reload, so nothing may be cut off.
        content.rentals = res.mapSnapshot(min: lo, max: hi)
        content.rentalsVersion += 1
    }

    /// The "Notices" layer for the view (`notices/effects`, round the middle of the screen and a margin, 1 to 50 km). Only while
    /// the stations are shown and close enough to see them, as the map page does. A failed load clears the layer and says so.
    private func loadNotices(force: Bool) async {
        guard active, !Task.isCancelled, !noticesBusy else { return }
        noticesBusy = true
        defer {
            noticesBusy = false
            if noticesQueued, active { noticesQueued = false; noticesTask = Task { await loadNotices(force: false) } }
        }
        guard showNotices, showStations, let r = region, r.span.latitudeDelta <= Self.maxStationSpan else {
            if !content.notices.isEmpty { content.notices = []; content.noticesVersion += 1 }
            noticeBox = nil
            noticesError = nil
            noticesTruncated = false
            noticesRetryAt = nil
            return
        }
        let (vlo, vhi) = Self.box(r, grow: 0)
        if !force, let b = noticeBox, vlo.lat >= b.min.lat, vlo.lon >= b.min.lon, vhi.lat <= b.max.lat, vhi.lon <= b.max.lon { return }
        let (lo, hi) = Self.box(r, grow: 0.25)
        let center = LatLon(lat: r.center.latitude, lon: r.center.longitude)
        // Half the box's diagonal: the circle the server reads covers the whole box.
        let radiusKm = center.distance(to: hi) / 1000
        noticeBox = (lo, hi, Date())
        do {
            let found = try await TransitousClient.shared.noticeEffects(near: center, radiusKm: radiusKm)
            guard !Task.isCancelled, showNotices else { return }
            noticesError = nil
            noticesRetryAt = nil
            noticesTruncated = found.truncated
            content.notices = found.pins
            content.noticesVersion += 1
        } catch {
            noticeBox = nil
            guard !Task.isCancelled, !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
            // No answer for this view: the layer shows nothing (never the last view's pins), and the map says so.
            noticesError = L10n.t("Notices could not be loaded.")
            noticesTruncated = false
            noticesRetryAt = Date().addingTimeInterval(15)
            if !content.notices.isEmpty { content.notices = []; content.noticesVersion += 1 }
        }
    }

    // MARK: Geometry

    static func box(_ r: MKCoordinateRegion, grow: Double) -> (LatLon, LatLon) {
        let dl = r.span.latitudeDelta * (0.5 + grow), dn = r.span.longitudeDelta * (0.5 + grow)
        return (LatLon(lat: r.center.latitude - dl, lon: r.center.longitude - dn),
                LatLon(lat: r.center.latitude + dl, lon: r.center.longitude + dn))
    }

    static func zoom(_ r: MKCoordinateRegion) -> Int {
        // A map without a size yet reports a span that is not a number.
        guard r.span.longitudeDelta.isFinite else { return 14 }
        return Int((log2(360 / min(max(r.span.longitudeDelta, 0.0001), 360))).rounded())
    }
}

/// Interactive map of stations, the lines running around you and their vehicles moving live.
/// Tap a station for its departures, a vehicle for its trip, a bike or scooter for its provider.
struct StationMapView: View {
    /// Behind the panel of the iPad layout: no bar, no Done, the controls clear of the panel.
    let embedded: Bool
    /// Width the panel covers on the left (iPad layout).
    let leadingInset: CGFloat
    /// The Map tab's root: nothing to close or go back to. Planning happens on this map (`AppState.mapPlanner`, UI rework
    /// step 4): the From/To panel over it, the routes drawn on it, their list in a panel at the bottom.
    let root: Bool
    /// The big map of the Map tab in the iPad layout: like the iPhone root, it takes the stops sent to the map
    /// (`AppState.showOnMap`, UI rework step 3). The big map behind Home's panel does not.
    let takesFocus: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(LocationManager.self) private var location
    @Environment(AppState.self) private var app
    @State private var model = TransitMapModel()
    @State private var selection: MapSelection?
    @State private var center: LatLon?
    @State private var showLayers = false
    @State private var query = ""
    @State private var searching = false
    /// Stops from the map (TransitGraph), addresses and places from Apple Maps' autocomplete (as in Plan).
    @State private var placeSearch = PlaceSearchModel()
    @State private var focus: MapFocus?
    @State private var recenter = 0
    /// Stops, places or addresses only (the scope bar under the search field).
    @State private var scope: MapSearchScope = .all
    /// "Find nearby": the category shown on the map, its hits and where it was searched.
    @State private var category: PlaceCategory?
    @State private var categoryHits: [GeocodeMatch] = []
    @State private var categoryVersion = 0
    @State private var categorySearchedIn: MKCoordinateRegion?
    @State private var categoryLoading = false
    @State private var region: MKCoordinateRegion?
    @State private var compassLink = MapCompassLink()
    @AppStorage("mapModes") private var storedModes = ""
    @AppStorage("mapStations") private var showStations = true
    @AppStorage("mapLines") private var showLines = true
    @AppStorage("mapVehicles") private var showVehicles = true
    @AppStorage("mapOverviewLines") private var overviewLines = true
    // Off by default (Dec 2026, like Apple Maps' transit view: lines only); a new key, so it is off for everyone once.
    @AppStorage("mapOverviewVehiclesOn") private var overviewVehicles = false
    /// Publit's own vehicle pictures instead of the line badges (#32); off by default.
    @AppStorage(VehicleIconKind.defaultsKey) private var vehicleIcons = false
    // On by default since 10.12.2026, as the map page shows its docks: off, the app showed no bikes at all.
    @AppStorage("mapSharing") private var showSharing = true
    @AppStorage("mapBase") private var storedBase = MapBase.defaultValue
    @AppStorage("map3D") private var realistic3D = false
    /// Off by default (Dec 2026): the transit map stays calm, like Apple Maps' transit view. On, museums,
    /// shops and beaches show and can be tapped for "Route here".
    @AppStorage("mapPOI") private var pointsOfInterest = false
    @AppStorage("mapTraffic") private var traffic = false
    /// The "Notices" layer (UI rework step 9): on by default, as the map page shows the stops notices change with its stops.
    @AppStorage("mapNotices") private var showNotices = true
    /// The routes the planner on this map found (UI rework step 4): drawn over the transit map while it is open.
    @State private var plannedRoutes: MapPlannedRoutes?
    /// How far down the planner's From/To panel reaches, so the routes are framed below it.
    @State private var plannerTop: CGFloat = 0
    /// How much of the screen the planner's routes panel covers from the bottom.
    @State private var plannerBottom: CGFloat = TripPanelMetrics.peek
    /// The Map tab's root hides the navigation bar, and with it the system search field: a tap on the map's own search bar
    /// (`rootSearchBar`) shows it until the search ends.
    @State private var searchBarShown = false

    init(embedded: Bool = false, leadingInset: CGFloat = 0, root: Bool = false, takesFocus: Bool = false) {
        self.embedded = embedded
        self.leadingInset = leadingInset
        self.root = root
        self.takesFocus = takesFocus
    }

    /// The planner is open on this map (the Map tab's root on iPhone).
    private var planning: Bool { root && app.mapPlanner }

    /// The planner's routes are drawn on the map (owner, 2026-12-10, as on Android): only the stops that matter show, the
    /// ones `WideRoutesMap` marks (start, each ride's boarding, change and alighting stop, destination). Station pins, hubs,
    /// lines, vehicles, bike docks and notice pins leave the transit map under them and come back when the planner closes.
    private var routesShown: Bool { planning && plannedRoutes?.list.isEmpty == false }

    private var look: MapLook {
        MapLook(base: MapBase(storageValue: storedBase), realistic3D: realistic3D, pointsOfInterest: pointsOfInterest, traffic: traffic)
    }

    /// The safe-area edges the map itself reaches over: all of them behind the panel of the iPad
    /// layout, only the bottom when it is a screen of its own with a navigation bar (#120).
    static func mapEdges(embedded: Bool) -> Edge.Set { embedded ? .all : .bottom }

    var body: some View {
        NavigationStack {
            TransitMapView(content: routesShown ? .hiddenUnderRoutes : model.content, initialCenter: center ?? location.coordinate,
                           look: look, focus: focus,
                           glide: TransitMapModel.glideSeconds,
                           vehicleIcons: vehicleIcons,
                           onRegion: { model.regionChanged($0); region = $0 },
                           onSelect: { selection = $0 },
                           onPick: { place, refined in pick(place, refined: refined) },
                           onTapEmpty: { if selection != nil { selection = nil; focus = nil } },
                           recenter: recenter,
                           places: categoryHits, placesVersion: categoryVersion,
                           heading: location.heading,
                           compassLink: compassLink)
                // Behind the panel of the iPad layout the map fills the whole screen, also under the
                // status bar and the tab bar at the top: with only the bottom ignored, a band in the
                // background colour stayed above the map (#120). What lies over the map below keeps
                // to the safe area either way.
                .ignoresSafeArea(edges: Self.mapEdges(embedded: embedded))
                // The planner on the map (UI rework step 4): the routes it found drawn over the transit map, the recommended
                // one strong (the iPad's big map, `WideRoutesMap`), framed between the From/To panel and the routes panel.
                .overlay {
                    if planning, let routes = plannedRoutes, !routes.list.isEmpty {
                        WideRoutesMap(itineraries: routes.list, selectedId: routes.selected, leadingInset: 0)
                            .id(routes.key)
                            .safeAreaPadding(.top, plannerTop)
                            .safeAreaPadding(.bottom, plannerBottom)
                            .ignoresSafeArea(edges: Self.mapEdges(embedded: embedded))
                            .transition(.opacity)
                    }
                }
                // Floating over the map, no bar behind it. On iPhone the map does not reach under the
                // navigation bar at the top, so the chips always stay visible below it.
                .overlay(alignment: .top) {
                    if !planning { header.padding(.top, 8).padding(.leading, leadingInset) }
                }
                // Map controls in one white column at the edge: layers, then my location.
                .overlay(alignment: .bottomTrailing) {
                    if !planning {
                    VStack(spacing: 10) {
                        // Only while the map is turned; inside the safe area, above the other controls (#335).
                        MapCompassView(link: compassLink)
                            .frame(width: 44, height: 44)
                        layersButton
                        Button { recenter += 1 } label: {
                            Image(systemName: "location.fill")
                        }
                        .buttonStyle(.mapControl)
                        .accessibilityLabel(Text("My location"))
                        .accessibilityIdentifier("mapMyLocation")
                    }
                    .padding(.trailing, 12).padding(.bottom, 28)
                    }
                }
                // Back to the departures around you (#17): the board comes back up from the bottom.
                // The Map tab opens the planner from the directions key in its search bar (`rootSearchBar`, owner, 2026-12-10).
                .overlay(alignment: .bottom) {
                    if !root, !embedded, selection == nil {
                        Button { dismiss() } label: {
                            Label("Departures nearby", systemImage: "list.bullet")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.ink)
                                .padding(.horizontal, 16).frame(height: 44)
                                .matteSurface(in: Capsule())
                                .mapShadow()
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, 28)
                        .accessibilityIdentifier("mapBackToNearby")
                    }
                }
                // Loading: the Publit mark in the middle of the map, small and out of the way of taps.
                .overlay {
                    if !planning, model.isLoadingLive && !model.hasLive {
                        LogoLoader(label: nil, size: 34)
                            .frame(width: 76, height: 76)
                            .matteSurface(in: Circle())
                            .accessibilityLabel(Text(verbatim: L10n.t("Updating live layer…")))
                            .allowsHitTesting(false)
                            .transition(.opacity.combined(with: .scale(scale: 0.85)))
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: model.isLoadingLive && !model.hasLive)
                // The planner on the map (UI rework step 4): From/To, time and options in a panel at the top, the routes in a
                // panel at the bottom; opening one pushes its page on this stack, as the planner did.
                .overlay {
                    if planning {
                        MapPlannerLayer(onRoutes: { plannedRoutes = $0 },
                                        onFrame: { top, bottom in plannerTop = top; plannerBottom = bottom })
                            .transition(.opacity)
                    }
                }
                .animation(.snappy(duration: 0.25), value: planning)
                .navigationTitle("Stations")
                .screenTrail("Station map")
                .navigationBarTitleDisplayMode(.inline)
                .searchable(text: $query, isPresented: $searching, placement: .navigationBarDrawer(displayMode: .always),
                            prompt: Text("Search places, sights and stops"))
                .searchScopes($scope, activation: .onSearchPresentation) {
                    ForEach(MapSearchScope.allCases) { Text($0.title).tag($0) }
                }
                .searchSuggestions { suggestions }
                .onSubmit(of: .search) {
                    if let c = PlaceCategory.matching(query) { browse(c) } else if let first = placeSearch.hits.first { show(first) }
                }
                .task(id: "\(query)|\(scope.rawValue)") {
                    await placeSearch.search(query, scope: PlaceSearchScope(rawValue: scope.rawValue) ?? .all,
                                             near: model.center ?? location.coordinate)
                }
                .toolbar {
                    if !embedded, !root {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                    }
                }
                .toolbar(embedded || (root && !searchBarShown) ? .hidden : .automatic, for: .navigationBar)
                .sheet(item: $selection, onDismiss: {
                    // Closed by a swipe, ✕ or a tap on the map: the marker of a picked place goes too.
                    if selection == nil { focus = nil }
                }) { sel in
                    NavigationStack {
                        MapSelectionView(selection: sel, onRoute: route, onRouteFrom: routeFrom)
                            .toolbar {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button { selection = nil } label: {
                                        Image(systemName: "xmark").font(.footnote.weight(.bold))
                                    }
                                    .accessibilityLabel(Text("Close"))
                                    .accessibilityIdentifier("closeMapSelection")
                                }
                            }
                    }
                        .presentationDetents([.medium, .large])
                        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                }
                .sheet(isPresented: $showLayers) {
                    MapLayersSheet(base: $storedBase, realistic3D: $realistic3D, pointsOfInterest: $pointsOfInterest, traffic: $traffic,
                                   stations: $showStations, vehicles: $showVehicles, vehicleIcons: $vehicleIcons,
                                   sharing: $showSharing, notices: $showNotices)
                        .presentationDetents([.medium, .large])
                }
        }
        .environment(\.liveBarInset, 0)
        .compassWhileShown("stationMap")
        .onAppear {
            model.resume()
            if center == nil { center = location.coordinate }
            model.filter = ModeFilter(storageValue: storedModes)
            model.showStations = showStations
            model.showLines = showLines
            model.showVehicles = showVehicles
            model.overviewLines = overviewLines
            model.overviewVehicles = overviewVehicles
            model.showSharing = showSharing
            model.showNotices = showNotices
            // Back from a route's page with the routes still drawn over it: the transit map stays paused under them.
            if planning, plannedRoutes?.list.isEmpty == false { model.pause() }
        }
        .onChange(of: showNotices) { model.showNotices = showNotices }
        // The search ended (Cancel, a hit chosen, the planner opened): the Map tab's own search bar comes back.
        .onChange(of: searching) { _, on in if !on { searchBarShown = false } }
        // A stop sent to the map from anywhere (`AppState.showOnMap`, UI rework step 3): the camera on it and its card open.
        .onChange(of: app.mapFocusRequest, initial: true) { _, request in takeFocus(request) }
        // The planner closed: its routes leave the map.
        // Opened: a card or the layers left open close (the planner is opened from anywhere). Closed: its routes leave the map.
        .onChange(of: planning) { _, on in
            if on { selection = nil; showLayers = false; searching = false } else { plannedRoutes = nil }
        }
        // Routes drawn over the transit map: it rests under them (no downloads, no ticks), and comes back when they go.
        .onChange(of: planning && plannedRoutes?.list.isEmpty == false) { _, covered in
            if covered { model.pause() } else if scenePhase == .active { model.resume() }
        }
        .onChange(of: storedModes) { model.filter = ModeFilter(storageValue: storedModes) }
        .onChange(of: showStations) { model.showStations = showStations }
        .onChange(of: showLines) { model.showLines = showLines }
        .onChange(of: showVehicles) { model.showVehicles = showVehicles }
        .onChange(of: overviewLines) { model.overviewLines = overviewLines }
        .onChange(of: overviewVehicles) { model.overviewVehicles = overviewVehicles }
        .onChange(of: showSharing) { model.showSharing = showSharing }
        .onDisappear { model.pause() }
        .task(id: scenePhase) {
            guard scenePhase == .active else { model.pause(); return }
            // Not while the planner's routes cover the transit map (it rests under them).
            if !(planning && plannedRoutes?.list.isEmpty == false) { model.resume() }
            // Vehicles glide every 2 s and are fetched again every 30 s, only while the map is on screen.
            // Ticks keep to a fixed beat (deadlines, not "sleep 2 s after the work"), so they do not drift.
            guard scenePhase == .active else { return }
            let clock = ContinuousClock()
            var next = clock.now
            while !Task.isCancelled {
                // Under the planner's routes the transit map rests: no ticks, no downloads.
                if !(planning && plannedRoutes?.list.isEmpty == false) {
                    model.tick()
                    await model.refreshIfDue()
                }
                next = max(next.advanced(by: .seconds(TransitMapModel.tickSeconds)), clock.now)
                try? await Task.sleep(until: next, clock: clock)
            }
        }
    }

    private var filterBinding: Binding<ModeFilter> {
        Binding(get: { ModeFilter(storageValue: storedModes) }, set: { storedModes = $0.storageValue })
    }

    private var header: some View {
        VStack(spacing: 6) {
            if root, !searchBarShown { rootSearchBar }
            ModeFilterBar(available: ModeGroup.allCases.filter { $0 != .other }, filter: filterBinding, iconsOnly: true)
                .frame(maxWidth: .infinity)
            if let message = model.stationsError ?? model.liveError ?? (showNotices ? model.noticesError : nil) {
                Text(verbatim: message).font(.footnote).padding(10).matteSurface(in: RoundedRectangle(cornerRadius: 14, style: .continuous)).mapShadow()
            }
            if let category { categoryBar(category) }
            if let hint {
                Text(hint).font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .matteSurface(in: Capsule())
                    .mapShadow()
            }
        }
    }

    /// The Map tab's search bar (owner, 2026-12-10, as Android's): a tap searches places, sights and stops; the directions
    /// key at its right end opens the planner on this map, with the From/To panel over it and the routes drawn on it.
    private var rootSearchBar: some View {
        HStack(spacing: 0) {
            Button { openSearch() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    Text("Search places, sights and stops").foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 14)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("mapSearchBar")
            Button { withAnimation(.snappy(duration: 0.25)) { app.mapPlanner = true } } label: {
                Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                    .font(.title3)
                    .foregroundStyle(Color.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("Directions"))
            .accessibilityIdentifier("mapOpenPlanner")
        }
        .buttonStyle(.plain)
        .padding(.trailing, 2)
        .matteSurface(in: Capsule())
        .mapShadow()
        .padding(.horizontal, 12)
    }

    /// Shows the system search field (in the navigation bar the root hides), then gives it the focus once it is there.
    private func openSearch() {
        searchBarShown = true
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            if searchBarShown { searching = true }
        }
    }

    /// The category on the map: how many, "Search this area" after moving, and ✕ to clear it.
    private func categoryBar(_ c: PlaceCategory) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                CategoryIcon(category: c, size: 22)
                Text(c.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                if categoryLoading {
                    ProgressView().controlSize(.mini)
                } else {
                    Text(verbatim: "\(categoryHits.count)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
                Button { clearCategory() } label: {
                    Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
                .accessibilityLabel(Text("Close"))
                .accessibilityIdentifier("clearCategory")
            }
            .padding(.leading, 6).padding(.trailing, 4).padding(.vertical, 4)
            .matteSurface(in: Capsule())
            .mapShadow()
            if movedSinceCategorySearch {
                Button { browse(c) } label: {
                    Label("Search this area", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.ink)
                        .floatingCapsule()
                }
                .accessibilityIdentifier("searchThisArea")
                .transition(.opacity)
            }
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.2), value: movedSinceCategorySearch)
    }

    /// The map moved a good way (or zoomed) since the category was searched.
    private var movedSinceCategorySearch: Bool {
        guard let a = categorySearchedIn, let b = region else { return false }
        let moved = abs(a.center.latitude - b.center.latitude) > a.span.latitudeDelta * 0.35
            || abs(a.center.longitude - b.center.longitude) > a.span.longitudeDelta * 0.35
        let zoomed = b.span.latitudeDelta > a.span.latitudeDelta * 1.6 || b.span.latitudeDelta < a.span.latitudeDelta * 0.5
        return moved || zoomed
    }

    private var hint: String? {
        if model.stationsHidden && showStations { return L10n.t("Zoom in to see stations") }
        if model.liveHidden && (showLines || showVehicles) {
            return L10n.t("Zoom in to see lines and vehicles")
        }
        // The map cut the notice layer at its cap: said, never shown as if those were all.
        if showNotices && showStations && model.noticesTruncated { return L10n.t("Not all notices are shown. Zoom in to see more.") }
        return nil
    }

    private var layersButton: some View {
        Button {
            guard selection != nil else { showLayers = true; return }
            // One sheet at a time: the open one goes down first, else SwiftUI drops the new one.
            selection = nil
            Task { try? await Task.sleep(for: .milliseconds(400)); showLayers = true }
        } label: {
            Image(systemName: "square.3.layers.3d")
        }
        .buttonStyle(.mapControl)
        .accessibilityLabel(Text("Map layers"))
        .accessibilityIdentifier("mapLayers")
    }

    // MARK: Search

    @ViewBuilder
    private var suggestions: some View {
        if MapSearch.query(query) == nil {
            // Nothing typed yet: find places by kind around what is on the map, like Apple Maps.
            Section(L10n.t("Find nearby")) {
                ForEach(PlaceCategory.allCases) { c in
                    Button { browse(c) } label: {
                        HStack(spacing: 12) {
                            CategoryIcon(category: c, size: 30)
                            Text(c.title).foregroundStyle(.primary)
                        }
                    }
                    .accessibilityIdentifier("category-\(c.rawValue)")
                }
            }
        } else {
            if let c = PlaceCategory.matching(query), scope != .stops, scope != .addresses {
                Button { browse(c) } label: {
                    HStack(spacing: 12) {
                        CategoryIcon(category: c, size: 30)
                        Text(L10n.f("All %@ in this area", c.title)).foregroundStyle(.primary)
                    }
                }
                .accessibilityIdentifier("categoryFromQuery")
            }
            ForEach(placeSearch.hits) { hit in
                Button { show(hit) } label: {
                    switch hit {
                    case .match(let m):
                        PlaceLabel(name: m.name, subtitle: subtitle(m), isStop: m.isStop, category: m.category)
                    case .suggestion(let s):
                        HStack {
                            PlaceLabel(name: s.title, subtitle: s.subtitle, isStop: s.isStop)
                            Spacer(minLength: 0)
                            if placeSearch.resolving == s.id { ProgressView() }
                        }
                    }
                }
                .disabled(placeSearch.resolving != nil)
                .accessibilityIdentifier("mapSearchResult")
            }
            if placeSearch.hits.isEmpty, !placeSearch.isSearching,
               placeSearch.searched == PlaceSearchModel.key(query, PlaceSearchScope(rawValue: scope.rawValue) ?? .all) {
                Text("No places found").foregroundStyle(.secondary)
            }
        }
    }

    /// Address or area, with how far it is from the middle of the map.
    private func subtitle(_ m: GeocodeMatch) -> String {
        guard let from = model.center ?? location.coordinate else { return m.subtitle }
        let d = from.distance(to: LatLon(lat: m.lat, lon: m.lon))
        let distance = Fmt.distance(meters: d)
        return m.subtitle.isEmpty ? distance : "\(distance) · \(m.subtitle)"
    }

    /// Every place of this kind in view, as markers on the map (Apple's points of interest).
    private func browse(_ c: PlaceCategory) {
        searching = false
        query = ""
        selection = nil
        focus = nil
        category = c
        let area = region ?? MKCoordinateRegion(center: (model.center ?? location.coordinate ?? LatLon(lat: 48.2, lon: 16.37)).clCoordinate,
                                                latitudinalMeters: 2500, longitudinalMeters: 2500)
        categorySearchedIn = area
        categoryLoading = true
        Task {
            let hits = await Self.applePlaces(in: area, category: c)
            guard category == c else { return }
            categoryHits = hits
            categoryVersion += 1
            categoryLoading = false
        }
    }

    private func clearCategory() {
        category = nil
        categoryHits = []
        categoryVersion += 1
        categorySearchedIn = nil
        categoryLoading = false
    }

    /// Apple's points of interest of one kind in an area (a little larger than the screen, at most ~25 km).
    private static func applePlaces(in area: MKCoordinateRegion, category: PlaceCategory) async -> [GeocodeMatch] {
        var r = area
        r.span = MKCoordinateSpan(latitudeDelta: min(area.span.latitudeDelta * 1.1, 0.25),
                                  longitudeDelta: min(area.span.longitudeDelta * 1.1, 0.35))
        let request = MKLocalPointsOfInterestRequest(coordinateRegion: r)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [MKPointOfInterestCategory(rawValue: category.appleCategory)])
        var items = (try? await MKLocalSearch(request: request).start())?.mapItems ?? []
        if items.isEmpty {
            // Some kinds come back only for a text search: ask by name in the same area.
            let text = MKLocalSearch.Request()
            text.naturalLanguageQuery = category.title
            text.region = r
            text.resultTypes = .pointOfInterest
            text.pointOfInterestFilter = request.pointOfInterestFilter
            items = (try? await MKLocalSearch(request: text).start())?.mapItems ?? []
        }
        return items.prefix(60).compactMap { item in
            let c = item.placemark.coordinate
            let point = LatLon(lat: c.latitude, lon: c.longitude)
            guard point.isValidCoordinate else { return nil }
            var m = TransitMapView.Coordinator.match(item, name: item.name ?? category.title, at: point)
            if m.category == nil { m = .picked(name: m.name, at: point, street: m.street, houseNumber: m.houseNumber,
                                               locality: m.areas.first?.name, country: m.country, category: category.word) }
            return m
        }
    }

    /// A place picked on the map: marked where it is (the map does not move) and opened in the place sheet.
    /// The refined version (with address) only updates what is still open.
    private func pick(_ place: GeocodeMatch, refined: Bool) {
        if refined {
            guard focus?.match.id == place.id else { return }
            focus = MapFocus(version: (focus?.version ?? 0) + 1, match: place, moves: false)
            if case .place(let open)? = selection, open.id == place.id { selection = .place(place) }
            return
        }
        searching = false
        focus = MapFocus(version: (focus?.version ?? 0) + 1, match: place, moves: false)
        selection = .place(place)
    }

    /// Flies there and marks it. Stops, addresses and single places open their sheet;
    /// towns and districts are for looking around, so the map stays free.
    private func show(_ hit: PlaceHit) {
        switch hit {
        case .match(let m): placeSearch.picked(m); show(m)
        case .suggestion(let s):
            guard placeSearch.resolving == nil else { return }
            Task { if let m = await placeSearch.resolve(s) { show(m) } }
        }
    }

    private func show(_ m: GeocodeMatch) {
        searching = false
        focus = MapFocus(version: (focus?.version ?? 0) + 1, match: m)
        selection = MapSearch.meters(m) < 2500 ? MapSelection.place(m) : nil
    }

    /// A stop (or place) sent to the Map tab from anywhere (`AppState.showOnMap`, UI rework step 3): taken once, by the Map
    /// tab's own map only. The camera goes to it and its card opens, as when it is tapped on the map.
    private func takeFocus(_ request: MapFocusRequest?) {
        guard root || takesFocus, let request else { return }
        app.mapFocusRequest = nil
        showLayers = false
        if category != nil { clearCategory() }
        searching = false
        focus = MapFocus(version: (focus?.version ?? 0) + 1, match: request.match)
        selection = request.match.isStop || MapSearch.meters(request.match) < 2500 ? MapSelection.place(request.match) : nil
    }

    /// "Route here" from a sheet: plan from the current position, on the Nearby tab under this map.
    private func route(_ place: SavedPlace) {
        selection = nil
        app.goNow(to: place)
        if !embedded, !root { dismiss() }
    }

    /// "Route from here": this place as the start in Plan.
    private func routeFrom(_ place: SavedPlace) {
        selection = nil
        app.route(from: place)
        if !embedded, !root { dismiss() }
    }
}

// ref 3fa8471bb68e
/// Map type, 3D and what is drawn on the map. Changes apply right away, the map stays visible above.
struct MapLayersSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var base: String
    @Binding var realistic3D: Bool
    @Binding var pointsOfInterest: Bool
    @Binding var traffic: Bool
    @Binding var stations: Bool
    @Binding var vehicles: Bool
    @Binding var vehicleIcons: Bool
    @Binding var sharing: Bool
    /// The "Notices" layer (UI rework step 9).
    @Binding var notices: Bool

    private var current: MapBase { MapBase(storageValue: base) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(MapBase.allCases) { b in tile(b) }
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                    Toggle(isOn: $realistic3D) { Label("3D terrain and buildings", systemImage: "mountain.2") }
                    Toggle(isOn: $pointsOfInterest) { Label("Places of interest", systemImage: "fork.knife") }
                        .disabled(!current.hasLabels)
                    Toggle(isOn: $traffic) { Label("Traffic", systemImage: "car") }
                        .disabled(!current.hasLabels)
                } header: {
                    Text("Map")
                }
                // The map page's layer switches (UI rework step 3: stops, live vehicles, bike docks) in this map's look, and
                // the notice layer it draws with its stops (step 9). Only layers whose data the map sends: its answer has no
                // line shapes, so there is no "Lines" switch any more.
                Section {
                    Toggle(isOn: $stations) { Label("Stations", systemImage: "tram.circle") }
                        .accessibilityIdentifier("mapLayerStations")
                    Toggle(isOn: $vehicles) { Label("Vehicles", systemImage: "bus.doubledecker") }
                        .accessibilityIdentifier("mapLayerVehicles")
                    Toggle(isOn: $vehicleIcons) { Label("Vehicles as icons", systemImage: "tram") }
                        .disabled(!vehicles)
                        .accessibilityIdentifier("mapVehicleIconsToggle")
                    if vehicleIcons && vehicles { VehicleIconStrip() }
                    Toggle(isOn: $sharing) { Label("Bikes and scooters", systemImage: "bicycle") }
                        .accessibilityIdentifier("mapLayerSharing")
                    Toggle(isOn: $notices) { Label("Notices", systemImage: "exclamationmark.triangle") }
                        .disabled(!stations)
                        .accessibilityIdentifier("mapLayerNotices")
                } header: {
                    Text("On the map")
                } footer: {
                    Text("Satellite maps load more data. In 3D, tilt the map with two fingers.")
                }
            }
            .inkList()
            .navigationTitle("Map layers")
            .navigationBarTitleDisplayMode(.inline)
            .screenTrail("Map layers")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func tile(_ b: MapBase) -> some View {
        let selected = b == current
        return Button { base = b.rawValue } label: {
            VStack(spacing: 6) {
                Image(systemName: b.symbol).font(.title2)
                    .frame(maxWidth: .infinity, minHeight: 34)
                Text(b.title).font(.caption.weight(selected ? .semibold : .regular))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(selected ? Color.onInk : Color.primary)
            .background(selected ? Color.ink : Color.inkFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : [])
        .accessibilityIdentifier("mapBase-\(b.rawValue)")
    }
}

/// A search hit that is not a stop: where it is, how far, and a route there.
struct MapPlaceView: View {
    let match: GeocodeMatch
    let onRoute: (SavedPlace) -> Void
    var onRouteFrom: ((SavedPlace) -> Void)? = nil
    @Environment(LocationManager.self) private var location

    var body: some View {
        List {
            Section {
                PlaceLabel(name: match.name, subtitle: match.subtitle, isStop: false, category: match.category)
                if let here = location.coordinate {
                    let meters = here.distance(to: LatLon(lat: match.lat, lon: match.lon))
                    LabeledContent("Distance", value: Fmt.distance(meters: meters))
                    if meters <= 5000 {
                        LabeledContent("On foot", value: L10n.f("%lld min", Reach.walkMinutes(meters: meters)))
                    }
                }
            }
            Section {
                Button { onRoute(SavedPlace(match: match)) } label: {
                    Label("Route here", systemImage: "arrow.triangle.turn.up.right.diamond")
                }
                .accessibilityIdentifier("mapPlaceRoute")
                if let onRouteFrom {
                    Button { onRouteFrom(SavedPlace(match: match)) } label: {
                        Label("Route from here", systemImage: "arrow.up.forward.circle")
                    }
                    .accessibilityIdentifier("mapPlaceRouteFrom")
                }
                Button { openInMaps() } label: {
                    Label(DirectionsApp.current.openLabel, systemImage: "map")
                }
            }
        }
        .inkList()
        .navigationTitle(match.name)
        .navigationBarTitleDisplayMode(.inline)
        .screenTrail("Map place")
    }

    private func openInMaps() {
        DirectionsApp.current.open(LatLon(lat: match.lat, lon: match.lon), name: match.name, mode: .show)
    }
}

/// A stop of the "Notices" layer tapped on the map (UI rework step 9): what the notice says there, in its own words, with the
/// AI badge and "may be wrong" when an AI read it and "From this notice" to the notice itself (`RideNoteRow`), and the stop's
/// departures when the map names its station.
struct NoticeEffectView: View {
    let effect: NoticeEffect

    var body: some View {
        List {
            Section {
                RideNoteRow(note: effect.note)
            }
            if let id = effect.stationId {
                Section {
                    NavigationLink {
                        StopDeparturesView(stopId: String(id), name: effect.stopName, coordinate: effect.coordinate)
                    } label: {
                        Label("Departures", systemImage: "clock")
                    }
                    .accessibilityIdentifier("noticeEffectDepartures")
                }
            }
        }
        .inkList()
        .navigationTitle(effect.stopName.isEmpty ? effect.note.title : effect.stopName)
        .navigationBarTitleDisplayMode(.inline)
        .screenTrail("Map notice")
    }
}

/// Sheet for whatever was tapped on the map.
struct MapSelectionView: View {
    let selection: MapSelection
    var onRoute: (SavedPlace) -> Void = { _ in }
    var onRouteFrom: ((SavedPlace) -> Void)? = nil

    var body: some View {
        switch selection {
        case .station(let s):
            StopDeparturesView(stopId: s.id, name: s.name, coordinate: s.coordinate, exact: s.isPole)
        case .vehicle(let v):
            VehicleTripView(vehicle: v)
        case .rentalStation(let s, let provider):
            RentalDetailView(title: s.name, provider: provider, kinds: (s.formFactors ?? []).map(RentalKind.init),
                             available: s.numVehiclesAvailable, link: [s.rentalUriIOS, s.rentalUriWeb], dock: s)
        case .rentalVehicle(let v, let provider):
            RentalDetailView(title: RentalKind(v.formFactor).title, provider: provider, kinds: [RentalKind(v.formFactor)],
                             available: nil, link: [v.rentalUriIOS, v.rentalUriWeb])
        case .place(let m):
            if m.isStop {
                StopDeparturesView(stopId: m.id, name: m.name, coordinate: LatLon(lat: m.lat, lon: m.lon))
            } else {
                MapPlaceView(match: m, onRoute: onRoute, onRouteFrom: onRouteFrom)
            }
        case .notice(let e):
            NoticeEffectView(effect: e)
        }
    }
}

/// A shared bike or scooter (or a station of them): who runs it and a link to rent it.
struct RentalDetailView: View {
    let title: String
    let provider: String
    let kinds: [RentalKind]
    let available: Int?
    let link: [String?]
    /// A dock (not a free vehicle): its star saves it for a card on Nearby (10.12.2026).
    var dock: RentalsResponse.Station? = nil

    private var url: URL? { link.compactMap { $0 }.first { !$0.isEmpty }.flatMap(URL.init(string:)) }

    var body: some View {
        List {
            Section {
                LabeledContent("Provider", value: provider)
                if !kinds.isEmpty {
                    LabeledContent("Vehicles", value: Array(Set(kinds.map(\.title))).sorted().joined(separator: ", "))
                }
                if let available { LabeledContent("Available now", value: "\(available)") }
            }
            if let url {
                Section {
                    Link(destination: url) { Label("Open in the provider's app", systemImage: "arrow.up.forward.app") }
                }
            }
            Section {
                EmptyView()
            } footer: {
                Text("Renting needs the provider's app and an account there.")
            }
        }
        .inkList()
        .navigationTitle(title)
        .screenTrail("Map stop")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let dock {
                ToolbarItem(placement: .topBarTrailing) { DockStarButton(station: dock) }
            }
        }
    }
}

/// The trip of a vehicle tapped on the map: next stops with live times, and the whole line.
struct VehicleTripView: View {
    let vehicle: LiveVehicle
    @State private var leg: Leg?
    @State private var showsOnBoard = false
    @State private var errorMessage: String?
    @State private var now = Date()

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    LineBadge(vehicle)
                    VStack(alignment: .leading, spacing: 2) {
                        if let to = leg?.shownDirection { Text(L10n.f("Towards %@", to)).font(.subheadline.weight(.semibold)) }
                        // The whole run, first to last stop: on long trains "towards" alone says little.
                        if let from = leg?.tripFrom?.name, let to = leg?.tripTo?.name,
                           TransitLabels.identity(from) != TransitLabels.identity(to) {
                            Text(verbatim: "\(from) → \(to)").font(.caption).foregroundStyle(.secondary)
                        }
                        Text(vehicle.realTime ? L10n.t("Live position") : L10n.t("Position from the timetable"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if vehicle.delayMinutes >= 1 {
                    Text(L10n.f("%lld min late", vehicle.delayMinutes)).font(.footnote.weight(.semibold)).foregroundStyle(Color.delay)
                }
                // How full it is now (its trip's reading, else the vehicle list's), and the trip's facts from the map:
                // cancelled or reduced (AI-made ones with their badge and notice), skipped stops, an assumed date, old live data.
                if let crowding = leg?.crowding ?? vehicle.crowding { CrowdingRow(crowding: crowding) }
                RideFactsBlock(facts: leg?.facts)
            }
            if let leg {
                let stops = leg.allStops
                let progress = TripProgress.at(now, stops: stops)
                let next = TripProgress.nextStopIndex(progress, count: stops.count) ?? stops.count
                // Tap the vehicle you are in and plan on from it (idea: BudapestGO, BKK).
                if progress != .finished {
                    Section {
                        Button { showsOnBoard = true } label: {
                            Label("Plan from this vehicle", systemImage: "arrow.triangle.branch")
                        }
                        .accessibilityIdentifier("planFromVehicle")
                    }
                }
                Section("Next stops") {
                    ForEach(Array(stops.enumerated()).filter { $0.offset >= next }, id: \.offset) { _, stop in
                        HStack {
                            Text(stop.name)
                            Spacer()
                            if let t = stop.arrival ?? stop.departure {
                                // "~": the timetable marks this time as approximate.
                                Text(verbatim: (stop.approximate == true ? "~" : "") + Fmt.time(t, tz: stop.tz))
                                    .monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if let line = lineRef(leg, next: next) {
                    Section {
                        NavigationLink { LineDetailView(line: line) } label: {
                            Label(L10n.f("Line %@: route and timetable", leg.lineName), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        }
                    }
                }
            } else if let errorMessage {
                Text(errorMessage).foregroundStyle(.secondary)
            } else {
                LogoLoader()
            }
        }
        .inkList()
        .ticking(every: 15, now: $now)
        .navigationTitle(leg?.tripNumber.map { "\(vehicle.lineName) · \($0)" } ?? vehicle.lineName)
        .screenTrail("Map vehicle")
        .sheet(isPresented: $showsOnBoard) {
            if let leg { OnBoardPlanView(trip: leg, lineName: vehicle.lineName) }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                // A live vehicle's ride is opened by its feed and vehicle ids (`vehicleTripId`), never by the pin's own id.
                guard let rideId = vehicle.rideId else {
                    errorMessage = L10n.t("This vehicle's trip is not available right now.")
                    return
                }
                leg = try await TransitousClient.shared.trip(id: rideId).legs.first(where: \.isTransit)
                    .map { TripLive.merge($0, opened: nil) }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func lineRef(_ leg: Leg, next: Int) -> LineRef? {
        let stops = leg.allStops
        guard !stops.isEmpty else { return nil }
        return LineRef(leg: leg, at: stops[min(next, stops.count - 1)])
    }
}

extension TransitMapContent {
    /// Nothing of the transit map, while the planner's routes are drawn over it (`StationMapView.routesShown`). Its versions
    /// differ from the map view's start (-1) and from every version `TransitMapModel` hands out (0 and up), so the pins and
    /// lines go when it is applied and the model's come back with their own versions when the planner closes.
    static var hiddenUnderRoutes: TransitMapContent {
        var c = TransitMapContent()
        c.stationsVersion = -2
        c.shapesVersion = -2
        c.hubsVersion = -2
        c.vehiclesVersion = -2
        c.rentalsVersion = -2
        c.noticesVersion = -2
        return c
    }
}

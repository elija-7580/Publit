import Foundation

/// Distances along a polyline, to place a vehicle at a share of the way between two stops.
struct PolylineRuler: Sendable {
    let points: [LatLon]
    /// Metres from the first point to each point.
    let cumulative: [Double]

    init(_ points: [LatLon]) {
        let points = points.filter(\.isValidCoordinate)
        self.points = points
        var acc = [Double](repeating: 0, count: points.count)
        if points.count > 1 {
            for i in 1..<points.count { acc[i] = acc[i - 1] + points[i - 1].distance(to: points[i]) }
        }
        cumulative = acc
    }

    var length: Double { cumulative.last ?? 0 }

    /// Point `meters` along the line, and the direction of travel there (degrees from north).
    func point(at meters: Double) -> (LatLon, Double?)? {
        guard meters.isFinite, let first = points.first else { return nil }
        guard points.count > 1 else { return (first, nil) }
        let d = min(max(meters, 0), length)
        // Binary search for the piece that contains d.
        var lo = 0, hi = cumulative.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if cumulative[mid] <= d { lo = mid } else { hi = mid }
        }
        let a = points[lo], b = points[hi]
        let span = cumulative[hi] - cumulative[lo]
        let f = span > 0 ? (d - cumulative[lo]) / span : 0
        let p = LatLon(lat: a.lat + (b.lat - a.lat) * f, lon: a.lon + (b.lon - a.lon) * f)
        return (p, Self.bearing(a, b))
    }

    /// Metres along the line to the vertex nearest to `p`, searching from `start` metres on
    /// (stops come in order, so each search continues where the last one ended).
    func distance(ofNearest p: LatLon, from start: Double = 0) -> Double {
        var best = Double.infinity, at = start
        for i in points.indices where cumulative[i] >= start {
            let d = points[i].distance(to: p)
            if d < best { best = d; at = cumulative[i] }
        }
        return best.isFinite ? at : start
    }

    static func bearing(_ a: LatLon, _ b: LatLon) -> Double? {
        guard a != b else { return nil }
        let p1 = a.lat * .pi / 180, p2 = b.lat * .pi / 180, dl = (b.lon - a.lon) * .pi / 180
        let y = sin(dl) * cos(p2)
        let x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
        let deg = atan2(y, x) * 180 / .pi
        return deg < 0 ? deg + 360 : deg
    }
}

/// A vehicle drawn on the map at its estimated position.
struct LiveVehicle: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let mode: String
    let colorHex: String
    let coordinate: LatLon
    /// Direction of travel, degrees from north; nil while standing at a stop.
    let heading: Double?
    let nextStop: String
    let delayMinutes: Int
    let realTime: Bool
    /// Zoomed out: drawn as a small dot in the line's colour, without the name. Close in too, when
    /// another badge is right next to it (`LiveMap.declutter`).
    var compact = false
    /// Size of that dot in points (`LiveMap.dotSize`).
    var dotSize: Double = 8
    /// The map's feed and vehicle ids of this vehicle (`realtime/vehicles/{feedId}/{vehicleId}`), when the map gave them.
    /// The ride is opened by `TransitousClient.vehicleTripId`; without them there is no vehicle trip to open.
    var feedId: String? = nil
    var vehicleId: String? = nil
    /// The server's route type (`Tram`, `Bus` …, from `realtime/vehicles`): the key of its dot's colour (`MapPalette`);
    /// nil when the answer gave none.
    var routeType: String? = nil
    /// The line number drawn inside the dot from zoom 14 (the answer's short name only); nil when there is none.
    var lineNumber: String? = nil
    /// How full the vehicle is now (its feed's live level, `realtime/vehicles` → `crowding`); nil when nothing is known.
    var crowding: MapCrowding? = nil

    /// The route type the map colours this vehicle by: the answer's, else the one its mode stands for.
    var paletteType: String? { routeType ?? MapPalette.routeType(ofMode: mode) }

    /// Its dot's colour and the colour of the number on it (`MapPalette.vehicle`).
    var swatch: MapPalette.Swatch { MapPalette.vehicle(paletteType) }

    /// The trip id `TransitousClient.trip(id:)` reads this vehicle's ride by, or nil when the map gave no vehicle ids.
    var rideId: String? {
        guard let feedId, let vehicleId else { return nil }
        return TransitousClient.vehicleTripId(feedId: feedId, vehicleId: vehicleId)
    }
}

/// Part of a line's route, drawn once however many vehicles use it.
struct LineShape: Identifiable, Hashable, Sendable {
    let id: String
    let mode: String
    let colorHex: String
    let points: [LatLon]
}

/// A station on the zoomed-out map, like on Apple Maps' transit view: a dot on its lines, and the
/// biggest ones named.
struct MapHub: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let coordinate: LatLon
    let importance: Double
    /// Named on the map (the others are a dot only).
    let labeled: Bool
    /// Served by trains (S-Bahn, regional, long-distance): a blue dot, as on Apple's map; metro only: white.
    var rail = false
    /// The most important station in view: its name a size bigger ("Wien Hbf" over "Wien Meidling").
    var primary = false
}

/// A map segment's line as `RouteStyled`, so the map resolves colours like the badges do (`MapPalette`, by kind).
private struct MapLineStyle: RouteStyled {
    let mode: String
    let routeColor: String?
    var routeTextColor: String? { nil }
    let routeShortName: String?
    var displayName: String? { nil }
    let brandTripId: String?
}

/// The way one vehicle takes through the visible area, stop to stop.
struct VehicleTrack: Sendable {
    struct Piece: Sendable {
        let departure: Date
        let arrival: Date
        let ruler: PolylineRuler
        let toName: String
        let delayMinutes: Int
    }

    let id: String
    let name: String
    let mode: String
    let colorHex: String
    let realTime: Bool
    let pieces: [Piece]
    /// Overview (zoomed out): the vehicle is drawn as a dot.
    var compact = false
    /// Size of that dot (`LiveMap.dotSize`).
    var dotSize: Double = 8

    /// Where the vehicle is at `t`; nil before it comes or after it has left the area.
    func vehicle(at t: Date) -> LiveVehicle? {
        for (i, p) in pieces.enumerated() {
            if t < p.departure {
                // Waiting at the stop it arrived at, or about to leave its first stop.
                let waiting = i > 0 ? t >= pieces[i - 1].arrival : p.departure.timeIntervalSince(t) < 60
                guard waiting, let start = p.ruler.points.first else { return nil }
                return make(start, heading: nil, next: p.toName, delay: p.delayMinutes)
            }
            if t <= p.arrival {
                let span = p.arrival.timeIntervalSince(p.departure)
                let f = span > 0 ? t.timeIntervalSince(p.departure) / span : 1
                guard let (pos, heading) = p.ruler.point(at: f * p.ruler.length) else { return nil }
                return make(pos, heading: heading, next: p.toName, delay: p.delayMinutes)
            }
        }
        return nil
    }

    private func make(_ pos: LatLon, heading: Double?, next: String, delay: Int) -> LiveVehicle {
        LiveVehicle(id: id, name: name, mode: mode, colorHex: colorHex, coordinate: pos, heading: heading,
                    nextStop: next, delayMinutes: delay, realTime: realTime, compact: compact, dotSize: dotSize)
    }
}

/// Turns `/map/trips` segments into line shapes and vehicle tracks. Runs off the main thread;
/// the map then only asks the tracks for positions, which is cheap.
enum LiveMap {
    /// Flights cross the whole map: no flight lines or timetable tracks. Live aircraft from `realtime/vehicles` are
    /// drawn (a smaller dot without a number, as on TransitGraph's map page, 09.12.2026).
    static let excludedModes: Set<String> = ["AIRPLANE"]
    /// A hop without a shape longer than this would be a straight line across the country, off the
    /// tracks. Measured stop to stop: the segment's `distance` from the server is the whole trip's,
    /// and filtering on it hid every long-distance and high-speed train (Frecciarossa, Italo, ICE).
    static let maxSegmentMeters = 200_000.0
    /// Upper bounds that keep MapKit smooth on older phones.
    /// 2500 since Dec 2026 (was 1500): buses over a whole city. Lines are drawn grouped by colour
    /// (one overlay each), so the count costs memory, not overlays.
    static let maxShapes = 2500
    /// 500 since Dec 2026 (was 300): over a city view every bus and tram moves too, as small dots.
    static let maxVehicles = 500

    struct Snapshot: Sendable {
        var shapes: [LineShape] = []
        var tracks: [VehicleTrack] = []
    }

    /// How much of the network the map shows at a zoom level.
    enum Tier: Sendable, Equatable {
        /// Close in: every line in its own colour, vehicles with names.
        case detail
        /// A city as a whole: every line thin and in its own colour, the big stations named, every
        /// vehicle moving as a small dot (Dec 2026: no more grey trams and buses).
        case city
        /// A region or more: trains only, as dots on thin lines.
        case overview
    }

    /// Zoomed out, trams and buses are a quiet grey web under the metro and train lines.
    static let cityGreyHex = "8E949C"
    /// Railway blue of the zoomed-out map until build 145; now each train keeps its badge colour
    /// (`colorHex`). Kept for its night shade in `strokeHex`.
    static let railBlueHex = "3F7BE0"

    /// Colour of a line at a tier.
    /// A line has one colour everywhere: on the map the same as on its badge (`RouteStyled.lineColors`). Since
    /// 09.12.2026 that is its kind of transport's colour on TransitGraph's map (`MapPalette`), as the vehicle dots: the
    /// feed's `routeColor`, the operator's (`TrainBrand`) and the train's tier are no longer drawn (`routeColor`, `line`
    /// and `tripId` are still passed, unused for the colour). Before build 146 the map drew trains without a feed colour
    /// in one railway blue zoomed out and in the mode's colour close in, so the same train was teal in the list and blue
    /// on the map.
    /// Every tier, trams and buses included: since Dec 2026 (after build 146) the city view no longer
    /// greys them out, Elijá wants the coloured network with its vehicles moving.
    static func colorHex(_ routeColor: String?, mode: String, tier: Tier, line: String? = nil, tripId: String? = nil) -> String {
        return MapLineStyle(mode: mode, routeColor: routeColor, routeShortName: line, brandTripId: tripId).lineColors.background
    }

    /// What a tier draws: zoomed out trains (and in a city view metros, trams and, closer in, buses).
    static func shows(_ mode: String, tier: Tier, buses: Bool) -> Bool {
        switch tier {
        case .detail: return true
        case .overview: return isRail(mode)
        case .city:
            switch ModeGroup.of(mode) {
            case .bus: return buses && mode != "COACH"
            case .other: return false
            default: return true
            }
        }
    }

    /// Vehicles a tier moves: over a city every vehicle as a dot (since Dec 2026, before only trains
    /// and metros), over a region only trains.
    static func moves(_ mode: String, tier: Tier) -> Bool {
        tier != .overview || isRail(mode)
    }

    // MARK: Look (Apple Maps' transit view, Dec 2026)

    /// Railway blue on dark maps: a touch lighter, as Apple draws it at night.
    static let railBlueDarkHex = "4C8DF6"
    /// The grey web of trams and buses on dark maps: quieter than the light map's grey.
    static let cityGreyDarkHex = "6F7782"

    /// The colour a line is drawn in on a light or dark map: the zoomed-out blue and grey get their
    /// night shades, every other colour is lifted only as far as it needs to stand out (`LineColors.strokeHex`).
    static func strokeHex(_ hex: String, dark: Bool) -> String {
        guard dark else { return LineColors.strokeHex(hex, dark: false) }
        switch LineColors.normalized(hex) {
        case railBlueHex: return railBlueDarkHex
        case cityGreyHex: return cityGreyDarkHex
        default: return LineColors.strokeHex(hex, dark: true)
        }
    }

    /// Line width in points. Close in 4 pt for trains and metros, 3 for trams, 2.5 for buses (was 5/4/3,
    /// with a 3 pt edge: the lines buried the streets and names). Zoomed out, as on Apple's transit map:
    /// trains and metros 2.25 pt, trams 1.25, buses 1.
    static func lineWidth(_ mode: String, tier: Tier) -> Double {
        let group = ModeGroup.of(mode)
        switch (tier, group) {
        case (.detail, .train), (.detail, .suburban), (.detail, .subway): return 4
        case (.detail, .tram): return 3
        case (.detail, _): return 2.5
        case (_, .train), (_, .suburban), (_, .subway): return 2.25
        case (_, .tram), (_, .ferry): return 1.25
        default: return 1
        }
    }

    /// The edge under a line (light on a light map, dark on a dark one): close in a hairline on
    /// each side (1 pt), so lines stay apart from streets; zoomed out none (Apple draws none).
    static func casingWidth(_ mode: String, tier: Tier) -> Double? {
        tier == .detail ? lineWidth(mode, tier: tier) + 2 : nil
    }

    /// Opacity of a line: the grey web zoomed out stays behind the coloured lines. Buses, drawn over
    /// the whole city view since Dec 2026, a step quieter still, so the city's bus web reads as texture
    /// under trams, metros and trains.
    static func lineAlpha(_ hex: String, tier: Tier, mode: String = "") -> Double {
        guard tier != .detail else { return 1 }
        if LineColors.normalized(hex) == cityGreyHex { return ModeGroup.of(mode) == .bus ? 0.55 : 0.8 }
        // Over a city every bus line in its own colour, a little lighter so trams and metros lead.
        return tier == .city && ModeGroup.of(mode) == .bus ? 0.8 : 1
    }

    /// Diameter of a vehicle drawn as a dot: 8 pt over a city (and close in, when its badge would
    /// crowd another), 6 pt over a region. Before, 12 pt with a white ring: dozens of them crowded
    /// the lines.
    static func dotSize(_ tier: Tier) -> Double { tier == .overview ? 6 : 8 }

    /// A station's mode symbol fill: the mode's colour, on a dark map lifted towards white until it
    /// stands clear of the map (#335: the dark blues and purples of trains, S-Bahn, metro and tram
    /// sank into the dark map). Light maps keep the colour as it is.
    static let minimumSymbolContrast = 2.4
    static func symbolHex(_ mode: String, dark: Bool) -> String {
        liftedHex(ModeStyle.defaultHex(mode), dark: dark)
    }

    /// Any symbol colour (the station map's stop symbols in `MapPalette`'s colours), lifted on a dark map as `symbolHex`
    /// lifts a mode's colour; on a light map as it is.
    static func liftedHex(_ hex: String, dark: Bool) -> String {
        guard dark, let c = LineColors.RGB(hex: hex) else { return hex }
        let surface = LineColors.darkSurface
        guard LineColors.contrast(c, surface) < minimumSymbolContrast else { return hex }
        for step in 1...20 {
            let f = Double(step) / 20
            let m = LineColors.RGB(r: c.r + (1 - c.r) * f, g: c.g + (1 - c.g) * f, b: c.b + (1 - c.b) * f)
            if LineColors.contrast(m, surface) >= minimumSymbolContrast { return m.hex }
        }
        return LineColors.white.hex
    }

    /// Seconds of trips asked for ahead of now. Close in 5 min (4 min on refresh: the lines are
    /// already drawn). Zoomed out the lines are the point, and a few minutes leave gaps wherever no
    /// train happens to run: the city view asks 15 min ahead, a region 30, countries 20. Measured
    /// 4.12.2026, 22:20, Vienna and around (gzip): city 0.81 MB for 8 min, 0.96 MB for 18 min
    /// (S-Bahn hops +40 %); region (zoom 8) 0.72 MB for 8 min, 0.88 MB for 33 min (rail hops x2.3);
    /// Central Europe at zoom 6 1.83 MB for 8 min, 1.98 MB for 23 min.
    static func window(tier: Tier, wide: Bool, first: Bool) -> TimeInterval {
        switch tier {
        case .detail: return first ? 5 * 60 : 4 * 60
        case .city: return 15 * 60
        case .overview: return wide ? 20 * 60 : 30 * 60
        }
    }

    /// Close in, a line badge needs this much room (points): one that would touch a badge already
    /// placed becomes a small dot in its line's colour, like Apple Maps thins out its labels.
    static let badgeGapPoints = 40.0

    /// Badges that keep their name: trains first, then metro, tram, bus; within a mode a fixed order
    /// (by ID), so the same vehicles keep their badges from tick to tick. The rest become dots.
    static func declutter(_ vehicles: [LiveVehicle], metersPerPoint: Double) -> [LiveVehicle] {
        guard metersPerPoint.isFinite, metersPerPoint > 0, vehicles.count > 1 else { return vehicles }
        let gap = badgeGapPoints * metersPerPoint
        let order = vehicles.indices.sorted {
            let a = vehicles[$0], b = vehicles[$1]
            return rank(a.mode) != rank(b.mode) ? rank(a.mode) > rank(b.mode) : a.id < b.id
        }
        var placed: [LatLon] = []
        var out = vehicles
        for i in order where !vehicles[i].compact {
            let p = vehicles[i].coordinate
            if placed.contains(where: { abs($0.lat - p.lat) * 111_000 < gap && $0.distance(to: p) < gap }) {
                out[i].compact = true
                out[i].dotSize = dotSize(.city)
            } else {
                placed.append(p)
            }
        }
        return out
    }

    /// Colour used for a line: the feed's, else the mode's. Not used by the app since 09.12.2026 (lines take
    /// `MapPalette`'s colours through `colorHex(_:mode:tier:line:tripId:)`); kept with its tests.
    static func colorHex(_ routeColor: String?, mode: String) -> String {
        let c = (routeColor ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "# ")).uppercased()
        return c.count == 6 && c.allSatisfy(\.isHexDigit) ? c : ModeStyle.defaultHex(mode)
    }

    /// Drawing order: buses at the bottom, rail on top.
    static func rank(_ mode: String) -> Int {
        switch ModeGroup.of(mode) {
        case .bus: return 0
        case .other, .ferry: return 1
        case .tram: return 2
        case .subway: return 3
        case .suburban: return 4
        case .train: return 5
        }
    }

    /// - Parameters:
    ///   - precision: polyline precision that was requested.
    ///   - tolerance: simplification in metres (larger when zoomed out).
    ///   - tier: what the zoom level shows (see `Tier`); zoomed out vehicles are dots without names.
    ///   - buses: in the city view, buses too (only closer in).
    static func build(_ segments: [TripSegment], filter: ModeFilter, precision: Int, tolerance: Double,
                      tier: Tier = .detail, buses: Bool = true,
                      known: [String: TripLive.Known] = [:]) -> Snapshot {
        var shapes: [String: LineShape] = [:]
        var pieces: [String: [VehicleTrack.Piece]] = [:]
        var info: [String: (name: String, mode: String, color: String, realTime: Bool)] = [:]
        let wanted = segments.filter { !excludedModes.contains($0.mode) && filter.allows($0.mode) && shows($0.mode, tier: tier, buses: buses) }
        // Each segment's way, decoded once; a shape that wanders far off is replaced by the straight hop.
        let ways = wanted.map { trackPoints($0, raw: Polyline.decode($0.polyline, precision: precision)) }
        // Trips whose feed has real shapes: there a long straight hop is a gap, not the route.
        let shapedTrips = Set(zip(wanted, ways).compactMap { s, way -> String? in
            guard let id = s.trips.first?.tripId, way.followsTracks else { return nil }
            return id
        })
        for (s, way) in zip(wanted, ways) {
            guard s.from.coordinate.isValidCoordinate,
                  s.to.coordinate.isValidCoordinate, s.arrival >= s.departure,
                  let trip = s.trips.first else { continue }
            let color = colorHex(s.routeColor, mode: s.mode, tier: tier,
                                 line: TransitLabels.clean(trip.routeShortName) ?? TransitLabels.clean(trip.displayName), tripId: trip.tripId)
            let raw = way.points
            if raw.count <= 2, s.from.coordinate.distance(to: s.to.coordinate) > maxSegmentMeters { continue }
            if isStrayStraight(s, followsTracks: way.followsTracks, tier: tier) { continue }
            let points = Polyline.simplify(raw, toleranceMeters: tolerance)
            guard points.count > 1 else { continue }
            let shapeKey = shapeKey(s, color: color, straight: !way.followsTracks)
            let drawn = !isTerminusJump(s, raw: raw.count, shaped: shapedTrips.contains(trip.tripId))
            // No vehicle gliding across the city along that straight line either.
            guard drawn else { continue }
            if shapes[shapeKey] == nil { shapes[shapeKey] = LineShape(id: shapeKey, mode: s.mode, colorHex: color, points: points) }
            guard moves(s.mode, tier: tier) else { continue }
            // Without live data from Transitous, the delay the departure board found (extra live
            // sources such as VRR's) moves the vehicle too (wish #58).
            let shift = s.realTime ? 0 : knownShift(s, known[trip.tripId])
            let departure = s.departure.addingTimeInterval(shift), arrival = s.arrival.addingTimeInterval(shift)
            let delayValue = (departure.timeIntervalSince(s.scheduledDeparture) / 60).rounded()
            guard delayValue.isFinite else { continue }
            let delay = Int(max(-1440, min(1440, delayValue)))
            pieces[trip.tripId, default: []].append(VehicleTrack.Piece(
                departure: departure, arrival: arrival, ruler: PolylineRuler(points), toName: s.to.name, delayMinutes: delay))
            let live = s.realTime || known[trip.tripId]?.expected != nil
            if info[trip.tripId] == nil {
                let name = TransitLabels.clean(trip.routeShortName) ?? TransitLabels.clean(trip.displayName) ?? ModeStyle.label(s.mode)
                info[trip.tripId] = (name, s.mode, color, live)
            } else if live, info[trip.tripId]?.realTime == false {
                info[trip.tripId]?.realTime = true
            }
        }
        let tracks = pieces.compactMap { id, list -> VehicleTrack? in
            guard let i = info[id] else { return nil }
            return VehicleTrack(id: id, name: i.name, mode: i.mode, colorHex: i.color, realTime: i.realTime,
                                pieces: list.sorted { $0.departure < $1.departure }, compact: tier != .detail,
                                dotSize: dotSize(tier))
        }
        return Snapshot(shapes: capped(Array(shapes.values)), tracks: tracks)
    }

    /// How far a segment without live times moves for a delay known from elsewhere: from the stop
    /// the delay was found at on (a minute's slack for rounding), only later, never earlier.
    static func knownShift(_ s: TripSegment, _ known: TripLive.Known?) -> TimeInterval {
        guard let known, let delay = known.delay, delay > 0,
              s.scheduledDeparture >= known.scheduled.addingTimeInterval(-60) else { return 0 }
        return min(delay, 24 * 3600)
    }

    /// At most `maxShapes` lines, in drawing order (buses at the bottom, rail on top). Over the cap the
    /// lowest ranks go first: before, the cap kept the buses and trams and cut the trains off.
    static func capped(_ shapes: [LineShape]) -> [LineShape] {
        let kept = shapes.count <= maxShapes ? shapes
            : Array(shapes.sorted { rank($0.mode) != rank($1.mode) ? rank($0.mode) > rank($1.mode) : $0.id < $1.id }.prefix(maxShapes))
        return kept.sorted { rank($0.mode) != rank($1.mode) ? rank($0.mode) < rank($1.mode) : $0.id < $1.id }
    }

    /// Stations at most this close are one (feeds name the same station twice: "Wien Hbf" and
    /// "Wien Hauptbahnhof", with platforms apart).
    static let hubMergeMeters = 350.0
    static let maxHubs = 250
    /// Names on the city view: about as many as Apple Maps shows over a city (Vienna: ten to twelve).
    static let maxHubLabels = 12
    /// Over a region only the biggest stations, each a dot with its name, the rest stays line only.
    static let maxOverviewHubs = 8

    /// Train and metro stations of the zoomed-out map, biggest first: in the city view each a dot,
    /// the biggest named as long as no bigger name is closer than an eighth of the map (labels do
    /// not pile up); over a region (`overview`) only the few biggest, named, a sixth of the map apart.
    /// The most important named one is `primary` (a bigger name); a station trains stop at is `rail`.
    static func hubs(_ segments: [TripSegment], filter: ModeFilter, spanMeters: Double, tier: Tier = .city) -> [MapHub] {
        var best: [String: SegmentStop] = [:]
        var railStops = Set<String>()
        for s in segments where !excludedModes.contains(s.mode) && filter.allows(s.mode)
            && (isRail(s.mode) || ModeGroup.of(s.mode) == .subway) {
            for p in [s.from, s.to] where p.coordinate.isValidCoordinate {
                let key = p.stopId ?? "\(p.name)@\(p.lat),\(p.lon)"
                if best[key] == nil { best[key] = p }
                if isRail(s.mode) { railStops.insert(key) }
            }
        }
        let sorted = best.sorted {
            ($0.value.importance ?? 0) != ($1.value.importance ?? 0) ? ($0.value.importance ?? 0) > ($1.value.importance ?? 0) : $0.value.name < $1.value.name
        }
        var kept: [(stop: SegmentStop, name: String, rail: Bool)] = []
        for (key, p) in sorted {
            if let i = kept.firstIndex(where: { $0.stop.coordinate.distance(to: p.coordinate) < hubMergeMeters }) {
                // The shorter name of the same station ("Wien Hbf" rather than "Wien Hauptbahnhof").
                if p.name.count < kept[i].name.count, p.name.count >= 3 { kept[i].name = p.name }
                if railStops.contains(key) { kept[i].rail = true }
                continue
            }
            kept.append((p, p.name, railStops.contains(key)))
            if kept.count >= maxHubs { break }
        }
        let overview = tier == .overview
        let gap = Swift.max(400, spanMeters / (overview ? 6 : 8))
        let maxLabels = overview ? maxOverviewHubs : maxHubLabels
        var named: [LatLon] = []
        var list: [MapHub] = []
        for k in kept {
            let free = named.count < maxLabels && (k.stop.importance ?? 0) > 0
                && !named.contains { $0.distance(to: k.stop.coordinate) < gap }
            if free { named.append(k.stop.coordinate) }
            // Over a region an unnamed station is no dot of its own: hundreds of them would be noise.
            if overview, !free { continue }
            list.append(MapHub(id: k.stop.stopId ?? k.name, name: k.name, coordinate: k.stop.coordinate,
                               importance: k.stop.importance ?? 0, labeled: free, rail: k.rail, primary: free && named.count == 1))
        }
        return list
    }

    /// A shape this many times longer than the straight line between its two stops (and at least
    /// `minDetourMeters` longer) does not follow the tracks: Metrovalencia's shapes run back and
    /// forth across the city between two stations 500 m apart (#224), and Paris and Munich have a
    /// few such pieces too. Real shapes between consecutive stops stay well below that.
    static let maxDetourRatio = 2.5
    static let minDetourMeters = 1_000.0
    /// ... and only when it also strays far from both stops: farther than they are apart, and more
    /// than 1.5 km. A bus that has to go round a river keeps its road: Krems to Mautern (bus 486,
    /// 2.6 km apart) takes the bridge 2 km east, 7.5 km in all, and was drawn straight across the
    /// Danube (feedback 2026-11-30). Every broken Valencia piece runs out much farther.
    static let minStrayMeters = 1_500.0
    /// ... and only when the vehicle could not cover the shape in its scheduled time: Wien Westbahnhof
    /// to Wien Meidling is 2.5 km apart, but the tracks run out west via Penzing, 10.5 km in 21 minutes
    /// (about 30 km/h). Straightened, the EC 202/144 ran north-south through Sechshaus on the map
    /// (feedback 2026-12-09). Every broken Valencia piece needs 94 km/h or more (tram) and 142 km/h or
    /// more (metro) to make sense. Trains may be faster than city lines.
    static let maxCityShapeSpeed = 60.0 / 3.6
    static let maxRailShapeSpeed = 160.0 / 3.6

    /// The way a segment is drawn and travelled: its shape, or the straight hop between its stops
    /// when the shape wanders far off (`followsTracks` false then, as for feeds without shapes).
    static func trackPoints(_ s: TripSegment, raw: [LatLon]) -> (points: [LatLon], followsTracks: Bool) {
        guard raw.count > 2 else { return (raw, false) }
        let direct = s.from.coordinate.distance(to: s.to.coordinate)
        let length = zip(raw, raw.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
        guard length > direct * maxDetourRatio, length - direct > minDetourMeters else { return (raw, true) }
        let stray = raw.reduce(0) { Swift.max($0, Swift.min($1.distance(to: s.from.coordinate), $1.distance(to: s.to.coordinate))) }
        guard stray > Swift.max(direct, minStrayMeters) else { return (raw, true) }
        let seconds = s.arrival.timeIntervalSince(s.departure)
        if seconds > 0, length / seconds <= (isRail(s.mode) ? maxRailShapeSpeed : maxCityShapeSpeed) { return (raw, true) }
        return ([s.from.coordinate, s.to.coordinate], false)
    }

    /// One drawing per hop and colour. A straight hop is the same line both ways, so it is drawn once
    /// for A to B and B to A (lines without shapes are otherwise doubled on top of each other).
    static func shapeKey(_ s: TripSegment, color: String, straight: Bool) -> String {
        let a = s.from.stopId ?? s.from.name, b = s.to.stopId ?? s.to.name
        guard straight else { return "\(a)>\(b)|\(color)" }
        return a <= b ? "\(a)-\(b)|\(color)" : "\(b)-\(a)|\(color)"
    }

    /// Zoomed out, a bus or tram hop without a shape longer than this is left out: drawn it is a
    /// straight grey stroke across blocks and parks (feedback Dec 2026, "white lines"), and over a
    /// whole city view there are many. Close in it stays: there it joins two nearby stops.
    static let maxStraightCityHopMeters = 2_500.0

    static func isStrayStraight(_ s: TripSegment, followsTracks: Bool, tier: Tier) -> Bool {
        guard tier != .detail, !followsTracks else { return false }
        switch ModeGroup.of(s.mode) {
        case .bus, .tram: return s.from.coordinate.distance(to: s.to.coordinate) > maxStraightCityHopMeters
        default: return false
        }
    }

    /// Trains of every kind: what the zoomed-out map still shows.
    static func isRail(_ mode: String) -> Bool {
        switch ModeGroup.of(mode) {
        case .train, .suburban: return true
        default: return false
        }
    }

    /// A line that runs A to B and back (not a circle) can come with one stop-to-stop hop from one
    /// end straight to the other: the turn at the terminus, or a trip that continues as the next one.
    /// Drawn, it looked like the line were a closed loop. Such a hop is straight (no shape), long,
    /// and on a trip whose other hops do follow the tracks; it is left out of the line drawing.
    static func isTerminusJump(_ s: TripSegment, raw points: Int, shaped: Bool) -> Bool {
        guard points <= 2, shaped else { return false }
        switch ModeGroup.of(s.mode) {
        case .subway, .tram, .bus: return s.from.coordinate.distance(to: s.to.coordinate) > 2_500
        default: return false
        }
    }

    /// Vehicles inside `min`…`max` at `t`, rail first when there are too many to draw.
    static func vehicles(_ tracks: [VehicleTrack], at t: Date, min: LatLon, max: LatLon) -> [LiveVehicle] {
        let list = tracks.compactMap { $0.vehicle(at: t) }.filter {
            $0.coordinate.lat >= min.lat && $0.coordinate.lat <= max.lat && $0.coordinate.lon >= min.lon && $0.coordinate.lon <= max.lon
        }
        guard list.count > maxVehicles else { return list }
        return Array(list.sorted { rank($0.mode) > rank($1.mode) }.prefix(maxVehicles))
    }


    /// Vehicles are asked for from this long ago: a bus that stands at a stop for a minute or two
    /// keeps the hop it came on and stays on the map, instead of vanishing until it leaves again.
    static let lookBack: TimeInterval = 3 * 60

    /// How long a pin glides to its next position when positions are worked out every `tick` seconds.
    /// A little longer than the tick, so a pin never stops between two ticks (a late tick made the
    /// vehicles move in hops, "like pigeons", Munich, 18.11.2026). Each target is where the vehicle
    /// will be when the glide ends (`now + glide`), so the pin is on time instead of a tick behind.
    static func glide(tick: TimeInterval) -> TimeInterval { tick + Swift.max(0.5, tick * 0.25) }
    /// Fastest a vehicle pin may appear to glide (m/s, about 430 km/h). Anything faster is a jump.
    static let maxGlideSpeed = 120.0
    /// Whether a pin should glide from `from` to `to`, or jump there at once. After the app or the map
    /// was away (background, another tab, a pan that held the updates back), the first update would
    /// otherwise race every vehicle across minutes of travel in one glide ("trains move fast for a few
    /// seconds", #368). So: jump when the last update is more than a few glides old, or when the glide
    /// would be faster than any train.
    static func shouldGlide(from: LatLon, to: LatLon, glide: TimeInterval, sinceLastUpdate: TimeInterval?) -> Bool {
        guard glide > 0, let gap = sinceLastUpdate, gap <= 3 * glide else { return false }
        return from.distance(to: to) / glide <= maxGlideSpeed
    }
    /// Simplification for a map showing `spanMeters` across: about a pixel or two.
    /// Up to a few hundred metres zoomed out over a region, where a pixel is that much.
    static func tolerance(spanMeters: Double) -> Double { Swift.max(2, Swift.min(500, spanMeters / 800)) }
}

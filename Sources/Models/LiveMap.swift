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
    /// Zoomed out: drawn as a small dot in the line's colour, without the name.
    var compact = false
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
                    nextStop: next, delayMinutes: delay, realTime: realTime, compact: compact)
    }
}

/// Turns `/map/trips` segments into line shapes and vehicle tracks. Runs off the main thread;
/// the map then only asks the tracks for positions, which is cheap.
enum LiveMap {
    /// Flights cross the whole map.
    static let excludedModes: Set<String> = ["AIRPLANE"]
    /// A hop without a shape longer than this would be a straight line across the country, off the
    /// tracks. Measured stop to stop: the segment's `distance` from the server is the whole trip's,
    /// and filtering on it hid every long-distance and high-speed train (Frecciarossa, Italo, ICE).
    static let maxSegmentMeters = 200_000.0
    /// Upper bounds that keep MapKit smooth on older phones.
    static let maxShapes = 1500
    static let maxVehicles = 300

    struct Snapshot: Sendable {
        var shapes: [LineShape] = []
        var tracks: [VehicleTrack] = []
    }

    /// How much of the network the map shows at a zoom level.
    enum Tier: Sendable, Equatable {
        /// Close in: every line in its own colour, vehicles with names.
        case detail
        /// A city as a whole, like Apple Maps' transit view: metro and trains in colour, trams (and
        /// buses, closer in) as thin grey lines, the big stations named. Only trains and metros move.
        case city
        /// A region or more: trains only, as dots on thin lines.
        case overview
    }

    /// Zoomed out, trams and buses are a quiet grey web under the metro and train lines.
    static let cityGreyHex = "8E949C"
    /// Zoomed out, trains whose feed gives no colour (most S-Bahn and regional trains) are drawn
    /// in one railway blue, as on Apple's transit map, so the network reads as one.
    static let railBlueHex = "3F7BE0"

    /// Colour of a line at a tier.
    static func colorHex(_ routeColor: String?, mode: String, tier: Tier) -> String {
        guard tier != .detail else { return colorHex(routeColor, mode: mode) }
        if tier == .city, !isRail(mode), ModeGroup.of(mode) != .subway { return cityGreyHex }
        let c = (routeColor ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        if c.count == 6, c.allSatisfy(\.isHexDigit) { return colorHex(routeColor, mode: mode) }
        switch ModeGroup.of(mode) {
        case .suburban: return railBlueHex
        case .train where mode == "REGIONAL_RAIL" || mode == "REGIONAL_FAST_RAIL" || mode == "RAIL": return railBlueHex
        default: return colorHex(routeColor, mode: mode)
        }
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

    /// Vehicles a tier moves: in the city view only trains and metros, as dots.
    static func moves(_ mode: String, tier: Tier) -> Bool {
        tier == .detail || isRail(mode) || (tier == .city && ModeGroup.of(mode) == .subway)
    }

    /// Colour used for a line: the feed's, else the mode's.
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
                      tier: Tier = .detail, buses: Bool = true) -> Snapshot {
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
            let color = colorHex(s.routeColor, mode: s.mode, tier: tier)
            let raw = way.points
            if raw.count <= 2, s.from.coordinate.distance(to: s.to.coordinate) > maxSegmentMeters { continue }
            let points = Polyline.simplify(raw, toleranceMeters: tolerance)
            guard points.count > 1 else { continue }
            let shapeKey = shapeKey(s, color: color, straight: !way.followsTracks)
            let drawn = !isTerminusJump(s, raw: raw.count, shaped: shapedTrips.contains(trip.tripId))
            // No vehicle gliding across the city along that straight line either.
            guard drawn else { continue }
            if shapes[shapeKey] == nil { shapes[shapeKey] = LineShape(id: shapeKey, mode: s.mode, colorHex: color, points: points) }
            guard moves(s.mode, tier: tier) else { continue }
            let delayValue = (s.departure.timeIntervalSince(s.scheduledDeparture) / 60).rounded()
            guard delayValue.isFinite else { continue }
            let delay = Int(max(-1440, min(1440, delayValue)))
            pieces[trip.tripId, default: []].append(VehicleTrack.Piece(
                departure: s.departure, arrival: s.arrival, ruler: PolylineRuler(points), toName: s.to.name, delayMinutes: delay))
            if info[trip.tripId] == nil {
                let name = TransitLabels.clean(trip.routeShortName) ?? TransitLabels.clean(trip.displayName) ?? ModeStyle.label(s.mode)
                info[trip.tripId] = (name, s.mode, color, s.realTime)
            }
        }
        let tracks = pieces.compactMap { id, list -> VehicleTrack? in
            guard let i = info[id] else { return nil }
            return VehicleTrack(id: id, name: i.name, mode: i.mode, colorHex: i.color, realTime: i.realTime,
                                pieces: list.sorted { $0.departure < $1.departure }, compact: tier != .detail)
        }
        let orderedShapes = shapes.values.sorted { rank($0.mode) != rank($1.mode) ? rank($0.mode) < rank($1.mode) : $0.id < $1.id }
        return Snapshot(shapes: Array(orderedShapes.prefix(maxShapes)), tracks: tracks)
    }

    /// Stations at most this close are one (feeds name the same station twice: "Wien Hbf" and
    /// "Wien Hauptbahnhof", with platforms apart).
    static let hubMergeMeters = 350.0
    static let maxHubs = 250
    static let maxHubLabels = 14

    /// Train and metro stations of the city view, biggest first: each a dot, the biggest named,
    /// as long as no bigger name is closer than about a ninth of the map (labels do not pile up).
    static func hubs(_ segments: [TripSegment], filter: ModeFilter, spanMeters: Double) -> [MapHub] {
        var best: [String: SegmentStop] = [:]
        for s in segments where !excludedModes.contains(s.mode) && filter.allows(s.mode)
            && (isRail(s.mode) || ModeGroup.of(s.mode) == .subway) {
            for p in [s.from, s.to] where p.coordinate.isValidCoordinate {
                let key = p.stopId ?? "\(p.name)@\(p.lat),\(p.lon)"
                if best[key] == nil { best[key] = p }
            }
        }
        let sorted = best.values.sorted {
            ($0.importance ?? 0) != ($1.importance ?? 0) ? ($0.importance ?? 0) > ($1.importance ?? 0) : $0.name < $1.name
        }
        var kept: [(stop: SegmentStop, name: String)] = []
        for p in sorted {
            if let i = kept.firstIndex(where: { $0.stop.coordinate.distance(to: p.coordinate) < hubMergeMeters }) {
                // The shorter name of the same station ("Wien Hbf" rather than "Wien Hauptbahnhof").
                if p.name.count < kept[i].name.count, p.name.count >= 3 { kept[i].name = p.name }
                continue
            }
            kept.append((p, p.name))
            if kept.count >= maxHubs { break }
        }
        let gap = Swift.max(400, spanMeters / 9)
        var named: [LatLon] = []
        return kept.map { k in
            let free = named.count < maxHubLabels && (k.stop.importance ?? 0) > 0
                && !named.contains { $0.distance(to: k.stop.coordinate) < gap }
            if free { named.append(k.stop.coordinate) }
            return MapHub(id: k.stop.stopId ?? k.name, name: k.name, coordinate: k.stop.coordinate,
                          importance: k.stop.importance ?? 0, labeled: free)
        }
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

    /// The way a segment is drawn and travelled: its shape, or the straight hop between its stops
    /// when the shape wanders far off (`followsTracks` false then, as for feeds without shapes).
    static func trackPoints(_ s: TripSegment, raw: [LatLon]) -> (points: [LatLon], followsTracks: Bool) {
        guard raw.count > 2 else { return (raw, false) }
        let direct = s.from.coordinate.distance(to: s.to.coordinate)
        let length = zip(raw, raw.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
        guard length > direct * maxDetourRatio, length - direct > minDetourMeters else { return (raw, true) }
        let stray = raw.reduce(0) { Swift.max($0, Swift.min($1.distance(to: s.from.coordinate), $1.distance(to: s.to.coordinate))) }
        guard stray > Swift.max(direct, minStrayMeters) else { return (raw, true) }
        return ([s.from.coordinate, s.to.coordinate], false)
    }

    /// One drawing per hop and colour. A straight hop is the same line both ways, so it is drawn once
    /// for A to B and B to A (lines without shapes are otherwise doubled on top of each other).
    static func shapeKey(_ s: TripSegment, color: String, straight: Bool) -> String {
        let a = s.from.stopId ?? s.from.name, b = s.to.stopId ?? s.to.name
        guard straight else { return "\(a)>\(b)|\(color)" }
        return a <= b ? "\(a)-\(b)|\(color)" : "\(b)-\(a)|\(color)"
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
    /// Simplification for a map showing `spanMeters` across: about a pixel or two.
    /// Up to a few hundred metres zoomed out over a region, where a pixel is that much.
    static func tolerance(spanMeters: Double) -> Double { Swift.max(2, Swift.min(500, spanMeters / 800)) }
}

import Foundation

/// The walk of a change: what makes it longer than the router's plain walking time, and how long
/// it takes this user. The router (MOTIS) already walks at the user's speed when "Use my walking
/// speed" is on; this adds what it does not know – waiting for lifts, a platform that changed after
/// planning, finding the way in a big station – and the user's own extra time.
struct TransferWalk: Equatable, Sendable {
    /// Planned walking seconds (sum of the walk legs between the two vehicles).
    var plannedSeconds: Double
    /// Floors climbed or descended (from the walk steps' levels).
    var levels: Double = 0
    var elevators = 0
    /// The live platform differs from the planned one (the router's walk was for the old platform).
    var platformChanged = false
    /// Arriving and leaving at different stations.
    var stationChange = false
    /// Three or more levels in the walk: a big multi-level station.
    var bigStation = false

    init(plannedSeconds: Double, levels: Double = 0, elevators: Int = 0, platformChanged: Bool = false,
         stationChange: Bool = false, bigStation: Bool = false) {
        self.plannedSeconds = plannedSeconds
        self.levels = levels
        self.elevators = elevators
        self.platformChanged = platformChanged
        self.stationChange = stationChange
        self.bigStation = bigStation
    }

    /// Metres from where the router's walk ends to the platform of the track (and from the arriving one), when
    /// the feed has one point for the whole station (`PlatformWalk`, #427). Counted in `plannedSeconds`.
    var platformMeters = 0.0

    /// Walking speed for the platform part (the router's own, about 4.3 km/h; same as `PlatformWalk.speed`).
    static let platformSpeed = 1.2
    /// Where the platform metres come from. The app sets it to `StationPlatforms.shared` at launch; the widgets
    /// and the watch, which build this file without the platform lookup, keep 0.
    nonisolated(unsafe) static var platformLookup: (Leg, [Leg], Leg) -> Double = { _, _, _ in 0 }

    init(incoming: Leg, walks: [Leg], outgoing: Leg, platformMeters: Double? = nil) {
        self.platformMeters = platformMeters ?? Self.platformLookup(incoming, walks, outgoing)
        plannedSeconds = Double(walks.reduce(0) { $0 + $1.duration }) + self.platformMeters / Self.platformSpeed
        var floors = 0.0, lifts = 0
        var seen = Set<Double>()
        for step in walks.flatMap({ $0.steps ?? [] }) {
            if let a = step.fromLevel, let b = step.toLevel { floors += abs(b - a); seen.insert(a); seen.insert(b) }
            if step.relativeDirection == "ELEVATOR" { lifts += 1 }
        }
        levels = floors
        elevators = lifts
        bigStation = seen.count >= 3
        func moved(_ p: Place) -> Bool { p.track != nil && p.scheduledTrack != nil && p.track != p.scheduledTrack }
        platformChanged = moved(incoming.to) || moved(outgoing.from)
        stationChange = incoming.to.stationId != outgoing.from.stationId
    }
}

/// How long changes take this user. Starts from general values; "Learn from my trips" moves them
/// (`TripLearning`, a Bayesian update). All in seconds except the factor and the spreads.
struct WalkModel: Equatable, Sendable, Codable {
    /// Multiplier on the router's walking time (median). 1.05: walks take a little longer than planned.
    var factor = 1.05
    var perLevel = 10.0
    var perElevator = 30.0
    var platformChange = 60.0
    var stationChange = 30.0
    var bigStation = 30.0
    /// Getting off, finding the way: the user's own overhead per change.
    var overhead = 0.0
    /// Spread of the walk time around the model (log-normal sigma).
    var sigma = 0.10
    /// Uncertainty of the seven values above (covariance, row-major 7 × 7). Learning shrinks it.
    var covariance: [Double] = WalkModel.priorCovariance
    /// Changes the model has learned from.
    var observations = 0

    static let priorSD: [Double] = [0.20, 10, 30, 45, 45, 30, 15]
    static let priorCovariance: [Double] = (0..<49).map { $0 % 8 == 0 ? pow(priorSD[$0 / 7], 2) : 0 }
    static let prior = WalkModel()
    static let storageKey = "smartWalkModel"

    var parameters: [Double] { [factor, perLevel, perElevator, platformChange, stationChange, bigStation, overhead] }

    init() {}

    init(parameters p: [Double], sigma: Double, covariance: [Double], observations: Int) {
        factor = p[0]; perLevel = p[1]; perElevator = p[2]; platformChange = p[3]
        stationChange = p[4]; bigStation = p[5]; overhead = p[6]
        self.sigma = sigma; self.covariance = covariance; self.observations = observations
    }

    /// The learned model when "Learn from my trips" is on and has learned one, else the general values.
    static var current: WalkModel {
        guard UserDefaults.standard.bool(forKey: SmartRouting.learnTripsKey),
              let data = UserDefaults.standard.data(forKey: storageKey),
              let m = try? JSONDecoder().decode(WalkModel.self, from: data), m.covariance.count == 49 else { return .prior }
        return m
    }

    static func features(_ w: TransferWalk) -> [Double] {
        [w.plannedSeconds, w.levels, Double(w.elevators), w.platformChanged ? 1 : 0, w.stationChange ? 1 : 0, w.bigStation ? 1 : 0, 1]
    }

    /// Expected walk in seconds for a change (without the user's "Extra time for changes").
    func expectedSeconds(_ w: TransferWalk) -> Double {
        zip(parameters, Self.features(w)).reduce(0) { $0 + $1.0 * $1.1 }
    }

    /// Spread for this walk: the model's own plus how unsure the model still is (x' C x).
    func spread(_ w: TransferWalk) -> Double {
        let x = Self.features(w), mid = expectedSeconds(w)
        guard mid > 0 else { return sigma }
        var v = 0.0
        for i in 0..<7 { for j in 0..<7 { v += x[i] * covariance[i * 7 + j] * x[j] } }
        return (sigma * sigma + max(0, v) / (mid * mid)).squareRoot()
    }

    /// Seven equally likely walk times around the expected one.
    func samples(_ w: TransferWalk, extraSeconds: Double = 0) -> [Double] {
        let mid = max(0, expectedSeconds(w)), s = spread(w)
        return Self.z.map { mid * exp(s * $0) + extraSeconds }
    }

    static let z: [Double] = [-1.465, -0.792, -0.366, 0, 0.366, 0.792, 1.465]
}

/// The minimum time the router keeps for every change (MOTIS `minTransferTime`, minutes). Without it
/// Transitous plans a change in a minute whenever the stops are close: in Vienna about a third of the
/// U-Bahn → bus changes on a morning test (10 routes, Dec 2026), U1 → 26A at Kagran with the bus leaving
/// one timetable minute after the train. Timetable minutes are rounded down (Wiener Linien plans in
/// 15/30 s steps), so that minute is often 20 s in real life, and the way down from the platform takes
/// longer: the app offered buses one cannot catch. Two minutes is what other planners keep for such changes.
enum TransferTime {
    static let minimumMinutes = 2

    /// The router puts its minimum into the walk itself (a 56 m walk lasting exactly 2 min). Plans the
    /// app judges live ("Change no longer works", minutes to spare, the chance of a change) use the
    /// real walk instead, else a U-Bahn half a minute late would already break the change. Only walks
    /// between two rides that last exactly the minimum and have a distance are shortened, to the
    /// router's own walking time: distance at `speed`, rounded up to whole minutes, at least one
    /// (matches Transitous' walks of 56–350 m, Dec 2026). The wait moves to the stop.
    static func natural(_ it: Itinerary, speed: Double? = nil) -> Itinerary {
        let pace = (speed ?? 0) > 0.3 ? speed! : 1.2
        let padded = minimumMinutes * 60
        var out = it
        var changed = false
        for i in it.legs.indices where it.legs[i].mode == "WALK" && it.legs[i].duration == padded {
            guard let d = it.legs[i].distance, d > 0,
                  it.legs[..<i].contains(where: \.isTransit), it.legs[(i + 1)...].contains(where: \.isTransit) else { continue }
            let walk = max(60, Int((d / pace / 60).rounded(.up)) * 60)
            guard walk < padded else { continue }
            var l = it.legs[i]
            l.duration = walk
            l.endTime = l.startTime.addingTimeInterval(Double(walk))
            l.scheduledEndTime = l.scheduledStartTime.addingTimeInterval(Double(walk))
            l.to.arrival = l.endTime
            out.legs[i] = l
            changed = true
        }
        return changed ? out : it
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// "Board at the front · Take exit B2": worked out per trip from where the walk after the ride leaves
/// the platform (stairs, lift, the station door it uses) or, at a change, where the next train leaves.
/// The door can also be one the user picked, which Publit remembers for that station and destination.
extension ExitAdvice {
    /// "Board at the front": before the ride (route, waiting at the platform, watch).
    var boardText: String? {
        switch part {
        case .front: return L10n.t("Board at the front")
        case .middle: return L10n.t("Board in the middle")
        case .back: return L10n.t("Board at the back")
        case nil: return nil
        }
    }

    /// "Front of the train", for a line that already names the ride.
    var partText: String? {
        switch part {
        case .front: return L10n.t("Front of the train")
        case .middle: return L10n.t("Middle of the train")
        case .back: return L10n.t("Back of the train")
        case nil: return nil
        }
    }

    /// Why that part: "Closest to exit B2", "Closest to your next train", "Closest to the way out".
    var reason: String? {
        guard part != nil else { return nil }
        if forChange { return L10n.t("Closest to your next train") }
        if let door { return L10n.f("Closest to exit %@", door) }
        return L10n.t("Closest to the way out")
    }

    /// One short line for on board and the Live Activity: "Front of the train · Exit B2".
    var short: String? {
        let parts = [partText, door.map { L10n.f("Exit %@", $0) }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: Working it out

    /// Only rides that stop at a platform in a station: metro and trains.
    static func applies(to ride: Leg) -> Bool { ride.isTransit && StationExits.stationModes.contains(ride.mode) }

    /// The platforms a train may stop at there, from OpenStreetMap; empty: not known. The app sets it to
    /// `StationPlatforms.shared` at launch; the watch and the widgets, built without that file, keep none.
    nonisolated(unsafe) static var platformLookup: (Place) -> [PlatformOutline] = { _ in [] }

    /// How far (metres, along the direction of travel) the way out must be from the middle of the platform
    /// to be "front" or "back"; within `middleBand` it is the middle, in between it is not said.
    static let endBand = 25.0
    static let middleBand = 10.0
    /// The same as shares of half the platform's length, for platforms that are known: the middle third is
    /// "middle", the outer quarters are "front" and "back".
    static let middleShare = 1.0 / 3
    static let endShare = 0.5
    /// A platform turned further than this from the direction of travel belongs to another line.
    static let maxPlatformTurn = 30.0
    /// Stairs further to the side of the platform's line than this are not its stairs.
    static let maxStairsAside = 30.0
    /// Further than this from the stop, a point is not on this platform.
    static let maxReach = 400.0
    /// The walk leaves the platform within this distance, else it is not the platform's stairs.
    static let platformReach = 250.0

    /// The advice for the ride at `index`, or nil when there is nothing to say. `corrected`: with the
    /// user's own "Not right?" correction for this station, line and direction (false: what Publit works out).
    /// `platforms`: where a place's platforms come from (tests).
    static func forRide(_ index: Int, in legs: [Leg], exits: StationExits = .shared, corrected: Bool = true,
                        platforms: (Place) -> [PlatformOutline] = platformLookup) -> ExitAdvice? {
        guard let ride = legs[safe: index], applies(to: ride) else { return nil }
        // Worked out on the iPhone and sent along (the watch gets no walking directions).
        if let sent = ride.exitAdvice { return sent.isEmpty ? nil : sent }
        var advice = ExitAdvice(part: nil)
        var target: LatLon?, stairs: LatLon?
        var nextTrain: Leg?
        if let walk = legs[safe: index + 1], !walk.isTransit {
            let route = WalkRoute(leg: walk, exits: exits)
            if StationExits.leavesStation(legs, at: index + 1) {
                if let door = route.exitDoor {
                    advice.door = door.label
                    advice.doorSaved = door.label != nil && exits.preferred(for: walk)?.label == door.label
                }
            } else {
                advice.forChange = legs[safe: index + 2]?.isTransit ?? false
            }
            stairs = leavesPlatform(route)
            target = stairs ?? route.exitDoor?.point
            if target == nil, advice.forChange { nextTrain = legs[safe: index + 2] }
        } else if let next = legs[safe: index + 1], next.isTransit {
            // Same platform or across it: the next train's stop.
            advice.forChange = true
            nextTrain = next
        }
        if let target {
            let own = platforms(ride.to)
            let floor = legs[safe: index + 1]?.steps?.first?.fromLevel
            if !misled(stairs, from: floor, platforms: own) { advice.part = part(arriving: ride, towards: [target], platforms: own) }
        } else if let nextTrain {
            // Across the platform every door is as good: only an end is worth saying.
            let p = part(arriving: ride, towards: middles(ofNext: nextTrain, platforms: platforms), platforms: platforms(ride.to))
            advice.part = p == .middle ? nil : p
        }
        if corrected, let key = correctionKey(index, in: legs), let own = exits.correctedPart(key) {
            advice.part = own
            advice.partSaved = true
        }
        return advice.isEmpty ? nil : advice
    }

    // MARK: "Not right?"

    /// What a correction is remembered for: the station (about 100 m), the line and its direction, and
    /// where you go from there (the next line at a change, else the walk's destination, about 1 km).
    static func correctionKey(_ index: Int, in legs: [Leg]) -> String? {
        guard let ride = legs[safe: index], applies(to: ride) else { return nil }
        var target = ""
        if let next = legs[safe: index + 1], next.isTransit {
            target = "change:" + next.lineName
        } else if let walk = legs[safe: index + 1] {
            if let next = legs[safe: index + 2], next.isTransit, !StationExits.leavesStation(legs, at: index + 1) {
                target = "change:" + next.lineName
            } else {
                target = String(format: "%.2f,%.2f", walk.to.coordinate.lat, walk.to.coordinate.lon)
            }
        }
        return [StationExits.areaKey(ride.to.coordinate), ride.lineName, ride.headsign ?? "", target].joined(separator: "|")
    }

    /// Remembers the part the user says is right for this ride (nil: back to what Publit works out)
    /// and returns the anonymous report for publit.eu, when Publit had said something else.
    @discardableResult
    static func correct(_ index: Int, in legs: [Leg], to part: Part?, exits: StationExits = .shared) -> TrainPartReport? {
        guard let key = correctionKey(index, in: legs), let ride = legs[safe: index] else { return nil }
        let said = forRide(index, in: legs, exits: exits, corrected: false)
        exits.setCorrectedPart(part, for: key)
        guard let part, part != said?.part else { return nil }
        var forChange = said?.forChange ?? false
        if !forChange, let next = legs[safe: index + 1] {
            forChange = next.isTransit || (legs[safe: index + 2]?.isTransit == true && !StationExits.leavesStation(legs, at: index + 1))
        }
        return TrainPartReport(station: ride.to.name, line: ride.lineName, headsign: ride.headsign ?? "", mode: ride.mode,
                               said: said?.part?.rawValue ?? "", right: part.rawValue, change: forChange,
                               lat: (ride.to.coordinate.lat * 1000).rounded() / 1000,
                               lon: (ride.to.coordinate.lon * 1000).rounded() / 1000)
    }
}

/// "Board at the back" was right, not "at the front": sent to publit.eu without anything about the
/// person or the device (station, line, direction, what was said and what is right, rounded position).
struct TrainPartReport: Codable, Equatable, Sendable {
    let station: String
    let line: String
    let headsign: String
    let mode: String
    let said: String
    let right: String
    let change: Bool
    let lat: Double
    let lon: Double
    var platform = "ios"
    var app = AppInfo.version
}

extension StationExits {
    /// Parts of the train the user said are right ("Not right?"): `ExitAdvice.correctionKey` → part.
    static let correctedPartKey = "correctedTrainParts"

    func correctedPart(_ key: String) -> ExitAdvice.Part? {
        ((defaults.dictionary(forKey: Self.correctedPartKey) as? [String: String])?[key]).flatMap(ExitAdvice.Part.init(rawValue:))
    }

    func setCorrectedPart(_ part: ExitAdvice.Part?, for key: String) {
        var all = defaults.dictionary(forKey: Self.correctedPartKey) as? [String: String] ?? [:]
        all[key] = part?.rawValue
        defaults.set(all, forKey: Self.correctedPartKey)
        NotificationCenter.default.post(name: Self.preferenceChanged, object: self)
    }
}

extension ExitAdvice {
    /// The advice for the trip's first change, for the route list ("board at the back for your change").
    static func firstChange(_ legs: [Leg], exits: StationExits = .shared) -> ExitAdvice? {
        for i in legs.indices where legs[i].isTransit {
            guard i + 1 < legs.count, legs[(i + 1)...].contains(where: \.isTransit) else { return nil }
            if let a = forRide(i, in: legs, exits: exits), a.forChange, a.part != nil { return a }
        }
        return nil
    }

    /// Advice for every ride of the trip, by leg index.
    static func all(_ legs: [Leg], exits: StationExits = .shared) -> [Int: ExitAdvice] {
        var out: [Int: ExitAdvice] = [:]
        for i in legs.indices { if let a = forRide(i, in: legs, exits: exits) { out[i] = a } }
        return out
    }

    /// Where the walk leaves the platform: its first stairs, escalator or lift. Without one, nothing:
    /// which way the walk heads mostly says where the destination lies, and that made nearly every
    /// hint "at the front" (review, Dec 2026). Then only a known exit door or the next train counts.
    static func leavesPlatform(_ route: WalkRoute) -> LatLon? {
        let levelKinds: Set<WalkManeuver.Kind> = [.stairsUp, .stairsDown, .stairs, .elevator, .levelUp, .levelDown]
        if let m = route.maneuvers.first(where: { levelKinds.contains($0.kind) }), m.along <= platformReach {
            return m.coordinate
        }
        return nil
    }

    /// Whether the walk's first stairs are not the platform's: it starts on another floor, or the stairs are beside the
    /// platform (BER RB24: the router starts above the platform and climbs a stair 54 m to its side).
    private static func misled(_ stairs: LatLon?, from floor: Double?, platforms: [PlatformOutline]) -> Bool {
        guard let stairs else { return false }
        return platforms.contains { p in
            if let floor, let level = p.level, floor != level { return true }
            return (p.aside(stairs) ?? 0) > maxStairsAside
        }
    }

    /// Whether the feed's stop point can stand for the middle of the train when the platform is not known: metro
    /// trains fill their platform, and the point lies near its middle. On a railway platform it is often at one
    /// end, more than 100 m from the middle (Heerenveen, Leeuwarden, Krems; Publit#289).
    static func stopIsTheMiddle(_ ride: Leg) -> Bool { ride.mode == "SUBWAY" }

    /// Whether the ride's advice needs its platform from OpenStreetMap (`StationPlatforms.load`).
    static func needsPlatform(_ index: Int, in legs: [Leg], exits: StationExits = .shared) -> Bool {
        guard let ride = legs[safe: index], applies(to: ride), !stopIsTheMiddle(ride), let next = legs[safe: index + 1] else { return false }
        if next.isTransit { return true }
        if legs[safe: index + 2]?.isTransit == true, !StationExits.leavesStation(legs, at: index + 1) { return true }
        let route = WalkRoute(leg: next, exits: exits)
        return leavesPlatform(route) != nil || route.exitDoor != nil
    }

    /// Where the next train stands: the middle of its platform. Empty when it is a railway platform nobody mapped.
    private static func middles(ofNext next: Leg, platforms: (Place) -> [PlatformOutline]) -> [LatLon] {
        let known = applies(to: next) ? platforms(next.from).compactMap(\.middle) : []
        if !known.isEmpty { return known }
        return applies(to: next) && !stopIsTheMiddle(next) ? [] : [next.from.coordinate]
    }

    /// The direction of travel where the train stops, from the last stretch of the ride's shape.
    static func heading(arriving ride: Leg) -> Double? {
        let path = ride.legGeometry.coordinates
        // Where the train stops on its shape, not the shape's last point: some shapes run on past the
        // stop and jump back to it, which turned front and back around (NS, Publit#289).
        let arrival = PathGeometry.firstPass(ride.to.coordinate, on: path) ?? PathGeometry.length(path)
        guard path.count >= 2, arrival > 20,
              let before = PathGeometry.point(at: max(0, arrival - 120), on: path),
              let end = PathGeometry.point(at: arrival, on: path),
              before.distance(to: end) > 10 else { return nil }
        return PathGeometry.bearing(before, end)
    }

    /// Which part of the train stops nearest `target`, measured along the direction of travel from the middle of
    /// the platform. Without a platform only a metro's stop point is good enough; otherwise nothing is said.
    static func part(arriving ride: Leg, towards target: LatLon, platforms: [PlatformOutline] = []) -> Part? {
        part(arriving: ride, towards: [target], platforms: platforms)
    }

    /// With several possible targets or platforms (no track in the data) only what holds for all of them.
    static func part(arriving ride: Leg, towards targets: [LatLon], platforms: [PlatformOutline]) -> Part? {
        guard !targets.isEmpty, let heading = heading(arriving: ride) else { return nil }
        let stop = ride.to.coordinate
        let spans = platforms.compactMap { $0.span(from: stop, heading: heading) }
        guard !spans.isEmpty || stopIsTheMiddle(ride) else { return nil }
        let parts: [Part?] = targets.flatMap { target -> [Part?] in
            let d = stop.distance(to: target)
            guard d <= maxReach else { return [nil] }
            let ahead = PathGeometry.ahead(of: stop, heading: heading, to: target)
            // Right where the train stops: nothing worth saying.
            if spans.isEmpty { return [d >= middleBand ? partFromStop(ahead) : nil] }
            return spans.map { partOnPlatform(ahead - $0.middle, half: $0.half) }
        }
        guard let first = parts.first, parts.allSatisfy({ $0 == first }) else { return nil }
        return first
    }

    private static func partFromStop(_ ahead: Double) -> Part? {
        if ahead >= endBand { return .front }
        if ahead <= -endBand { return .back }
        return abs(ahead) <= middleBand ? .middle : nil
    }

    private static func partOnPlatform(_ ahead: Double, half: Double) -> Part? {
        if abs(ahead) <= max(middleBand, half * middleShare) { return .middle }
        guard abs(ahead) >= max(endBand, half * endShare) else { return nil }
        return ahead > 0 ? .front : .back
    }
}

/// A platform a train may stop at: the ends of its sections ("2A" and "2B" are track 2).
struct PlatformOutline: Equatable, Sendable {
    let ends: [LatLon]
    /// Its floor in OpenStreetMap, where mapped.
    var level: Double? = nil
    /// Shorter is a mapping fragment, longer two platforms with the same sign.
    static let lengths = 40.0...500.0

    /// The two ends furthest apart.
    private var tips: (LatLon, LatLon)? {
        PathGeometry.farthest(ends).flatMap { Self.lengths.contains($0.distance(to: $1)) ? ($0, $1) : nil }
    }

    var middle: LatLon? {
        tips.map { LatLon(lat: ($0.lat + $1.lat) / 2, lon: ($0.lon + $1.lon) / 2) }
    }

    /// Metres from its line (run on past both ends) to `p`.
    func aside(_ p: LatLon) -> Double? {
        tips.map { a, b in
            a.distance(to: p) * abs(sin(PathGeometry.turn(from: PathGeometry.bearing(a, b), to: PathGeometry.bearing(a, p)) * .pi / 180))
        }
    }

    /// Its middle and half its length in metres along the direction of travel, seen from the stop point;
    /// nil when it lies across that direction.
    func span(from stop: LatLon, heading: Double) -> (middle: Double, half: Double)? {
        guard let (a, b) = tips else { return nil }
        let turn = abs(PathGeometry.turn(from: heading, to: PathGeometry.bearing(a, b)))
        guard min(turn, 180 - turn) <= ExitAdvice.maxPlatformTurn else { return nil }
        let x = PathGeometry.ahead(of: stop, heading: heading, to: a), y = PathGeometry.ahead(of: stop, heading: heading, to: b)
        return ((x + y) / 2, abs(x - y) / 2)
    }
}

extension PathGeometry {
    /// Metres from `p` to `target` along `heading` (behind: negative).
    static func ahead(of p: LatLon, heading: Double, to target: LatLon) -> Double {
        p.distance(to: target) * cos(turn(from: heading, to: bearing(p, target)) * .pi / 180)
    }

    /// The two points furthest apart.
    static func farthest(_ points: [LatLon]) -> (LatLon, LatLon)? {
        var best: (a: LatLon, b: LatLon, d: Double)?
        for (i, a) in points.enumerated() {
            for b in points[(i + 1)...] where a.distance(to: b) > best?.d ?? 0 { best = (a, b, a.distance(to: b)) }
        }
        return best.map { ($0.a, $0.b) }
    }
}

extension Itinerary {
    /// The trip with each ride's advice worked out (for the watch, which gets no walking directions).
    func withExitAdvice(exits: StationExits = .shared) -> Itinerary {
        var it = self
        for i in legs.indices where ExitAdvice.applies(to: legs[i]) {
            // Empty: worked out, nothing to say (the watch does not try again without directions).
            it.legs[i].exitAdvice = ExitAdvice.forRide(i, in: legs, exits: exits) ?? ExitAdvice(part: nil)
        }
        return it
    }
}

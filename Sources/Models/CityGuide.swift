import Foundation

// Helpers for finding the way in a city during a started trip: platform changes, compass
// directions, station exits, changes between vehicles, what to announce, and a new connection.

/// A live platform that differs from the timetable.
struct PlatformChange: Equatable, Sendable {
    let scheduled: String
    let now: String
}

extension Place {
    /// The live platform when it is not the planned one ("5" instead of "3").
    var platformChange: PlatformChange? {
        guard let now = TransitLabels.clean(track), let planned = TransitLabels.clean(scheduledTrack),
              TransitLabels.identity(now) != TransitLabels.identity(planned) else { return nil }
        return PlatformChange(scheduled: planned, now: now)
    }
}

/// Eight compass points for "Head north-east" and "Exit on the west side".
enum Compass {
    enum Point: Int, CaseIterable, Sendable { case north, northEast, east, southEast, south, southWest, west, northWest }

    static func normalized(_ degrees: Double) -> Double {
        let d = degrees.truncatingRemainder(dividingBy: 360)
        return d < 0 ? d + 360 : d
    }

    static func point(_ bearing: Double) -> Point {
        Point(rawValue: Int((normalized(bearing) + 22.5) / 45) % 8) ?? .north
    }

    /// Where a bearing lies from where the phone points: −180…180, negative to the left.
    static func relative(_ bearing: Double, heading: Double) -> Double {
        let d = normalized(bearing - heading)
        return d > 180 ? d - 360 : d
    }

    static func head(_ p: Point) -> String {
        switch p {
        case .north: return L10n.t("Head north")
        case .northEast: return L10n.t("Head north-east")
        case .east: return L10n.t("Head east")
        case .southEast: return L10n.t("Head south-east")
        case .south: return L10n.t("Head south")
        case .southWest: return L10n.t("Head south-west")
        case .west: return L10n.t("Head west")
        case .northWest: return L10n.t("Head north-west")
        }
    }

    static func exit(_ p: Point) -> String {
        switch p {
        case .north: return L10n.t("Exit on the north side")
        case .northEast: return L10n.t("Exit on the north-east side")
        case .east: return L10n.t("Exit on the east side")
        case .southEast: return L10n.t("Exit on the south-east side")
        case .south: return L10n.t("Exit on the south side")
        case .southWest: return L10n.t("Exit on the south-west side")
        case .west: return L10n.t("Exit on the west side")
        case .northWest: return L10n.t("Exit on the north-west side")
        }
    }
}

extension WalkRoute {
    /// The way to go at a point of the walk: along the path for the next 20 m.
    func bearing(at along: Double) -> Double? {
        let a = max(0, min(along, length))
        guard let p = PathGeometry.point(at: a, on: path),
              let q = PathGeometry.point(at: min(a + 20, length), on: path), p != q else { return nil }
        return PathGeometry.bearing(p, q)
    }

    /// The instruction that brings you up to the street, when the walk starts underground.
    var exitIndex: Int? { maneuvers.firstIndex { $0.exitTowards != nil || $0.exitSide != nil || $0.exitRef != nil || $0.exitPoint != nil } }
    /// The station door this walk goes out by and its sign ("B2", "Nord"), for the map.
    var exitDoor: (point: LatLon, label: String?)? {
        maneuvers.first { $0.exitPoint != nil }.flatMap { m in m.exitPoint.map { ($0, m.exitRef) } }
    }
}

/// The change from one vehicle to the next: platforms, levels, walk and time to spare.
struct TransferInfo: Equatable, Sendable {
    let fromLine: String
    let toLine: String
    let fromService: String?
    let toService: String?
    let fromDirection: String?
    let toDirection: String?
    let arrivalStop: Place
    let departureStop: Place
    let arrivalTime: Date
    let departureTime: Date
    let arrivalIsLive: Bool
    let departureIsLive: Bool
    let isCancelled: Bool
    let fromTrack: String?
    let toTrack: String?
    let fromLevel: Double?
    let toLevel: Double?
    let walkSeconds: Int
    let spareSeconds: Int
    /// Kinds of the two rides, for the platform's word ("Gleis" or "Steig", `PlatformWord`).
    var fromMode: String? = nil
    var toMode: String? = nil

    /// The change before the transit leg at `legIndex`; nil when no vehicle comes before it.
    init?(before legIndex: Int, in it: Itinerary) {
        guard it.legs.indices.contains(legIndex), it.legs[legIndex].isTransit,
              let p = it.legs[..<legIndex].lastIndex(where: \.isTransit) else { return nil }
        let arriving = it.legs[p], departing = it.legs[legIndex]
        let walks = it.legs[(p + 1)..<legIndex].filter { !$0.isTransit }
        fromLine = arriving.lineName
        toLine = departing.lineName
        fromMode = arriving.mode
        toMode = departing.mode
        fromService = arriving.serviceDetail
        toService = departing.serviceDetail
        fromDirection = arriving.shownDirection
        toDirection = departing.shownDirection
        arrivalStop = arriving.to
        departureStop = departing.from
        arrivalTime = arriving.endTime
        departureTime = departing.startTime
        arrivalIsLive = Self.isLive(reason: arriving.to.arrivalTimestampReason, leg: arriving)
        departureIsLive = Self.isLive(reason: departing.from.departureTimestampReason, leg: departing)
        isCancelled = arriving.cancelled == true || departing.cancelled == true
            || arriving.to.cancelled == true || departing.from.cancelled == true
        fromTrack = TransitLabels.clean(arriving.to.track)
        toTrack = TransitLabels.clean(departing.from.track)
        fromLevel = walks.first?.steps?.first?.fromLevel
        toLevel = walks.last?.steps?.last?.toLevel
        walkSeconds = walks.reduce(0) { $0 + $1.duration }
        spareSeconds = Int(departing.startTime.timeIntervalSince(arriving.endTime)) - walkSeconds
    }

    /// Respect per-event provenance when supplied. Direct live overlays supersede MOTIS's
    /// original reasons; older saved trips fall back to their existing leg-level flag.
    private static func isLive(reason: String?, leg: Leg) -> Bool {
        if leg.realTime && leg.liveSource != nil { return true }
        guard let reason else { return leg.realTime }
        return ["OBSERVED", "PROPAGATED", "PREDICTED"].contains(reason)
    }

    /// "From platform 1 to platform 7"; nil when neither is known.
    var platforms: String? {
        switch (fromTrack, toTrack) {
        case let (a?, b?) where !changesStation && TransitLabels.identity(a) == TransitLabels.identity(b):
            return PlatformWord.f("Same platform %@", b, mode: toMode)
        // From a bus bay to a train's track: two words in German, so only swapped when both rides are of one kind.
        case let (a?, b?):
            return PlatformWord.f("From platform %@ to platform %@", a, b,
                                    mode: PlatformWord.isRail(fromMode) == PlatformWord.isRail(toMode) ? toMode : nil)
        case let (nil, b?): return PlatformWord.f("To platform %@", b, mode: toMode)
        case let (a?, nil): return L10n.transfer("From platform %@", a)
        default: return nil
        }
    }

    /// Station identity, not platform identity: two platforms at one station are not a station change.
    var changesStation: Bool {
        if arrivalStop.stationId == departureStop.stationId { return false }
        let sameName = TransitLabels.identity(arrivalStop.name) == TransitLabels.identity(departureStop.name)
        return !sameName || arrivalStop.coordinate.distance(to: departureStop.coordinate) > 500
    }

    /// Total scheduled/live time between vehicles, before deducting the connecting walk.
    var connectionSeconds: Int { Int(departureTime.timeIntervalSince(arrivalTime)) }
    var isMissed: Bool { spareSeconds < 0 }

    /// "level −2 → level −1" when the change goes up or down.
    var levels: String? {
        guard let a = fromLevel, let b = toLevel, a != b else { return nil }
        return "\(WalkManeuver.levelName(a)) → \(WalkManeuver.levelName(b))"
    }

    var isTight: Bool { spareSeconds < 120 }
}

/// Something worth saying (and a short vibration) during a started trip. The key makes sure
/// each one comes once.
struct GuideCue: Equatable, Sendable {
    enum Kind: Sendable { case stage, turn, getOff, platform, delay }
    let kind: Kind
    let key: String
    let text: String
}

/// Who says a new cue of the live trip (#300). With VoiceOver on it is VoiceOver, also while spoken
/// directions are off: a cue that is only shown and felt does not reach someone who cannot see the
/// screen. Never both voices at once.
enum GuideCueSpeaker: Equatable, Sendable {
    case voiceOver, guideVoice, nobody

    static func choose(voiceOverRunning: Bool, spokenDirections: Bool) -> GuideCueSpeaker {
        if voiceOverRunning { return .voiceOver }
        return spokenDirections ? .guideVoice : .nobody
    }
}

enum GuideCues {
    /// A turn is announced this far ahead.
    static let turnAhead = 30.0
    /// A ride ahead this late (minutes) is said with the stage (#300); every new minute count is said again.
    static let delayWorthSaying = 2

    /// "U6 is 5 min late." in front of the stage's own words, for the ride waited or walked to (#300).
    private static func withDelay(_ cue: GuideCue, ride i: Int?, _ it: Itinerary, at now: Date) -> GuideCue {
        guard let i, it.legs[i].isTransit, it.legs[i].startTime > now, it.legs[i].cancelled != true else { return cue }
        let late = it.legs[i].delayMinutes
        guard late >= delayWorthSaying else { return cue }
        return GuideCue(kind: .delay, key: "\(cue.key)|late\(late)",
                        text: L10n.f("%@ is %lld min late.", it.legs[i].lineName, late) + " " + cue.text)
    }

    /// The transit leg whose platform matters now: the one waited for, or the next one.
    static func platformLeg(_ step: GuideStep, _ it: Itinerary) -> Int? {
        if step.kind == .wait { return step.legIndex }
        guard step.kind != .arrive, step.legIndex + 1 < it.legs.count else { return nil }
        return it.legs[(step.legIndex + 1)...].firstIndex(where: \.isTransit)
    }

    /// The most important thing to say now. A platform change goes first, then the next turn
    /// or "get off at the next stop", then the stage itself.
    static func current(_ step: GuideStep, _ it: Itinerary, at now: Date,
                        walk: WalkRoute?, position: WalkRoute.Position?, progress: TripProgress?) -> GuideCue? {
        guard it.legs.indices.contains(step.legIndex) else { return nil }
        let leg = it.legs[step.legIndex]
        if let i = platformLeg(step, it), it.legs[i].startTime > now, let change = it.legs[i].from.platformChange {
            return GuideCue(kind: .platform, key: "pl|\(i)|\(change.now)",
                            text: PlatformWord.f("Platform change: %@ now leaves from platform %@.", it.legs[i].lineName, change.now,
                                                   mode: it.legs[i].mode))
        }
        switch step.kind {
        case .walk:
            if let walk, let position, let toNext = position.toNext, toNext <= turnAhead,
               let next = walk.maneuvers[safe: position.index + 1], next.kind != .arrive {
                let target = it.legs[(step.legIndex + 1)...].first(where: \.isTransit)?.from.name ?? leg.to.name
                return GuideCue(kind: .turn, key: "turn|\(step.legIndex)|\(position.index + 1)",
                                text: [next.instruction(destination: target), next.exitNote].compactMap { $0 }.joined(separator: ". "))
            }
            let target = it.legs[(step.legIndex + 1)...].first(where: \.isTransit)?.from.name ?? leg.to.name
            return withDelay(GuideCue(kind: .stage, key: "stage|\(step.id)", text: leg.goTo(target)),
                             ride: platformLeg(step, it), it, at: now)
        case .wait:
            let line = leg.lineName
            let text: String
            switch (leg.shownDirection, TransitLabels.clean(leg.from.track)) {
            case let (d?, t?): text = PlatformWord.f("Take %@ towards %@ from platform %@", line, d, t, mode: leg.mode)
            case let (d?, nil): text = L10n.f("Take %@ towards %@", line, d)
            default: text = L10n.f("Take %@", line)
            }
            return withDelay(GuideCue(kind: .stage, key: "stage|\(step.id)", text: text), ride: step.legIndex, it, at: now)
        case .ride:
            if let progress, TripGuide.stopsLeft(progress, count: leg.allStops.count) == 1 {
                return GuideCue(kind: .getOff, key: "getoff|\(step.legIndex)", text: L10n.f("Next stop: %@. Get off there.", leg.to.name))
            }
            // At the stop to get off (#300): "get off now", once.
            if case .atStop(let i)? = progress, i == leg.allStops.count - 1 {
                return GuideCue(kind: .getOff, key: "getoffnow|\(step.legIndex)", text: L10n.f("Get off here: %@", leg.to.name))
            }
            return GuideCue(kind: .stage, key: "stage|\(step.id)", text: L10n.f("Get off at %@", leg.to.name))
        case .arrive:
            return now >= it.endTime ? GuideCue(kind: .stage, key: "stage|\(step.id)", text: L10n.t("You have arrived")) : nil
        }
    }
}

/// What changed in a live refresh that is worth a notification during a trip.
enum TripChanges {
    enum Change: Equatable, Sendable {
        case platform(legIndex: Int, line: String, change: PlatformChange)
        case cancelled(legIndex: Int, line: String, stop: String)
    }

    static func between(_ old: Itinerary, _ new: Itinerary, now: Date = .now) -> [Change] {
        guard old.legs.count == new.legs.count else { return [] }
        var out: [Change] = []
        for (i, (a, b)) in zip(old.legs, new.legs).enumerated() where b.isTransit && b.startTime > now {
            if b.cancelled == true, a.cancelled != true {
                out.append(.cancelled(legIndex: i, line: b.lineName, stop: b.from.name))
            } else if let change = b.from.platformChange,
                      TransitLabels.clean(a.from.track).map(TransitLabels.identity) != TransitLabels.identity(change.now) {
                out.append(.platform(legIndex: i, line: b.lineName, change: change))
            }
        }
        return out
    }
}

/// A new connection from where you are when the trip went wrong.
enum TripAlternative {
    /// Offer one: off the path, missed the vehicle, or a ride ahead does not run.
    static func needed(_ check: TripGuide.Check, _ it: Itinerary, at now: Date) -> Bool {
        check != .fine || it.legs.contains { $0.isTransit && $0.cancelled == true && $0.startTime > now.addingTimeInterval(-60) }
    }

    /// The one that arrives first among those you can still catch.
    static func pick(_ options: [Itinerary], at now: Date) -> Itinerary? {
        choices(options, at: now).first
    }

    /// Those you can still catch, the earliest arrival first, each route once.
    static func choices(_ options: [Itinerary], at now: Date, limit: Int = 5) -> [Itinerary] {
        Array(options.uniqueRoutes
            .filter { !$0.isCancelled && ($0.firstTransitLeg?.startTime ?? $0.startTime) > now.addingTimeInterval(30) }
            .sorted { $0.endTime < $1.endTime }
            .prefix(limit))
    }

    /// How far back "Earlier connections" looks (#486): long enough for the run before the planned one.
    static let earlierLookBack: TimeInterval = 20 * 60

    /// Searched from this long before now when asked for earlier connections (#486).
    static func earlierSearchTime(at now: Date) -> Date { now.addingTimeInterval(-earlierLookBack) }

    /// Connections whose first ride left in the last minutes or leaves now (#486): you may already sit in an
    /// earlier vehicle than planned, which the search for those you can still catch leaves out. The most recent
    /// departure first, each route once.
    static func earlierChoices(_ options: [Itinerary], at now: Date, limit: Int = 5) -> [Itinerary] {
        let from = earlierSearchTime(at: now), until = now.addingTimeInterval(30)
        func leaves(_ it: Itinerary) -> Date { it.firstTransitLeg?.startTime ?? it.startTime }
        return Array(options.uniqueRoutes
            .filter { !$0.isCancelled && $0.firstTransitLeg != nil && leaves($0) >= from && leaves($0) <= until }
            .sorted { leaves($0) > leaves($1) }
            .prefix(limit))
    }

    /// A better stop is only worth a word when it gets you there at least this much earlier.
    static let fasterMustSave: TimeInterval = 3 * 60
    /// In the last minutes before the vehicle leaves nobody turns round for another stop.
    static let fasterNeedsSlack: TimeInterval = 3 * 60

    /// Nothing is wrong and you are walking to a ride: worth one look whether another stop, or an
    /// earlier vehicle, gets you there sooner from where you are (#110). Not on the walk at the end,
    /// and not before the walk is due: a trip planned for later is not slow because one could leave now.
    static func worthLooking(_ step: GuideStep, _ it: Itinerary, at now: Date) -> Bool {
        guard step.kind == .walk, let walk = it.legs[safe: step.legIndex], now >= walk.startTime.addingTimeInterval(-60),
              let next = it.legs[safe: step.legIndex + 1], next.isTransit, next.cancelled != true else { return false }
        return next.startTime.timeIntervalSince(now) >= fasterNeedsSlack
    }

    /// Routes from where you are that you can still catch and that arrive clearly earlier than the
    /// trip as it stands, the earliest first. The same vehicles as the trip ahead are not another way,
    /// even when a fresher live time makes them look a few minutes earlier.
    static func faster(_ options: [Itinerary], than trip: Itinerary, at now: Date, limit: Int = 3) -> [Itinerary] {
        let ahead = rides(trip.legs.filter { $0.endTime > now })
        return Array(choices(options, at: now, limit: .max)
            .filter { trip.endTime.timeIntervalSince($0.endTime) >= fasterMustSave && rides($0.legs) != ahead }
            .prefix(limit))
    }

    /// The vehicles of these legs, in order (the run, or line, direction and scheduled departure).
    private static func rides(_ legs: [Leg]) -> [String] {
        legs.filter(\.isTransit).map { leg in
            leg.tripId ?? "\(leg.routeShortName ?? "")>\(leg.headsign ?? "")~\(Int64(leg.scheduledStartTime.timeIntervalSince1970))"
        }
    }

    /// Minutes a new route arrives after (+) or before (−) the trip as it stands.
    static func minutesLater(_ option: Itinerary, than trip: Itinerary) -> Int {
        Int((option.endTime.timeIntervalSince(trip.endTime) / 60).rounded())
    }

    /// "Arrives 8 min later than planned", for comparing a new route with the old one.
    static func comparison(_ option: Itinerary, than trip: Itinerary) -> String {
        let d = minutesLater(option, than: trip)
        if d > 0 { return L10n.f("%lld min later than your trip", d) }
        if d < 0 { return L10n.f("%lld min earlier than your trip", -d) }
        return L10n.t("Arrives as your trip would")
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// What the phone's motion sensors say about the vehicle right now (#237). Underground there is no
/// GPS, but the phone still feels the train: it stands at a platform, then moves, then stands again.
enum MotionState: String, Equatable, Sendable {
    case stationary, moving, unknown
}

/// One reading of the motion sensors, a few seconds apart.
struct MotionSample: Equatable, Sendable {
    let time: Date
    let state: MotionState
}

/// Turns raw sensor values into a `MotionState`. Pure, so the thresholds are tested.
enum MotionClassifier {
    /// Shaking (root mean square of the user acceleration, in g) above this is a moving vehicle.
    /// A train or bus under way shakes the phone at 0.03 to 0.15 g; standing at a platform with the
    /// engine on stays under 0.015 g.
    static let movingVibration = 0.025
    /// Below this the vehicle stands (the gap in between says nothing).
    static let stillVibration = 0.012

    /// - Parameters:
    ///   - automotive: the motion coprocessor's activity says "in a vehicle" (nil without permission).
    ///   - stationary: the activity says "not moving" (nil without permission).
    ///   - vibration: root mean square of the user acceleration over a short window, in g.
    static func state(automotive: Bool?, stationary: Bool?, vibration: Double?) -> MotionState {
        // The coprocessor decides when it is sure; its "stationary" is reliable, "automotive" in trains less so.
        if stationary == true, (vibration ?? 0) < movingVibration { return .stationary }
        if let vibration {
            if vibration >= movingVibration { return .moving }
            if vibration <= stillVibration { return .stationary }
        }
        if automotive == true { return .moving }
        return .unknown
    }

    /// Root mean square of acceleration magnitudes (g): how much the phone shakes.
    static func vibration(_ magnitudes: [Double]) -> Double? {
        guard !magnitudes.isEmpty else { return nil }
        return (magnitudes.reduce(0) { $0 + $1 * $1 } / Double(magnitudes.count)).squareRoot()
    }
}

/// Stop-and-go: where the vehicle stood still after a run, i.e. where it most likely stopped at a stop.
enum StopAndGo {
    /// A run must last this long to count (a jolt in the tunnel is no run between two stops).
    static let minRun: TimeInterval = 25
    /// Standing this long after a run is a stop (shorter: a slowdown, a signal for a moment).
    static let minDwell: TimeInterval = 8

    struct Dwell: Equatable, Sendable {
        let start: Date
        /// Nil while the vehicle still stands there.
        let end: Date?
    }

    /// The stops made, in order. Samples may come in any order; unknown ones are left out.
    static func dwells(_ samples: [MotionSample], now: Date? = nil) -> [Dwell] {
        let known = samples.filter { $0.state != .unknown }.sorted { $0.time < $1.time }
        // Runs of the same state: (state, first time, last time).
        var runs: [(state: MotionState, start: Date, end: Date)] = []
        for s in known {
            if let last = runs.last, last.state == s.state {
                runs[runs.count - 1].end = s.time
            } else {
                // A run lasts until the next one starts.
                if !runs.isEmpty { runs[runs.count - 1].end = s.time }
                runs.append((s.state, s.time, s.time))
            }
        }
        if let end = now, !runs.isEmpty, end > runs[runs.count - 1].end { runs[runs.count - 1].end = end }
        var out: [Dwell] = []
        var movedEnough = false
        for (k, run) in runs.enumerated() {
            let length = run.end.timeIntervalSince(run.start)
            switch run.state {
            case .moving:
                if length >= minRun { movedEnough = true }
            case .stationary:
                guard movedEnough, length >= minDwell else { continue }
                out.append(Dwell(start: run.start, end: k == runs.count - 1 ? nil : run.end))
                movedEnough = false
            case .unknown:
                continue
            }
        }
        return out
    }
}

/// The best known position of a ride when GPS may be missing (#237): the phone's own fix when there
/// is one, else the stops counted with the motion sensors since the last fix, kept close to the
/// (live) timetable, else the timetable alone. It always says which of these it is, so the screen
/// can tell an estimate from a confirmed position.
enum RideEstimate {
    enum Basis: String, Equatable, Sendable {
        /// From your location (laid onto the line): confirmed.
        case gps
        /// Stops counted with the motion sensors since the last fix: estimated.
        case motion
        /// From your last location on the line, carried on with the (live) timetable: your vehicle runs
        /// ahead of (or behind) the times by as much as it did there. Estimated.
        case lastFix
        /// From the live stop times: estimated.
        case liveTimes
        /// From the timetable: estimated.
        case timetable

        var isConfirmed: Bool { self == .gps }
    }

    struct Result: Equatable, Sendable {
        let progress: TripProgress
        let basis: Basis
        var isConfirmed: Bool { basis.isConfirmed }
    }

    /// The last place the phone knew for sure: the stop it was at (or had just left) and when.
    struct Anchor: Equatable, Sendable {
        let stopIndex: Int
        let time: Date
        /// True when the fix was right at the stop (the vehicle stood there).
        let atStop: Bool
        /// Seconds the vehicle was ahead of the (live) times there (behind: negative). An earlier
        /// U-Bahn, or one running early without live times: the timetable alone puts it too far back.
        var lead: TimeInterval = 0

        /// The anchor of a confirmed (GPS) position.
        static func from(_ progress: TripProgress, at time: Date, count: Int) -> Anchor? {
            switch progress {
            case .atStop(let i): return Anchor(stopIndex: i, time: time, atStop: true)
            case .between(let i, _): return Anchor(stopIndex: i, time: time, atStop: false)
            case .notStarted: return Anchor(stopIndex: 0, time: time, atStop: true)
            case .finished: return count > 0 ? Anchor(stopIndex: count - 1, time: time, atStop: true) : nil
            }
        }

        /// The same, with how far ahead of the stop times the vehicle was there.
        static func from(_ progress: TripProgress, at time: Date, stops: [Place]) -> Anchor? {
            guard var a = from(progress, at: time, count: stops.count) else { return nil }
            a.lead = RideEstimate.lead(progress, at: time, stops: stops)
            return a
        }
    }

    /// The lead of an anchor is used this long after it (later, another run may be under way).
    static let leadFor: TimeInterval = 20 * 60
    /// Leads up to this count (more is another run: `RunSwitch`); smaller than `minLead` is on time.
    static let maxLead: TimeInterval = 6 * 60
    static let minLead: TimeInterval = 30

    /// Seconds the vehicle is ahead of the stop times, seen at `progress` at `time`. Waiting at the
    /// first stop before the departure is not being ahead.
    static func lead(_ progress: TripProgress, at time: Date, stops: [Place]) -> TimeInterval {
        func dep(_ i: Int) -> Date? { stops[safe: i].flatMap { $0.departure ?? $0.arrival } }
        func arr(_ i: Int) -> Date? { stops[safe: i].flatMap { $0.arrival ?? $0.departure } }
        switch progress {
        case .atStop(let i):
            guard let a = arr(i), let d = dep(i) else { return 0 }
            if time > d { return d.timeIntervalSince(time) }
            if i > 0, time < a { return a.timeIntervalSince(time) }
            return 0
        case .between(let i, let f):
            guard let d = dep(i), let a = arr(i + 1) else { return 0 }
            return d.addingTimeInterval(f * a.timeIntervalSince(d)).timeIntervalSince(time)
        case .notStarted, .finished:
            return 0
        }
    }

    /// The lead to go on from at `now`: none when small, old or too large to be the same run.
    static func usableLead(_ anchor: Anchor?, now: Date) -> TimeInterval {
        guard let anchor, now.timeIntervalSince(anchor.time) <= leadFor,
              abs(anchor.lead) >= minLead, abs(anchor.lead) <= maxLead else { return 0 }
        return anchor.lead
    }

    /// A fix older than this no longer says where you are (a tunnel, an underground line).
    static let gpsTimeout: TimeInterval = 45
    /// Counted stops may differ from the timetable by this many; more, and the count is off
    /// (a stop skipped, a long stand at a signal), so the timetable wins.
    static let maxDrift = 2.0
    /// Motion readings older than this do not tell what the vehicle does now.
    static let staleMotion: TimeInterval = 90

    static func estimate(stops: [Place], now: Date, realTime: Bool, gps: TripProgress?,
                         anchor: Anchor?, samples: [MotionSample]) -> Result {
        if let gps { return Result(progress: gps, basis: .gps) }
        // Ahead of (or behind) the times at the last fix: the times carried on from there.
        let lead = usableLead(anchor, now: now)
        let byTime = TripProgress.at(now.addingTimeInterval(lead), stops: stops)
        let timeResult = Result(progress: byTime, basis: lead != 0 ? .lastFix : realTime ? .liveTimes : .timetable)
        guard stops.count >= 2, let anchor, anchor.time <= now,
              let counted = counted(stops: stops, now: now, anchor: anchor, samples: samples) else { return timeResult }
        // Arrived by the clock and the count agrees it is near the end: the timetable says so too.
        if case .finished = byTime, counted.stopValue(count: stops.count) >= Double(stops.count - 2) {
            return Result(progress: .atStop(index: stops.count - 1), basis: .motion)
        }
        let drift = abs(counted.stopValue(count: stops.count) - byTime.stopValue(count: stops.count))
        guard drift <= maxDrift else { return timeResult }
        return Result(progress: counted, basis: .motion)
    }

    /// The position by counting stops since the anchor; nil without fresh motion readings.
    static func counted(stops: [Place], now: Date, anchor: Anchor, samples: [MotionSample]) -> TripProgress? {
        let recent = samples.filter { $0.time >= anchor.time && $0.time <= now }
        guard let latest = recent.filter({ $0.state != .unknown }).max(by: { $0.time < $1.time }),
              now.timeIntervalSince(latest.time) <= staleMotion else { return nil }
        // A stop counts only after a run, so standing at the anchor stop when the fix came is not a new one.
        let dwells = StopAndGo.dwells(recent, now: now)
        let last = stops.count - 1
        let index = min(anchor.stopIndex + dwells.count, last)
        if index == last { return .atStop(index: last) }
        if latest.state == .stationary, let dwell = dwells.last, dwell.end == nil { return .atStop(index: index) }
        if latest.state == .stationary, dwells.isEmpty, anchor.atStop { return .atStop(index: index) }
        // Under way to the next stop: how far by the time since leaving, against the timetable's run time.
        let left = dwells.last?.end ?? anchor.time
        let run = runTime(stops, from: index)
        let fraction = run > 0 ? min(0.95, max(0, now.timeIntervalSince(left) / run)) : 0.5
        return .between(index: index, fraction: fraction)
    }

    /// Seconds from stop `i` to stop `i + 1` by the (live) timetable.
    static func runTime(_ stops: [Place], from i: Int) -> TimeInterval {
        guard i + 1 < stops.count, let d = stops[i].departure ?? stops[i].arrival,
              let a = stops[i + 1].arrival ?? stops[i + 1].departure else { return 0 }
        return max(0, a.timeIntervalSince(d))
    }

    /// Whether a fix is still recent enough to count as "where you are".
    static func gpsIsFresh(lastFix: Date?, now: Date) -> Bool {
        guard let lastFix else { return false }
        return now.timeIntervalSince(lastFix) <= gpsTimeout
    }
}

extension RideEstimate.Basis {
    /// Said under the ride's progress: where the position comes from.
    var label: String {
        switch self {
        case .gps: return L10n.t("Position from your location.")
        case .motion: return L10n.t("Estimated: no GPS here. Stops counted with the motion sensors and the timetable.")
        case .lastFix: return L10n.t("Estimated from your last location and the stop times.")
        case .liveTimes: return L10n.t("Position estimated from live stop times.")
        case .timetable: return L10n.t("Position estimated from the timetable.")
        }
    }

    var symbol: String {
        switch self {
        case .gps: return "location.fill"
        case .motion: return "waveform.path"
        case .lastFix: return "location"
        case .liveTimes: return "dot.radiowaves.left.and.right"
        case .timetable: return "calendar"
        }
    }

    /// The short mark next to the next stop: "Confirmed" or "Estimated".
    var mark: String { isConfirmed ? L10n.t("Confirmed") : L10n.t("Estimated") }
}

extension GetOffWatch {
    /// The get-off alert from an estimated position (no GPS, #237). Same milestones as with GPS; for
    /// "shortly before the stop" there is no distance, so it comes once the vehicle has left the stop
    /// before yours and is past half of the last run.
    static func isDueEstimated(_ alert: GetOffAlert, progress: TripProgress, stopCount: Int) -> Bool {
        guard alert.usesLocation, stopCount >= 2 else { return false }
        if alert == .approaching {
            let exit = stopCount - 1
            switch progress {
            case .atStop(let i): return i == exit
            case .between(let i, let f): return i == exit - 1 && f >= 0.5
            case .notStarted, .finished: return false
            }
        }
        return isDue(alert, progress: progress, stopCount: stopCount, metresToExit: nil)
    }
}

// Here, not next to `VehiclePositionSource`: that file is shared with targets without `RideEstimate`.
extension VehiclePositionSource {
    /// Riding at least this fast (m/s): you are in a vehicle, not waiting on the platform.
    static let ridingSpeed: Double = 3

    /// Your place on this run when you are riding it (02.12.2026): your fix lies on its line, you
    /// move faster than walking, and the times are within three stops of it. Waiting at a stop is
    /// not riding; nil then, and the times decide.
    static func riding(_ here: LatLon?, speed: Double?, stops: [Place], path: [LatLon], at now: Date) -> TripProgress? {
        guard let here, let speed, speed >= ridingSpeed, stops.count >= 2,
              let first = stops.first.flatMap({ $0.departure ?? $0.arrival }),
              let last = stops.last.flatMap({ $0.arrival ?? $0.departure }),
              now >= first.addingTimeInterval(-60), now <= last.addingTimeInterval(10 * 60),
              let gps = TripProgress.located(here, stops: stops, path: path) else { return nil }
        let byTime = TripProgress.at(now, stops: stops)
        guard abs(gps.stopValue(count: stops.count) - byTime.stopValue(count: stops.count)) <= 3 else { return nil }
        return gps
    }

    /// Where the vehicle is: your place while riding it, else the times, moved on by how far ahead
    /// (or behind) it was at your last fix on it.
    static func estimate(riding: TripProgress?, anchor: RideEstimate.Anchor?, stops: [Place], realTime: Bool,
                         at now: Date) -> (progress: TripProgress, source: VehiclePositionSource) {
        if let riding { return (riding, .yourLocation) }
        let lead = RideEstimate.usableLead(anchor, now: now)
        let progress = TripProgress.at(now.addingTimeInterval(lead), stops: stops)
        let source = of(progress, realTime: realTime)
        return (progress, lead != 0 && source != .unavailable ? .lastFix : source)
    }
}

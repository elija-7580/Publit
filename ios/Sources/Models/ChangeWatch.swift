import Foundation

/// Watches the changes of a started or remembered trip and decides when to warn (notification in
/// `ChangeRiskNotifier`). Recomputed on the device whenever live data or the user's position moves;
/// no server push. Warns when a change is missed, cancelled or tight, once per change, and again only
/// when it got worse by state or 2 or more minutes less are left. None for through-runs.
enum ChangeWatch {
    static let enabledKey = "smartChangeAlerts"
    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    /// A second warning for the same change only when this many minutes less are left.
    static let lessMinutes = 2.0
    private static let warnedKey = "changeWatchWarnedFacts"

    /// The state and the minutes left at the last warning of a change.
    struct Warned: Codable, Equatable, Sendable {
        let state: SmartRouting.ChangeState
        let spareMinutes: Double
    }

    static func key(_ c: SmartRouting.Change) -> String {
        // Time first: sorting the keys sorts by time (old ones are dropped first).
        "\(Int64(c.outgoing.scheduledStartTime.timeIntervalSince1970))|\(c.incoming.to.stationId)|\(c.outgoing.tripId ?? c.outgoing.lineName)"
    }

    /// How bad a state is for the rider, for "worse than before": tight, then missed, then cancelled.
    static func rank(_ state: SmartRouting.ChangeState) -> Int {
        switch state {
        case .tight: return 1
        case .missed: return 2
        case .cancelled: return 3
        case .throughRun, .ok: return 0
        }
    }

    /// The changes still ahead that need a warning now. `warned`: state and minutes left at the last warning, by key.
    static func due(_ changes: [SmartRouting.Change], warned: [String: Warned], now: Date) -> [SmartRouting.Change] {
        changes.filter { c in
            guard c.source != .throughRun, c.outgoing.startTime > now else { return false }
            guard rank(c.state) > 0 else { return false }
            guard let last = warned[key(c)] else { return true }
            return rank(c.state) > rank(last.state) || c.spareMinutes <= last.spareMinutes - lessMinutes
        }
    }

    /// On foot between the two vehicles: the minutes the rider still needs to walk to the connection from where
    /// they are now, at their pace (metres per second). Nil outside the walk.
    static func onFoot(_ c: SmartRouting.Change, here: LatLon, now: Date, speed: Double) -> Double? {
        guard now >= c.incoming.endTime.addingTimeInterval(-60), now < c.outgoing.startTime.addingTimeInterval(120), speed > 0.2 else { return nil }
        // Straight line to the stop × 1.3 for the real path.
        return here.distance(to: c.outgoing.from.coordinate) * 1.3 / speed / 60
    }

    /// The notification text: the walk from where the rider is, else the change's own words.
    static func message(_ c: SmartRouting.Change, foot: (left: Double, walk: Double)? = nil) -> String {
        if let foot, c.state != .cancelled {
            return L10n.f("%lld min left for a %lld min walk", Int(max(0, foot.left).rounded(.down)), Int(foot.walk.rounded(.up)))
        }
        switch c.state {
        case .cancelled: return L10n.f("Your connection at %@ is cancelled – tap for other routes", c.stopName)
        case .missed: return L10n.f("Change at %@ no longer works", c.stopName)
        case .throughRun, .ok, .tight:
            return L10n.f("Change at %@: %lld min to change", c.stopName, Int(max(0, c.spareMinutes).rounded(.down)))
        }
    }

    // MARK: State

    static var warned: [String: Warned] {
        guard let data = UserDefaults.standard.data(forKey: warnedKey) else { return [:] }
        return (try? JSONDecoder().decode([String: Warned].self, from: data)) ?? [:]
    }

    static func markWarned(_ c: SmartRouting.Change) {
        var w = warned
        w[key(c)] = Warned(state: c.state, spareMinutes: c.spareMinutes)
        if w.count > 100 { w = Dictionary(uniqueKeysWithValues: w.sorted { $0.key < $1.key }.suffix(100).map { ($0.key, $0.value) }) }
        if let data = try? JSONEncoder().encode(w) { UserDefaults.standard.set(data, forKey: warnedKey) }
    }
}

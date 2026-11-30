// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// Road traffic as an extra risk for changes after a bus (#238).
///
/// The only free source without a key that works on the iPhone is Apple Maps: car directions
/// (`MKDirections`, `.automobile`) give a travel time that includes the traffic expected when you
/// leave. Asked twice for the stretch a bus drives, once at its departure and once for a quiet
/// night, the difference is how much congestion there is on that road. That is only a hint about a
/// bus: it may have its own lanes, stops on the way and a timetable that already allows for the
/// usual rush hour. So it is used conservatively:
/// - only for buses without live times (an operator's prediction always wins, and already contains
///   the traffic: counting it again would be double),
/// - only congestion beyond what the timetable usually allows (`timetableAllowance`), and beyond the
///   delays measured on that line at that time of day (`SmartRouting.chance`),
/// - only as a risk for the change after the bus; departure and arrival times are not changed,
/// - only when the car route is about as long as the bus's own path (else it is another road),
/// - at most `maxExtraSeconds`, and always shown as an estimate.
/// Off by default (Settings → Smart routing → "Road traffic for buses"), because it asks Apple Maps.
enum RoadTraffic {
    static let enabledKey = "smartRoadTraffic"
    static var isEnabled: Bool {
        let d = UserDefaults.standard
        return (d.object(forKey: SmartRouting.enabledKey) as? Bool ?? true) && d.bool(forKey: enabledKey)
    }

    /// Modes that drive on the road in traffic.
    static let roadModes: Set<String> = ["BUS", "COACH"]
    /// Traffic forecasts further ahead are only the usual pattern, which the timetable already has.
    static let horizon: TimeInterval = 2 * 3600
    /// Shorter rides do not get late enough from traffic to matter.
    static let minRideSeconds = 4 * 60
    /// Share of the scheduled ride a timetable usually allows for traffic at busy times.
    static let timetableAllowance = 0.15
    /// Below this, congestion is noise.
    static let minExtraSeconds = 60.0
    static let maxExtraSeconds = 15.0 * 60
    /// The car route may be this much longer or shorter than the bus's path and still be the same road.
    static let maxLengthMismatch = 0.35
    /// Readings are this fresh at most.
    static let maxAge: TimeInterval = 10 * 60
    /// Legs asked per route, so one look at a route costs a few requests only.
    static let maxLegsPerRoute = 3

    /// Car travel time for the bus's stretch, from Apple Maps.
    struct Reading: Equatable, Sendable {
        /// With the traffic expected when the bus leaves.
        let trafficSeconds: Double
        /// On a quiet road (the same stretch at night).
        let quietSeconds: Double
        /// Length of the car route in metres.
        let routeMeters: Double
        let measuredAt: Date
    }

    /// A bus ride worth asking about: road vehicle, no live times, not cancelled, long enough, not
    /// started yet and starting within `horizon`. (Once under way, part of the road is behind it and the
    /// whole stretch's traffic would overstate the risk.)
    static func applies(to leg: Leg, at now: Date) -> Bool {
        roadModes.contains(leg.mode) && !leg.realTime && leg.cancelled != true
            && leg.duration >= minRideSeconds
            && leg.startTime > now && leg.scheduledStartTime.timeIntervalSince(now) <= horizon
    }

    /// Hour of the night when roads are empty, for the quiet reading.
    static let quietHour = 3

    /// The next quiet night hour after `date` in the stop's time zone: the same stretch then is the road without traffic.
    static func quietTime(after date: Date, timeZone: TimeZone) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal.nextDate(after: date, matching: DateComponents(hour: quietHour, minute: 0), matchingPolicy: .nextTime)
            ?? date.addingTimeInterval(24 * 3600)
    }

    /// The bus legs of a route that end in a change (the only place where traffic can break something).
    static func legsToCheck(_ it: Itinerary, at now: Date) -> [Leg] {
        let legs = it.legs
        guard let lastRide = legs.lastIndex(where: \.isTransit) else { return [] }
        return Array(legs.enumerated().filter { i, leg in i < lastRide && leg.isTransit && applies(to: leg, at: now) }
            .map(\.element).prefix(maxLegsPerRoute))
    }

    /// How far the bus drives, from its path, else its distance, else the straight line.
    static func pathMeters(_ leg: Leg) -> Double {
        let path = PathGeometry.length(leg.legGeometry.coordinates)
        if path > 0 { return path }
        return leg.distance ?? leg.from.coordinate.distance(to: leg.to.coordinate)
    }

    /// Seconds the bus may arrive later than planned because of traffic, beyond what its timetable
    /// allows; nil when there is nothing to add or the reading does not fit this leg.
    static func extraSeconds(for leg: Leg, reading: Reading, at now: Date) -> Double? {
        guard applies(to: leg, at: now), now.timeIntervalSince(reading.measuredAt) <= maxAge,
              reading.trafficSeconds > 0, reading.quietSeconds > 0 else { return nil }
        let path = pathMeters(leg)
        guard path > 0, abs(reading.routeMeters - path) / path <= maxLengthMismatch else { return nil }
        let congestion = reading.trafficSeconds - reading.quietSeconds
        let allowance = timetableAllowance * Double(leg.duration)
        let extra = min(maxExtraSeconds, Double(leg.duration), congestion - allowance)
        return extra >= minExtraSeconds ? extra : nil
    }

    /// Traffic beyond the delays already measured for this ride (the measured ones include the usual
    /// congestion): only the part above their median is new.
    static func beyondHistory(_ extra: Double, medianDelay: Double) -> Double {
        max(0, extra - max(0, medianDelay))
    }

    static func key(_ leg: Leg) -> String {
        "\(leg.tripId ?? leg.routeShortName ?? leg.mode)|\(leg.from.stopId ?? leg.from.name)|\(leg.to.stopId ?? leg.to.name)|\(Int64(leg.scheduledStartTime.timeIntervalSince1970))"
    }
}

/// Readings for the bus legs looked at in this session (memory only, a few minutes each).
final class RoadTrafficStore: @unchecked Sendable {
    static let shared = RoadTrafficStore()
    /// Posted when a reading arrives, so open routes recompute their changes.
    static let changed = Notification.Name("RoadTrafficStore.changed")

    private let lock = NSLock()
    private var readings: [String: RoadTraffic.Reading] = [:]

    func reading(for leg: Leg) -> RoadTraffic.Reading? {
        lock.lock(); defer { lock.unlock() }
        return readings[RoadTraffic.key(leg)]
    }

    func set(_ reading: RoadTraffic.Reading, for leg: Leg) {
        lock.lock()
        readings[RoadTraffic.key(leg)] = reading
        if readings.count > 100 {
            let cutoff = reading.measuredAt.addingTimeInterval(-RoadTraffic.maxAge)
            readings = readings.filter { $0.value.measuredAt >= cutoff }
        }
        lock.unlock()
    }

    /// Needs asking: no reading or an old one.
    func needsReading(_ leg: Leg, at now: Date) -> Bool {
        guard let r = reading(for: leg) else { return true }
        return now.timeIntervalSince(r.measuredAt) > RoadTraffic.maxAge
    }

    /// The extra delay for a leg when the setting is on and a fitting reading is here.
    func extraSeconds(for leg: Leg, at now: Date) -> Double? {
        guard RoadTraffic.isEnabled, let r = reading(for: leg) else { return nil }
        return RoadTraffic.extraSeconds(for: leg, reading: r, at: now)
    }

    func removeAll() {
        lock.lock(); defer { lock.unlock() }
        readings = [:]
    }
}

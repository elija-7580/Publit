// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// Disruptions drawn on a map (Dec 2026, wish from Elijá: "Sperren und Baustellen … live im Trip
/// und bei einzelnen Linien visualisiert"). Feeds give alerts only as text per stop or ride and
/// mark single stops or whole rides as cancelled, never a shape of the closure. So the map shows:
/// - the stretch of a ride that does not run: from the last stop served before cancelled stops to
///   the first one after them (or the whole ride), as a red dashed line over the line's colour;
/// - a warning sign at each stop with a current alert (or a cancelled stop), most serious first.
/// Route map, live trip, trip and line maps on iOS share it; Android has the same rules
/// (`DisruptionMap.kt`).
struct DisruptionMap: Equatable, Sendable {
    struct Closure: Equatable, Sendable {
        var path: [LatLon]
        /// The whole ride does not run (not just some stops of it).
        var wholeRide: Bool
    }

    struct Warning: Equatable, Sendable {
        var coordinate: LatLon
        var stop: String
        /// "No service", "Diversion or stop change" … (see `Alert.kind`), or "Cancelled".
        var kind: String
        /// The operator's headline; empty for a cancelled stop without an alert.
        var title: String
        /// No service or a severe alert: drawn red, the others amber.
        var severe: Bool
    }

    var closures: [Closure] = []
    var warnings: [Warning] = []

    var isEmpty: Bool { closures.isEmpty && warnings.isEmpty }

    /// One ride: its stops in order, the drawn path, and whether the whole ride is cancelled.
    /// `from`/`to` limit the alerts to those in force while riding.
    static func of(stops: [Place], path: [LatLon], cancelled: Bool, from: Date? = nil, to: Date? = nil) -> DisruptionMap {
        var out = DisruptionMap()
        guard stops.count >= 2 else { return out }
        let line = path.count > 1 ? path : stops.map(\.coordinate)
        let skipped = stops.map { $0.cancelled == true }
        if cancelled || !skipped.contains(false) {
            out.closures.append(Closure(path: line, wholeRide: true))
        } else {
            var i = 0
            while i < stops.count {
                guard skipped[i] else { i += 1; continue }
                var j = i
                while j + 1 < stops.count, skipped[j + 1] { j += 1 }
                let a = stops[max(i - 1, 0)].coordinate, b = stops[min(j + 1, stops.count - 1)].coordinate
                let cut = OnBoardPlan.cut(line, from: a, to: b)
                out.closures.append(Closure(path: cut.count > 1 ? cut : [a, b], wholeRide: false))
                i = j + 1
            }
        }
        var seen = Set<String>()
        for stop in stops where seen.insert(stop.stationId).inserted {
            let at = stop.departure ?? stop.arrival ?? from
            let alerts = Alert.relevant(stop.alertsList, from: at ?? from, to: at ?? to)
            if let a = alerts.first {
                out.warnings.append(Warning(coordinate: stop.coordinate, stop: stop.name, kind: a.kind,
                                            title: a.headerText, severe: a.priority == 0))
            } else if stop.cancelled == true, !cancelled {
                out.warnings.append(Warning(coordinate: stop.coordinate, stop: stop.name, kind: L10n.t("Cancelled"),
                                            title: "", severe: true))
            }
        }
        return out
    }

    static func of(_ leg: Leg, path: [LatLon]? = nil) -> DisruptionMap {
        guard leg.isTransit else { return DisruptionMap() }
        return of(stops: leg.allStops, path: path ?? leg.mapPath, cancelled: leg.cancelled == true,
                  from: leg.startTime, to: leg.endTime)
    }

    /// Every ride of a route; a stop shared by two rides gets one sign.
    static func of(_ itinerary: Itinerary) -> DisruptionMap {
        var out = DisruptionMap()
        var seen = Set<LatLon>()
        for leg in itinerary.legs where leg.isTransit {
            let d = of(leg, path: leg.overviewPath)
            out.closures += d.closures
            out.warnings += d.warnings.filter { seen.insert($0.coordinate).inserted }
        }
        return out
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// A place on a route where you get on or off a vehicle, for the route map (#221): named, with
/// the ride it belongs to, so the map can show the stop and the badge of the line boarded there.
struct RouteChangePoint: Equatable, Sendable {
    enum Role: Equatable, Sendable {
        /// You get on the ride at `legIndex` here.
        case board
        /// You get off the ride at `legIndex` here and walk on to the next stop.
        case alight
    }

    let role: Role
    /// Index of the ride in `Itinerary.legs`.
    let legIndex: Int
    let name: String
    let coordinate: LatLon
}

/// Where a route gets on and off its rides, and how to frame one leg of it (#221).
enum RouteChangePoints {
    /// Getting off this close to where the next ride leaves is one change, not two marks
    /// (same platform or across it): the boarding mark says it all.
    static let samePlaceMetres = 60.0

    /// Every ride's boarding stop, and the stop you leave a ride at when you walk on from there.
    /// The destination is left out: the map marks it on its own.
    static func of(_ itinerary: Itinerary) -> [RouteChangePoint] {
        let legs = itinerary.legs
        var out: [RouteChangePoint] = []
        for (index, leg) in legs.enumerated() where leg.isTransit {
            // Staying seated (the vehicle goes on as another line): no change to show.
            let staysSeated = leg.interlineWithPreviousLeg == true
            if !staysSeated, leg.from.coordinate.isValidCoordinate {
                out.append(RouteChangePoint(role: .board, legIndex: index, name: leg.from.name, coordinate: leg.from.coordinate))
            }
            guard index < legs.count - 1, leg.to.coordinate.isValidCoordinate else { continue }
            let after = legs[index + 1]
            if after.isTransit, after.interlineWithPreviousLeg == true { continue }
            let nextRide = legs[(index + 1)...].first(where: \.isTransit)
            if let nextRide, nextRide.from.coordinate.distance(to: leg.to.coordinate) < samePlaceMetres { continue }
            out.append(RouteChangePoint(role: .alight, legIndex: index, name: leg.to.name, coordinate: leg.to.coordinate))
        }
        return out
    }

    /// The points that frame one leg on the map: its path, where it starts and where it ends.
    static func framePoints(_ itinerary: Itinerary, leg index: Int) -> [LatLon] {
        guard itinerary.legs.indices.contains(index) else { return [] }
        let leg = itinerary.legs[index]
        return (leg.overviewPath + [leg.from.coordinate, leg.to.coordinate]).filter(\.isValidCoordinate)
    }

    /// Whether `point` is where the leg at `index` starts or ends: those marks stay strong while
    /// the map shows that leg, the others fade (a walk ends where the next ride is boarded).
    static func touches(_ point: RouteChangePoint, leg index: Int, in itinerary: Itinerary) -> Bool {
        guard itinerary.legs.indices.contains(index) else { return false }
        if point.legIndex == index { return true }
        let leg = itinerary.legs[index]
        return [leg.from.coordinate, leg.to.coordinate].contains { $0.distance(to: point.coordinate) < samePlaceMetres }
    }

    /// The leg before or after `index`, for stepping through a route on the map; nil at the ends.
    static func step(from index: Int?, by delta: Int, in itinerary: Itinerary) -> Int? {
        let count = itinerary.legs.count
        guard count > 0 else { return nil }
        guard let index else { return delta > 0 ? 0 : count - 1 }
        let next = index + delta
        return (0..<count).contains(next) ? next : nil
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// Publit's own vehicle pictures for the live map (#32, layer "Vehicles as icons", off by default):
/// one small side view per kind of vehicle, in the line's colour. The drawings are in
/// `VehicleIconArt` (app only); this is which picture a MOTIS mode gets.
enum VehicleIconKind: String, CaseIterable, Sendable {
    case subway, tram, bus, coach, regional, longDistance, ferry, cableCar, funicular

    /// `@AppStorage` key of the layer; false (the usual line badges) until it is switched on.
    static let defaultsKey = "mapVehicleIcons"

    /// - "METRO" is the S-Bahn in MOTIS (old name of SUBURBAN), so it is a train here too.
    /// - "CABLE_CAR" is MOTIS' old name for funiculars (GTFS 5, cable tram), not for gondolas.
    /// - On-demand buses and anything unknown look like what they mostly are (a bus, a train).
    static func of(_ mode: String) -> VehicleIconKind {
        switch mode {
        case "SUBWAY": return .subway
        case "TRAM": return .tram
        case "BUS", "FLEX", "ODM", "RIDE_SHARING": return .bus
        case "COACH": return .coach
        case "HIGHSPEED_RAIL", "LONG_DISTANCE", "NIGHT_RAIL": return .longDistance
        case "FERRY": return .ferry
        case "AERIAL_LIFT", "AREAL_LIFT": return .cableCar
        case "FUNICULAR", "CABLE_CAR": return .funicular
        default: return .regional // REGIONAL_RAIL, REGIONAL_FAST_RAIL, RAIL, SUBURBAN, METRO, OTHER
        }
    }

    /// Degrees either side of due north and south in which a side view keeps the way it faced:
    /// a train running south along a wavy line would otherwise turn round at every bend.
    static let turnMargin = 15.0

    /// Side views face the way the vehicle goes: turned round (facing left) when it heads west.
    /// Standing (no heading) or heading about north or south, it keeps `previous`.
    static func facesLeft(heading: Double?, previous: Bool = false) -> Bool {
        guard let heading, heading.isFinite else { return previous }
        let h = heading.truncatingRemainder(dividingBy: 360)
        let normal = h < 0 ? h + 360 : h
        if normal > 180 + turnMargin && normal < 360 - turnMargin { return true }
        if normal > turnMargin && normal < 180 - turnMargin { return false }
        return previous
    }
}

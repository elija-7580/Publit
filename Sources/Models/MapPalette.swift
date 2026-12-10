// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The station map's colours by kind of transport, its stop symbols and its dot sizes, as TransitGraph's own map page
/// draws them (`wwwroot/route-colors.js` and `wwwroot/map/map-layers.js`, 09.12.2026). The one place every layer of the
/// station map reads them from: vehicle dots and their line numbers, the line badge of a tapped vehicle, stop symbols,
/// bike and scooter docks, free bikes and scooters, and the stop marks of the Watch's trip map. The same table as the
/// Android app's `MapPalette.kt`.
///
/// Keys are the server's route type names (`Tram`, `Train`, `Bus` …, its `RouteType` enum), compared without case.
/// Colours are hex without `#`, upper case. No UIKit here: the tests and the Watch read it directly.
enum MapPalette {
    /// A fill colour and the text colour that sits on it (4.5 : 1 or more on the server's palette).
    struct Swatch: Hashable, Sendable {
        let fill: String
        let text: String
    }

    static let white = "FFFFFF"
    static let dark = "111111"

    private static let byType: [String: Swatch] = [
        "tram": Swatch(fill: "3070A1", text: white),
        "subway": Swatch(fill: "D1234F", text: white),
        "train": Swatch(fill: "9A112F", text: white),
        "bus": Swatch(fill: "126400", text: white),
        "ferry": Swatch(fill: "640959", text: white),
        "cabletram": Swatch(fill: "2E2E2E", text: white),
        "cablecar": Swatch(fill: "2E2E2E", text: white),
        "funicular": Swatch(fill: "2E2E2E", text: white),
        "trolleybus": Swatch(fill: "3FA535", text: dark),
        "monorail": Swatch(fill: "F07C8C", text: dark),
        "bicycle": Swatch(fill: "00A878", text: dark),
        "scooter": Swatch(fill: "006B4F", text: white),
        "airplane": Swatch(fill: "C66804", text: dark),
    ]

    /// A route type the palette does not know (the map page's `default`).
    static let fallback = Swatch(fill: "888888", text: dark)

    /// A vehicle whose kind is unknown: a grey-blue unlike `fallback`, so a gap in the data reads as "unknown" rather
    /// than as one of the kinds. Its line number stays white, as on every vehicle dot.
    static let unknownVehicle = Swatch(fill: "A8B0BC", text: white)

    private static func key(_ routeType: String?) -> String {
        (routeType ?? "").trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// The colour of a route type; `fallback` for one the palette does not know (or none).
    static func swatch(_ routeType: String?) -> Swatch { byType[key(routeType)] ?? fallback }

    static func isKnown(_ routeType: String?) -> Bool { byType[key(routeType)] != nil }

    /// A live vehicle's dot: its route type's colour, `unknownVehicle` when the type is unknown.
    static func vehicle(_ routeType: String?) -> Swatch { byType[key(routeType)] ?? unknownVehicle }

    /// An aircraft: a smaller dot with no line number (the server's `Airplane`, or `Air`).
    static func isAir(_ routeType: String?) -> Bool { ["airplane", "air"].contains(key(routeType)) }

    /// The server's route type for one of the app's mode names (`TransitGraphMapping.mode(forRouteType:)` and the
    /// planner's modes), for a vehicle or leg that came without one. The app's modes lose a little (an S-Bahn is a train),
    /// so the route type the answer gave always comes first.
    static func routeType(ofMode mode: String) -> String? {
        switch mode.uppercased() {
        case "TRAM": return "Tram"
        case "SUBWAY": return "Subway"
        case "BUS", "COACH", "FLEX": return "Bus"
        case "TROLLEYBUS": return "Trolleybus"
        case "FERRY": return "Ferry"
        case "CABLETRAM": return "CableTram"
        case "CABLE_CAR", "CABLECAR", "AERIAL_LIFT", "AREAL_LIFT", "GONDOLA": return "CableCar"
        case "FUNICULAR": return "Funicular"
        case "MONORAIL": return "Monorail"
        case "AIRPLANE": return "Airplane"
        case "BIKE", "BICYCLE": return "Bicycle"
        case "SCOOTER": return "Scooter"
        case "RAIL", "SUBURBAN", "METRO", "HIGHSPEED_RAIL", "LONG_DISTANCE", "NIGHT_RAIL", "REGIONAL_FAST_RAIL",
             "REGIONAL_RAIL", "TRAIN":
            return "Train"
        default: return nil
        }
    }

    // MARK: Vehicle dots (`vehicles-circle`, `vehicles-label`)

    /// From this zoom on the line number sits inside a ground vehicle's dot.
    static let labelMinZoom = 14.0
    static let strokeWidth = 2.0
    static let dotOpacity = 0.9

    /// A vehicle dot's radius in points at a zoom (the map page's zoom, `webZoom`): 5 at zoom 0, 6 at 13, 11 at 14 and 13
    /// at 16 for ground vehicles; aircraft 7 at 14 and 9 at 16. Linear between, held beyond the ends.
    static func vehicleRadius(zoom: Double, air: Bool) -> Double {
        let stops: [(Double, Double)] = [(0, 5), (13, 6), (14, air ? 7 : 11), (16, air ? 9 : 13)]
        guard zoom.isFinite else { return stops[0].1 }
        if zoom <= stops[0].0 { return stops[0].1 }
        for i in 1..<stops.count where zoom <= stops[i].0 {
            let (z0, r0) = stops[i - 1], (z1, r1) = stops[i]
            return r0 + (r1 - r0) * (zoom - z0) / (z1 - z0)
        }
        return stops[stops.count - 1].1
    }

    /// The text inside a vehicle's dot: its line number from zoom 14 on; none for aircraft, none below zoom 14, none
    /// when the vehicle has no line number.
    static func vehicleLabel(_ lineNumber: String?, routeType: String?, zoom: Double) -> String? {
        guard zoom >= labelMinZoom, !isAir(routeType) else { return nil }
        let text = (lineNumber ?? "").trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }

    /// The size of that text: 11 points, 9 when it is longer than three characters.
    static func vehicleLabelSize(_ label: String) -> Double { label.count > 3 ? 9 : 11 }

    /// The map page's zoom (MapLibre, 512-point tiles) for a map showing `longitudeDelta` degrees across `widthPoints`
    /// points, so the zoom steps above mean the same on MapKit as on the web map.
    static func webZoom(longitudeDelta: Double, widthPoints: Double) -> Double {
        guard longitudeDelta > 0, widthPoints > 0, longitudeDelta.isFinite, widthPoints.isFinite else { return 0 }
        return log2(360 / longitudeDelta * widthPoints / 512)
    }

    // MARK: Stops (`stations-circle`)

    /// The stop symbol families, in the order a stop with several shows them side by side: the server's ranking
    /// (`RouteTypeRanking`: airplane, the train kinds, ferry, tram, then trolleybus and bus), so a train and bus stop
    /// shows the train first. Each family is drawn in the colour of its `routeType`, with Publit's own SF Symbol (never
    /// the map page's pictures).
    enum StopFamily: String, CaseIterable, Sendable {
        case plane, train, funicular, ferry, tram, bus

        var routeType: String {
            switch self {
            case .plane: return "Airplane"
            case .train: return "Train"
            case .funicular: return "Funicular"
            case .ferry: return "Ferry"
            case .tram: return "Tram"
            case .bus: return "Bus"
            }
        }

        var swatch: Swatch { MapPalette.swatch(routeType) }

        /// The SF Symbol drawn in white on the family's colour.
        var symbol: String {
            switch self {
            case .plane: return "airplane"
            case .train: return "train.side.front.car"
            // Publit's own symbol (asset `funicular`, 10.12.2026); the map draws it with `UIImage(named:)`.
            case .funicular: return "funicular"
            case .ferry: return "ferry.fill"
            case .tram: return "tram.fill"
            case .bus: return "bus.fill"
            }
        }
    }

    /// The family of a route type. Train covers subway, monorail and the cable kinds; a funicular is its own (10.12.2026, the
    /// map page draws it as a train); bus covers trolleybus.
    /// Anything else (bicycle, scooter, an unknown type) is drawn as a bus stop, as on the map page.
    static func family(_ routeType: String) -> StopFamily {
        switch key(routeType) {
        case "airplane", "air": return .plane
        case "train", "subway", "cabletram", "cablecar", "monorail": return .train
        case "funicular": return .funicular
        case "ferry": return .ferry
        case "tram": return .tram
        default: return .bus
        }
    }

    /// A stop's symbols: one per family of its route types, ranked (a train and bus stop shows the train first). An
    /// airport is a plane whatever its routes (it has none of its own). No route type at all is a bus stop.
    static func stopFamilies(_ routeTypes: [String], airport: Bool = false) -> [StopFamily] {
        if airport { return [.plane] }
        let found = Set(routeTypes.map(family))
        return found.isEmpty ? [.bus] : StopFamily.allCases.filter(found.contains)
    }

    // MARK: Bike and scooter docks (`mobility-dot`, `mobility-dot-count`)

    /// A dock's dot radius in points; its available count is drawn inside at `dockCountSize`.
    static let dockRadius = 9.0
    static let dockCountSize = 10.0

    /// A dock of standing or seated scooters (the GBFS form factor); every other dock is a bike dock.
    static func isScooterDock(_ formFactor: String?) -> Bool {
        ["scooter_standing", "scooter_seated"].contains(key(formFactor))
    }

    /// A dock's dot: the Scooter colour for scooters, the Bicycle colour for the rest.
    static func dock(_ formFactor: String?) -> Swatch { swatch(isScooterDock(formFactor) ? "Scooter" : "Bicycle") }

    /// A free bike or scooter (not at a dock): any scooter form factor takes the Scooter colour, the rest the Bicycle one.
    static func freeVehicle(_ formFactor: String?) -> Swatch { swatch(key(formFactor).hasPrefix("scooter") ? "Scooter" : "Bicycle") }
}

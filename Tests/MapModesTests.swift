// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// Every MOTIS mode gets the right symbol, label, filter group and vehicle picture, and the mode
/// filter sends the server only modes that mean what the chip says (#32, mixed-up map symbols).
final class MapModesTests: XCTestCase {
    /// What MOTIS (`clasz_to_mode.cc`, API v5+) sends for each of its vehicle classes, and what a
    /// rider expects: chip group, SF Symbol, picture.
    private let motisModes: [(mode: String, group: ModeGroup, symbol: String, icon: VehicleIconKind)] = [
        ("HIGHSPEED_RAIL", .train, "train.side.front.car", .longDistance),
        ("LONG_DISTANCE", .train, "train.side.front.car", .longDistance),
        ("NIGHT_RAIL", .train, "train.side.front.car", .longDistance),
        ("REGIONAL_RAIL", .train, "train.side.front.car", .regional),
        ("REGIONAL_FAST_RAIL", .train, "train.side.front.car", .regional),
        ("RAIL", .train, "train.side.front.car", .regional),
        ("SUBURBAN", .suburban, "lightrail.fill", .regional),
        ("SUBWAY", .subway, "tram.fill.tunnel", .subway),
        ("TRAM", .tram, "tram.fill", .tram),
        ("BUS", .bus, "bus.fill", .bus),
        ("COACH", .bus, "bus.fill", .coach),
        ("FLEX", .bus, "bus.fill", .bus),
        ("FERRY", .ferry, "ferry.fill", .ferry),
        ("FUNICULAR", .other, "cablecar.fill", .funicular),
        ("AERIAL_LIFT", .other, "cablecar.fill", .cableCar),
        ("ODM", .other, "car.fill", .bus),
        ("RIDE_SHARING", .other, "car.fill", .bus),
        ("OTHER", .other, "train.side.front.car", .regional),
        // Old names, still in /api/v1 answers (geocoder): METRO is the S-Bahn, AREAL_LIFT a gondola,
        // CABLE_CAR a funicular (see modes_to_clasz_mask.cc).
        ("METRO", .suburban, "lightrail.fill", .regional),
        ("AREAL_LIFT", .other, "cablecar.fill", .cableCar),
        ("CABLE_CAR", .other, "cablecar.fill", .funicular),
    ]

    func testEveryMOTISModeHasItsGroupSymbolAndPicture() {
        for m in motisModes {
            XCTAssertEqual(ModeGroup.of(m.mode), m.group, m.mode)
            XCTAssertEqual(ModeStyle.symbol(m.mode), m.symbol, m.mode)
            XCTAssertEqual(VehicleIconKind.of(m.mode), m.icon, m.mode)
            XCTAssertTrue(ModeStyle.isTransit(m.mode), m.mode)
        }
    }

    /// The symbol of a vehicle on the map is the one of the chip that hides or shows it.
    func testMapSymbolMatchesItsFilterChip() {
        for group in ModeGroup.allCases where group != .other {
            for mode in group.apiModes {
                XCTAssertEqual(ModeStyle.symbol(mode), group.symbol, mode)
            }
        }
    }

    func testLabelsNameTheRightKindOfVehicle() {
        XCTAssertEqual(ModeStyle.label("SUBURBAN"), "S-Bahn")
        XCTAssertEqual(ModeStyle.label("METRO"), "S-Bahn")
        XCTAssertEqual(ModeStyle.label("SUBWAY"), "Metro")
        XCTAssertEqual(ModeStyle.label("FLEX"), "Bus", "a flexible bus is no train")
        XCTAssertEqual(ModeStyle.label("ODM"), "Other")
        XCTAssertEqual(ModeStyle.label("OTHER"), "Other")
        XCTAssertEqual(ModeStyle.label("REGIONAL_RAIL"), "Train")
        XCTAssertEqual(ModeStyle.defaultHex("METRO"), ModeStyle.defaultHex("SUBURBAN"))
    }

    /// MOTIS expands "RAIL" to every train class *including* SUBURBAN and SUBWAY, and reads "METRO"
    /// as SUBURBAN: neither may be sent for a single chip, or "Train" / "Metro" bring back the S-Bahn.
    func testFilterSendsOnlyModesOfTheChosenChips() {
        XCTAssertFalse(ModeGroup.train.apiModes.contains("RAIL"))
        XCTAssertFalse(ModeGroup.subway.apiModes.contains("METRO"))
        XCTAssertEqual(ModeFilter(included: [.subway]).apiValue, "SUBWAY")
        XCTAssertEqual(ModeFilter(included: [.train]).apiValue, "HIGHSPEED_RAIL,LONG_DISTANCE,NIGHT_RAIL,REGIONAL_FAST_RAIL,REGIONAL_RAIL")
        for group in ModeGroup.allCases {
            for mode in group.apiModes { XCTAssertEqual(ModeGroup.of(mode), group, mode) }
        }
    }

    /// The live map filters vehicles by the same group as the chips.
    func testFilterHidesTheRightVehicles() {
        let onlySubway = ModeFilter(included: [.subway])
        XCTAssertTrue(onlySubway.allows("SUBWAY"))
        XCTAssertFalse(onlySubway.allows("SUBURBAN"))
        XCTAssertFalse(onlySubway.allows("METRO"))
        let onlyTrain = ModeFilter(included: [.train])
        XCTAssertTrue(onlyTrain.allows("HIGHSPEED_RAIL"))
        XCTAssertFalse(onlyTrain.allows("SUBURBAN"))
        XCTAssertFalse(onlyTrain.allows("SUBWAY"))
        let onlyBus = ModeFilter(included: [.bus])
        XCTAssertTrue(onlyBus.allows("COACH"))
        XCTAssertTrue(onlyBus.allows("FLEX"))
        XCTAssertFalse(onlyBus.allows("TRAM"))
    }

    /// GTFS route types (basic and extended, 100–1702) as MOTIS (nigiri `to_clasz`, then
    /// `clasz_to_mode`) turns them into modes, and the chip each one lands in. The app never sees
    /// route types itself, only these modes; this pins the chain end to end.
    private let routeTypes: [(type: Int, mode: String, group: ModeGroup)] = [
        (0, "TRAM", .tram), (1, "SUBWAY", .subway), (2, "REGIONAL_RAIL", .train), (3, "BUS", .bus),
        (4, "FERRY", .ferry), (5, "FUNICULAR", .other), (6, "AERIAL_LIFT", .other), (7, "FUNICULAR", .other),
        (11, "BUS", .bus), (12, "OTHER", .other),
        (100, "REGIONAL_RAIL", .train), (101, "HIGHSPEED_RAIL", .train), (102, "LONG_DISTANCE", .train),
        (103, "REGIONAL_RAIL", .train), (105, "NIGHT_RAIL", .train), (106, "REGIONAL_RAIL", .train),
        (109, "SUBURBAN", .suburban), (114, "LONG_DISTANCE", .train), (116, "FUNICULAR", .other),
        (200, "COACH", .bus), (202, "COACH", .bus), (204, "BUS", .bus),
        (400, "SUBWAY", .subway), (401, "SUBWAY", .subway), (402, "SUBWAY", .subway),
        (403, "SUBURBAN", .suburban), (404, "SUBURBAN", .suburban), (405, "OTHER", .other),
        (700, "BUS", .bus), (702, "BUS", .bus), (714, "BUS", .bus), (715, "ODM", .other), (800, "BUS", .bus),
        (900, "TRAM", .tram), (901, "TRAM", .tram), (906, "TRAM", .tram),
        (1000, "FERRY", .ferry), (1200, "FERRY", .ferry), (1300, "AERIAL_LIFT", .other),
        (1400, "FUNICULAR", .other), (1500, "ODM", .other), (1700, "OTHER", .other),
    ]

    func testExtendedRouteTypesLandInTheRightChip() {
        for r in routeTypes {
            XCTAssertEqual(ModeGroup.of(r.mode), r.group, "route_type \(r.type) → \(r.mode)")
            XCTAssertTrue(ModeFilter(included: [r.group]).allows(r.mode), "route_type \(r.type)")
        }
        // The ones riders mix up most.
        XCTAssertEqual(VehicleIconKind.of("SUBWAY"), .subway, "400/401 metro")
        XCTAssertEqual(VehicleIconKind.of("TRAM"), .tram, "900 tram")
        XCTAssertEqual(ModeStyle.symbol("SUBURBAN"), ModeGroup.suburban.symbol, "109 suburban")
    }

    func testPicturesTurnRoundOnlyWhenTheVehicleReallyHeadsTheOtherWay() {
        XCTAssertFalse(VehicleIconKind.facesLeft(heading: 90))
        XCTAssertTrue(VehicleIconKind.facesLeft(heading: 270))
        XCTAssertTrue(VehicleIconKind.facesLeft(heading: -90))
        XCTAssertTrue(VehicleIconKind.facesLeft(heading: 630))
        // Running about north or south, or standing: as before.
        XCTAssertTrue(VehicleIconKind.facesLeft(heading: 5, previous: true))
        XCTAssertFalse(VehicleIconKind.facesLeft(heading: 185, previous: false))
        XCTAssertTrue(VehicleIconKind.facesLeft(heading: nil, previous: true))
        XCTAssertFalse(VehicleIconKind.facesLeft(heading: .nan))
        XCTAssertEqual(VehicleIconKind.defaultsKey, "mapVehicleIcons")
    }

    func testOSMTilesFollowTheUsagePolicy() throws {
        XCTAssertEqual(OSMTiles.template, "https://tile.openstreetmap.org/{z}/{x}/{y}.png")
        XCTAssertEqual(OSMTiles.url(z: 14, x: 8716, y: 5685)?.absoluteString, "https://tile.openstreetmap.org/14/8716/5685.png")
        XCTAssertEqual(OSMTiles.url(z: 0, x: 0, y: 0)?.scheme, "https")
        XCTAssertNil(OSMTiles.url(z: 20, x: 0, y: 0), "deeper than the server renders")
        XCTAssertNil(OSMTiles.url(z: 2, x: 4, y: 0), "outside the world")
        XCTAssertNil(OSMTiles.url(z: -1, x: 0, y: 0))
        XCTAssertTrue(OSMTiles.userAgent.hasPrefix("Publit/"), "the app's own User-Agent, not a library default")
        XCTAssertLessThanOrEqual(OSMTiles.maxConnections, 2)
    }

    func testRailNetworkTilesOnlyZoomedOut() {
        XCTAssertEqual(RailTiles.url(z: 6, x: 34, y: 22)?.absoluteString, "https://tiles.openrailwaymap.org/standard/6/34/22.png")
        XCTAssertNil(RailTiles.url(z: 11, x: 0, y: 0), "closer in, the live lines are drawn instead")
        XCTAssertNil(RailTiles.url(z: 2, x: 0, y: 0))
        XCTAssertNil(RailTiles.url(z: 5, x: 32, y: 0), "outside the world")
        XCTAssertTrue(RailTiles.shows(span: 12))
        XCTAssertTrue(RailTiles.shows(span: 0.5))
        XCTAssertFalse(RailTiles.shows(span: 0.05), "a city: stations and live lines")
        XCTAssertFalse(RailTiles.shows(span: .nan))
        XCTAssertLessThanOrEqual(RailTiles.maxConnections, 2)
        XCTAssertGreaterThanOrEqual(RailTiles.pauseAfter429, 600)
    }

    @MainActor func testLiveTrainsReachAcrossCountries() {
        XCTAssertGreaterThan(TransitMapModel.maxOverviewSpan, TransitMapModel.regionalSpan)
        XCTAssertGreaterThan(TransitMapModel.regionalSpan, TransitMapModel.maxLiveSpan)
        XCTAssertLessThanOrEqual(TransitMapModel.maxOverviewSpan, 12, "all of Europe live would be 4–11 MB an answer")
    }

    func testOpenStreetMapSwitchesApplesLayersOff() {
        var look = MapLook(base: .standard, realistic3D: true, pointsOfInterest: true, traffic: true)
        XCTAssertTrue(look.showsPointsOfInterest && look.showsTraffic && look.showsRealistic3D)
        look.openStreetMap = true
        XCTAssertFalse(look.showsPointsOfInterest)
        XCTAssertFalse(look.showsTraffic)
        XCTAssertFalse(look.showsRealistic3D)
        XCTAssertNotEqual(look, MapLook(base: .standard, realistic3D: true, pointsOfInterest: true, traffic: true))
    }

    #if canImport(CoreGraphics)
    /// Every picture draws something inside its canvas, with the white edge and the line colour.
    func testEveryVehiclePictureDraws() throws {
        let scale = 2
        for kind in VehicleIconKind.allCases {
            let w = Int(VehicleIconArt.canvas.width) * scale, h = Int(VehicleIconArt.canvas.height) * scale
            let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
            VehicleIconArt.draw(kind, in: ctx, body: VehicleIconArt.color("CC2633"), glass: VehicleIconArt.color("FFFFFF"))
            let pixels = try XCTUnwrap(ctx.data).bindMemory(to: UInt8.self, capacity: w * h * 4)
            var covered = 0, red = 0
            for i in 0..<(w * h) {
                let r = pixels[i * 4], g = pixels[i * 4 + 1], a = pixels[i * 4 + 3]
                if a > 0 { covered += 1 }
                if a == 255, r > 180, g < 80 { red += 1 }
            }
            XCTAssertGreaterThan(Double(covered) / Double(w * h), 0.3, kind.rawValue)
            XCTAssertGreaterThan(red, 50, "\(kind.rawValue) has its line colour")
        }
    }
    #endif
}

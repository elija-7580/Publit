// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// The station map draws as TransitGraph's map page does (`route-colors.js`, `map-layers.js`, 09.12.2026).
final class MapPaletteTests: XCTestCase {
    private var decoder: JSONDecoder { TransitousClient.makeDecoder() }

    // MARK: Palette lookup

    func testEveryRouteTypeHasTheMapPagesColourAndTextColour() {
        let expected: [(String, String, String)] = [
            ("Tram", "3070A1", "FFFFFF"), ("Subway", "D1234F", "FFFFFF"), ("Train", "9A112F", "FFFFFF"),
            ("Bus", "126400", "FFFFFF"), ("Ferry", "640959", "FFFFFF"), ("CableTram", "2E2E2E", "FFFFFF"),
            ("CableCar", "2E2E2E", "FFFFFF"), ("Funicular", "2E2E2E", "FFFFFF"), ("Trolleybus", "3FA535", "111111"),
            ("Monorail", "F07C8C", "111111"), ("Bicycle", "00A878", "111111"), ("Scooter", "006B4F", "FFFFFF"),
            ("Airplane", "C66804", "111111"),
        ]
        for (type, fill, text) in expected {
            XCTAssertEqual(MapPalette.swatch(type), MapPalette.Swatch(fill: fill, text: text), type)
            XCTAssertTrue(MapPalette.isKnown(type), type)
        }
    }

    func testLookupIgnoresCaseAndSpaces() {
        XCTAssertEqual(MapPalette.swatch("tram"), MapPalette.swatch("Tram"))
        XCTAssertEqual(MapPalette.swatch(" TROLLEYBUS "), MapPalette.swatch("Trolleybus"))
    }

    func testAnUnknownTypeTakesTheDefaultAndAnUnknownVehicleTheGreyBlue() {
        XCTAssertEqual(MapPalette.swatch("Hovercraft"), MapPalette.Swatch(fill: "888888", text: "111111"))
        XCTAssertEqual(MapPalette.swatch(nil), MapPalette.fallback)
        XCTAssertFalse(MapPalette.isKnown("constructor"), "no inherited names, as the map page's table")
        XCTAssertEqual(MapPalette.vehicle("Hovercraft").fill, "A8B0BC")
        XCTAssertEqual(MapPalette.vehicle(nil).fill, "A8B0BC")
        XCTAssertEqual(MapPalette.vehicle("Bus"), MapPalette.swatch("Bus"))
    }

    func testTheAppsModesStandForTheMapsRouteTypes() {
        XCTAssertEqual(MapPalette.routeType(ofMode: "RAIL"), "Train")
        XCTAssertEqual(MapPalette.routeType(ofMode: "SUBURBAN"), "Train")
        XCTAssertEqual(MapPalette.routeType(ofMode: "SUBWAY"), "Subway")
        XCTAssertEqual(MapPalette.routeType(ofMode: "COACH"), "Bus")
        XCTAssertEqual(MapPalette.routeType(ofMode: "AERIAL_LIFT"), "CableCar")
        XCTAssertNil(MapPalette.routeType(ofMode: "WALK"))
        // Every mode the map's route types become comes back to its route type.
        for type in ["Tram", "Subway", "Train", "Bus", "Ferry", "Trolleybus", "Funicular", "Monorail", "Airplane"] {
            XCTAssertEqual(MapPalette.routeType(ofMode: TransitGraphMapping.mode(forRouteType: type)), type, type)
        }
    }

    func testALiveVehicleIsColouredByItsRouteTypeElseByItsMode() {
        let tram = LiveVehicle(id: "1", name: "2", mode: "TRAM", colorHex: "E4002B", coordinate: LatLon(lat: 45.8, lon: 15.9),
                               heading: nil, nextStop: "", delayMinutes: 0, realTime: true, routeType: "Trolleybus", lineNumber: "2")
        XCTAssertEqual(tram.swatch, MapPalette.swatch("Trolleybus"), "the answer's route type comes first")
        let bus = LiveVehicle(id: "2", name: "9", mode: "BUS", colorHex: "E4002B", coordinate: LatLon(lat: 45.8, lon: 15.9),
                              heading: nil, nextStop: "", delayMinutes: 0, realTime: true)
        XCTAssertEqual(bus.swatch, MapPalette.swatch("Bus"))
    }

    // MARK: Vehicle dots

    func testVehicleDotsGrowByZoomAndAircraftStaySmaller() {
        XCTAssertEqual(MapPalette.vehicleRadius(zoom: 0, air: false), 5)
        XCTAssertEqual(MapPalette.vehicleRadius(zoom: 13, air: false), 6)
        XCTAssertEqual(MapPalette.vehicleRadius(zoom: 14, air: false), 11)
        XCTAssertEqual(MapPalette.vehicleRadius(zoom: 16, air: false), 13)
        XCTAssertEqual(MapPalette.vehicleRadius(zoom: 18, air: false), 13)
        XCTAssertEqual(MapPalette.vehicleRadius(zoom: 15, air: false), 12, accuracy: 0.001)
        XCTAssertEqual(MapPalette.vehicleRadius(zoom: 14, air: true), 7)
        XCTAssertEqual(MapPalette.vehicleRadius(zoom: 16, air: true), 9)
        XCTAssertEqual(MapPalette.vehicleRadius(zoom: 6.5, air: true), 5.5, accuracy: 0.001)
    }

    func testTheLineNumberShowsFromZoom14ExceptOnAircraft() {
        XCTAssertNil(MapPalette.vehicleLabel("12", routeType: "Tram", zoom: 13.9))
        XCTAssertEqual(MapPalette.vehicleLabel("12", routeType: "Tram", zoom: 14), "12")
        XCTAssertNil(MapPalette.vehicleLabel("OS123", routeType: "Airplane", zoom: 16))
        XCTAssertNil(MapPalette.vehicleLabel(" ", routeType: "Bus", zoom: 16))
        XCTAssertNil(MapPalette.vehicleLabel(nil, routeType: "Bus", zoom: 16))
        XCTAssertEqual(MapPalette.vehicleLabelSize("268"), 11)
        XCTAssertEqual(MapPalette.vehicleLabelSize("N268"), 9)
    }

    func testTheZoomIsTheMapPagesScale() {
        // The whole world across 512 points is zoom 0; half of it is zoom 1.
        XCTAssertEqual(MapPalette.webZoom(longitudeDelta: 360, widthPoints: 512), 0, accuracy: 0.0001)
        XCTAssertEqual(MapPalette.webZoom(longitudeDelta: 180, widthPoints: 512), 1, accuracy: 0.0001)
        XCTAssertEqual(MapPalette.webZoom(longitudeDelta: 0, widthPoints: 390), 0)
    }

    // MARK: Stop families

    func testATrainAndBusStopShowsTheTrainFirst() {
        XCTAssertEqual(MapPalette.stopFamilies(["Bus", "Train"]), [.train, .bus])
        XCTAssertEqual(MapPalette.stopFamilies(["Trolleybus", "Tram", "Subway", "Ferry"]), [.train, .ferry, .tram, .bus])
        XCTAssertEqual(MapPalette.stopFamilies(["Bus", "Trolleybus"]), [.bus], "trolleybus is in the bus family")
        XCTAssertEqual(MapPalette.stopFamilies(["Monorail", "CableCar"]), [.train])
        XCTAssertEqual(MapPalette.stopFamilies(["Funicular", "Bus"]), [.funicular, .bus], "a funicular has its own symbol (10.12.2026)")
    }

    func testAnAirportIsAlwaysAPlaneAndNoTypeIsABusStop() {
        XCTAssertEqual(MapPalette.stopFamilies(["Bus", "Train"], airport: true), [.plane])
        XCTAssertEqual(MapPalette.stopFamilies([]), [.bus])
        XCTAssertEqual(MapPalette.stopFamilies(["Bicycle", "Hovercraft"]), [.bus])
        XCTAssertEqual(MapPalette.stopFamilies(["Airplane", "Train"]), [.plane, .train])
    }

    func testEachFamilyTakesItsKindsColour() {
        XCTAssertEqual(MapPalette.StopFamily.train.swatch.fill, "9A112F")
        XCTAssertEqual(MapPalette.StopFamily.bus.swatch.fill, "126400")
        XCTAssertEqual(MapPalette.StopFamily.plane.swatch.fill, "C66804")
        XCTAssertEqual(Set(MapPalette.StopFamily.allCases.map(\.symbol)).count, MapPalette.StopFamily.allCases.count)
    }

    func testAPinJoinsItsStopsRouteTypes() {
        let stops = [
            MapStop(name: "Zagreb Glavni kolodvor", stopId: "1", parentId: nil, lat: 45.8048, lon: 15.9786, importance: 1,
                    modes: ["RAIL"], routeTypes: ["Train"]),
            MapStop(name: "Zagreb Glavni kolodvor", stopId: "2", parentId: nil, lat: 45.8050, lon: 15.9790, importance: 0.5,
                    modes: ["TRAM", "BUS"], routeTypes: ["Tram", "Bus"]),
        ]
        let pins = MapStation.group(stops)
        XCTAssertEqual(pins.count, 1)
        XCTAssertEqual(pins.first?.stopFamilies, [.train, .tram, .bus])
    }

    func testAPinWithoutRouteTypesFallsBackToItsModes() {
        let pin = MapStation(id: "1", name: "A", coordinate: LatLon(lat: 45.8, lon: 15.9), modes: ["FERRY", "BUS"], importance: 0)
        XCTAssertEqual(pin.stopFamilies, [.ferry, .bus])
    }

    func testTheGeoJsonListCarriesRouteTypesAndAirports() throws {
        let json = """
        { "type": "FeatureCollection", "truncated": false, "features": [
          { "type": "Feature", "geometry": { "type": "Point", "coordinates": [15.9786, 45.8048] },
            "properties": { "id": 1, "globalId": "gt-st-1", "name": "Zagreb Glavni kolodvor", "stationType": "Station",
                            "primaryRouteType": "Train", "routeTypes": ["Train", "Tram", "Bus"] } },
          { "type": "Feature", "geometry": { "type": "Point", "coordinates": [16.0688, 45.7429] },
            "properties": { "id": 2, "name": "Zagreb Airport", "stationType": "Airport", "routeTypes": [] } },
          { "type": "Feature", "geometry": { "type": "Point", "coordinates": [15.9, 45.8] },
            "properties": { "id": 3, "name": "Only primary", "primaryRouteType": "Ferry" } },
          { "type": "Feature", "geometry": null, "properties": { "id": 4, "name": "No position" } }
        ] }
        """
        let wire = try decoder.decode(TransitGraphMapping.StationsGeoJsonWire.self, from: Data(json.utf8))
        let stops = TransitGraphMapping.mapStops(geoJson: wire)
        XCTAssertEqual(stops.map(\.stopId), ["1", "2", "3"])
        XCTAssertEqual(stops[0].routeTypes, ["Train", "Tram", "Bus"])
        XCTAssertEqual(stops[0].modes, ["RAIL", "TRAM", "BUS"])
        XCTAssertEqual(stops[0].globalId, "gt-st-1")
        XCTAssertEqual(stops[0].lat, 45.8048)
        XCTAssertEqual(stops[1].isAirport, true)
        XCTAssertNil(stops[1].routeTypes)
        XCTAssertEqual(stops[2].routeTypes, ["Ferry"], "the primary type stands in for a missing set")
        XCTAssertEqual(MapStation.group([stops[1]]).first?.stopFamilies, [.plane])
    }

    // MARK: Docks

    func testADockIsBikeColouredUnlessItHoldsScooters() {
        XCTAssertEqual(MapPalette.dock("bicycle"), MapPalette.swatch("Bicycle"))
        XCTAssertEqual(MapPalette.dock(nil), MapPalette.swatch("Bicycle"))
        XCTAssertEqual(MapPalette.dock("cargo_bicycle"), MapPalette.swatch("Bicycle"))
        XCTAssertEqual(MapPalette.dock("scooter_standing"), MapPalette.swatch("Scooter"))
        XCTAssertEqual(MapPalette.dock("scooter_seated"), MapPalette.swatch("Scooter"))
        XCTAssertEqual(MapPalette.dock("scooter"), MapPalette.swatch("Bicycle"), "only the two GBFS scooter dock kinds")
        XCTAssertEqual(MapPalette.dock("scooter_standing").text, "FFFFFF")
        XCTAssertEqual(MapPalette.dock("bicycle").text, "111111")
        XCTAssertEqual(MapPalette.freeVehicle("scooter"), MapPalette.swatch("Scooter"))
        XCTAssertEqual(MapPalette.dockRadius, 9)
        XCTAssertEqual(MapPalette.dockCountSize, 10)
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Trains without colours in their feed get their operator's own (5.12.2026: "die Farben der Züge stimmen nicht").
final class TrainBrandTests: XCTestCase {
    private struct Ride: RouteStyled {
        var mode = "SUBURBAN"
        var routeColor: String? = nil
        var routeTextColor: String? = nil
        var routeShortName: String?
        var displayName: String?
        var brandAgency: String? = "OEBB Personenverkehr AG Kundenservice"
        var brandTripId: String? = "20261205_10:12_at-Railway-Current-Reference-Data-2026_220.TA.1-S3-W-j26-1.55.H"
    }

    func testViennaSBahnIsBlueAndS45Green() {
        XCTAssertEqual(Ride(routeShortName: "S3").lineColors.background, TrainBrand.austrianSBahn)
        XCTAssertEqual(Ride(routeShortName: "S45").lineColors.background, TrainBrand.viennaS45)
        // The Austrian feed files some S-Bahn lines as REGIONAL_RAIL ("S2" at Wien Hbf).
        XCTAssertEqual(Ride(mode: "REGIONAL_RAIL", routeShortName: "S2").lineColors.background, TrainBrand.austrianSBahn)
    }

    func testRailjetIsOebbRedAndNightjetBlue() {
        XCTAssertEqual(Ride(mode: "HIGHSPEED_RAIL", routeShortName: "RJX 165").lineColors.background, TrainBrand.oebbRed)
        XCTAssertEqual(Ride(mode: "NIGHT_RAIL", routeShortName: "NJ 40466").lineColors.background, TrainBrand.nightjet)
        // Other ÖBB trains keep their tier colour.
        XCTAssertEqual(Ride(mode: "REGIONAL_RAIL", routeShortName: "REX 2514").lineColors.background, "17707F")
    }

    /// 12.12.2026: the Austrian feed for the 2027 timetable has no line colours; every U-Bahn line was purple.
    func testViennaUBahnKeepsItsColoursWithoutFeedColours() {
        let trip = "20261212_14:56_at-PTA-Eastern-Region-Flex-2026_426.T2.21-U1-j26-10.12.R"
        let expected = ["U1": "E3000F", "U2": "A862A4", "U3": "EF7C00", "U4": "319F49", "U6": "9D6830"]
        for (line, hex) in expected {
            XCTAssertEqual(Ride(mode: "SUBWAY", routeShortName: line, brandAgency: "Wiener Linien GmbH & Co KG", brandTripId: trip).lineColors.background, hex, line)
        }
        let wl = "Wiener Linien GmbH & Co KG"
        XCTAssertEqual(Ride(mode: "TRAM", routeShortName: "D", brandAgency: wl, brandTripId: trip).lineColors.background, "C00808")
        XCTAssertEqual(Ride(mode: "BUS", routeShortName: "13A", brandAgency: wl, brandTripId: trip).lineColors.background, "0A295D")
        XCTAssertEqual(Ride(mode: "BUS", routeShortName: "N25", brandAgency: wl, brandTripId: trip).lineColors.background, ModeStyle.defaultHex("BUS"))
        XCTAssertEqual(Ride(mode: "TRAM", routeShortName: "BB", brandAgency: "Wiener Lokalbahnen GmbH", brandTripId: trip).lineColors.background, "0A295D")
        XCTAssertEqual(Ride(mode: "TRAM", routeShortName: "1", brandAgency: "Salzburg Linien", brandTripId: trip).lineColors.background, ModeStyle.defaultHex("TRAM"))
        // A feed colour still wins, and a U-Bahn elsewhere keeps the usual fallback.
        XCTAssertEqual(Ride(mode: "SUBWAY", routeColor: "0065ae", routeShortName: "U6", brandTripId: trip).lineColors.background, "0065AE")
        XCTAssertEqual(Ride(mode: "SUBWAY", routeShortName: "U1", brandTripId: "20261212_10:12_de-DELFI_1").lineColors.background, ModeStyle.defaultHex("SUBWAY"))
    }

    func testFeedColourAlwaysWinsAndOthersUnchanged() {
        XCTAssertEqual(Ride(routeColor: "e3000f", routeShortName: "S3").lineColors.background, "E3000F")
        let german = Ride(routeShortName: "S1", brandAgency: "DB Regio AG", brandTripId: "20261205_10:12_de-DELFI_123")
        XCTAssertEqual(german.lineColors.background, TrainBrand.germanSBahn)
        let swiss = Ride(routeShortName: "S12", brandAgency: "SBB", brandTripId: "20261205_10:12_ch-opentransportdata_1")
        XCTAssertEqual(swiss.lineColors.background, ModeStyle.defaultHex("SUBURBAN"))
        XCTAssertNil(TrainBrand.hex(mode: "BUS", line: "S3", routeId: nil, tripId: nil, agency: "ÖBB-Postbus"))
    }

    func testCountryFromFeedIds() {
        XCTAssertEqual(TrainBrand.country(routeId: "at-Railway-Current-Reference-Data-2026_3-R44-N", tripId: nil), "at")
        XCTAssertEqual(TrainBrand.country(routeId: nil, tripId: "20261205_01:42_de-DELFI_x"), "de")
        XCTAssertNil(TrainBrand.country(routeId: "12345", tripId: nil))
        XCTAssertTrue(TrainBrand.isOebb("ÖBB-Personenverkehr AG"))
        XCTAssertTrue(TrainBrand.isSLine("S45"))
        XCTAssertFalse(TrainBrand.isSLine("SZ"))
        XCTAssertFalse(TrainBrand.isSLine("SBAHN"))
    }

    func testMapUsesTheSameColours() {
        let at = "20261205_10:12_at-Railway-Current-Reference-Data-2026_1"
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "SUBURBAN", tier: .city, line: "S45", tripId: at), TrainBrand.viennaS45)
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "SUBURBAN", tier: .detail, line: "S7", tripId: at), TrainBrand.austrianSBahn)
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "HIGHSPEED_RAIL", tier: .overview, line: "RJ 252", tripId: at), TrainBrand.oebbRed)
        // Trains of other countries without colours: their badge colour by tier, zoomed out and close in.
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "REGIONAL_RAIL", tier: .city, line: "R 5", tripId: "x_it-trenord_1"), "17707F")
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "REGIONAL_RAIL", tier: .detail, line: "IC 3037", tripId: "x_nl-ns_1"), "1D3F8F")
        XCTAssertEqual(LiveMap.colorHex("e3000f", mode: "SUBWAY", tier: .overview), "E3000F")
        XCTAssertNotEqual(LiveMap.colorHex(nil, mode: "TRAM", tier: .city, line: "S1", tripId: at), LiveMap.cityGreyHex,
                          "Dec 2026: trams keep their colour over a city")
    }

    /// #434: the live map has no operator; Vienna trams and city buses get their colours by area there.
    func testViennaNetworkOnTheLiveMapWithoutOperator() {
        let at = "20261221_10:12_at-PTA-Flex-2026_1"
        let karlsplatz = LatLon(lat: 48.2007, lon: 16.3700), graz = LatLon(lat: 47.0707, lon: 15.4395)
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "TRAM", tier: .detail, line: "D", tripId: at, at: karlsplatz), TrainBrand.viennaTram)
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "BUS", tier: .detail, line: "13A", tripId: at, at: karlsplatz), TrainBrand.viennaBus)
        XCTAssertNotEqual(LiveMap.colorHex(nil, mode: "BUS", tier: .detail, line: "200", tripId: at, at: karlsplatz), TrainBrand.viennaBus,
                          "regional bus of another operator")
        XCTAssertNotEqual(LiveMap.colorHex(nil, mode: "TRAM", tier: .detail, line: "1", tripId: at, at: graz), TrainBrand.viennaTram,
                          "Graz keeps the fallback until it has an official source")
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "TRAM", tier: .detail, line: "WLB", tripId: at, at: LatLon(lat: 48.0, lon: 16.23)),
                       TrainBrand.viennaBus, "Badner Bahn down to Baden")
        XCTAssertNotEqual(LiveMap.colorHex(nil, mode: "TRAM", tier: .detail, line: "D", tripId: "x_de-DELFI_1", at: karlsplatz),
                          TrainBrand.viennaTram, "only Austrian feeds")
        // With the operator named, as before.
        XCTAssertEqual(TrainBrand.cityNetwork(mode: "BUS", line: "N25", agency: "Wiener Linien"), nil)
        XCTAssertEqual(TrainBrand.cityNetwork(mode: "BUS", line: "200", agency: "Wiener Linien GmbH & Co KG"), TrainBrand.viennaBus)
    }

    /// #434: agency and line names as Transitous returns them on 02.01.2027, colours as the operators state them.
    func testLinzInnsbruckAndKlagenfurtHaveTheirOwnLineColours() {
        let linz = "20270104_08:00_at-Fahrplandaten-Linz-AG-Flex-2027_1", tirol = "20270104_08:00_at-Fahrplandaten-Verkehrsverbund-Tirol-Flex-2027_1"
        let carinthia = "20270104_08:00_at-PTA-Carinthia-Flex-2027_1"
        let cases: [(String, String, String, String, String)] = [
            ("TRAM", "1", "Linz Linien GmbH", linz, "E52F75"), ("TRAM", "50", "Linz Linien GmbH", linz, "008035"),
            ("TRAM", "N84", "Linz Linien GmbH", linz, "C40453"), ("BUS", "N83", "Linz Linien GmbH", linz, "0095DA"),
            ("BUS", "33a", "Linz Linien GmbH", linz, "D09DA4"), ("BUS", "192", "Linz Linien GmbH", linz, "E0B229"),
            ("TRAM", "1", "IVB und Stubaitalbahn GmbH", tirol, "EDACAF"), ("TRAM", "STB", "IVB und Stubaitalbahn GmbH", tirol, "640016"),
            ("FUNICULAR", "HBB", "IVB und Stubaitalbahn GmbH", tirol, "EE88BA"),
            ("BUS", "R", "IVB und Stubaitalbahn GmbH", tirol, "EE6700"), ("BUS", "A", "KMG Klagenfurt Mobil GmbH", carinthia, "1D724A"),
            ("BUS", "20", "KMG Klagenfurt Mobil GmbH", carinthia, "3491AC"),
        ]
        for (mode, line, agency, trip, hex) in cases {
            XCTAssertEqual(Ride(mode: mode, routeShortName: line, brandAgency: agency, brandTripId: trip).lineColors.background, hex, "\(agency) \(line)")
        }
        // Lines the operator's source does not name, other operators in the same feeds, and Salzburg stay neutral.
        for (line, agency) in [("999", "Linz Linien GmbH"), ("670", "Österreichische Postbus AG"), ("1", "Salzburg AG (OBus)"), ("1", "Albus")] {
            XCTAssertEqual(Ride(mode: "BUS", routeShortName: line, brandAgency: agency, brandTripId: linz).lineColors.background, ModeStyle.defaultHex("BUS"), agency)
        }
    }

    /// Graz: the 2027 feed has colours again (trams 939300, buses 008232); they win, nothing is added.
    func testGrazKeepsItsFeedColours() {
        let trip = "20270104_08:00_at-PTA-Styria-Flex-2027_1"
        XCTAssertEqual(Ride(mode: "TRAM", routeColor: "939300", routeTextColor: "ffffff", routeShortName: "1", brandAgency: "Graz Linien", brandTripId: trip).lineColors.background, "939300")
        XCTAssertNil(TrainBrand.cityNetwork(mode: "TRAM", line: "1", agency: "Graz Linien"))
    }

    func testEveryCityLineIsReadableOnItsColour() throws {
        for (line, hex) in Array(TrainBrand.linzLines) + Array(TrainBrand.innsbruckLines) + Array(TrainBrand.klagenfurtLines) {
            let pair = LineColors.resolve(routeColor: nil, routeTextColor: nil, fallback: hex)
            XCTAssertEqual(pair.background, hex, line)
            let bg = try XCTUnwrap(LineColors.RGB(hex: pair.background)), text = try XCTUnwrap(LineColors.RGB(hex: pair.text))
            XCTAssertGreaterThanOrEqual(LineColors.contrast(text, bg), LineColors.minimumOperatorContrast, line)
        }
    }

    func testCityLinesOnTheLiveMapWithoutOperator() {
        let at = "20270104_08:00_at-PTA-Flex-2027_1"
        let linz = LatLon(lat: 48.3040, lon: 14.2865), innsbruck = LatLon(lat: 47.2633, lon: 11.4008), klagenfurt = LatLon(lat: 46.6250, lon: 14.3050)
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "TRAM", tier: .detail, line: "3", tripId: at, at: linz), "A5027D")
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "BUS", tier: .detail, line: "C", tripId: at, at: innsbruck), "89CEEA")
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "BUS", tier: .detail, line: "C", tripId: at, at: klagenfurt), "E6331C")
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "BUS", tier: .detail, line: "670", tripId: at, at: linz),
                       LiveMap.colorHex(nil, mode: "BUS", tier: .detail, line: "670", tripId: at), "regional bus")
    }
}

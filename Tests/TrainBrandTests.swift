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
}

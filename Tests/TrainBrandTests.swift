// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Trains without colours in their feed get their operator's own (5.12.2026: "die Farben der Züge stimmen nicht").
/// Since 09.12.2026 these colours are no longer drawn: badges and lines take the map's colour by kind (`MapPalette`). The
/// brand table stays for later use, so its cases are checked on `ModeStyle.fallbackHex`.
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
        XCTAssertEqual(ModeStyle.fallbackHex(Ride(routeShortName: "S3")), TrainBrand.austrianSBahn)
        XCTAssertEqual(ModeStyle.fallbackHex(Ride(routeShortName: "S45")), TrainBrand.viennaS45)
        // The Austrian feed files some S-Bahn lines as REGIONAL_RAIL ("S2" at Wien Hbf).
        XCTAssertEqual(ModeStyle.fallbackHex(Ride(mode: "REGIONAL_RAIL", routeShortName: "S2")), TrainBrand.austrianSBahn)
    }

    func testRailjetIsOebbRedAndNightjetBlue() {
        XCTAssertEqual(ModeStyle.fallbackHex(Ride(mode: "HIGHSPEED_RAIL", routeShortName: "RJX 165")), TrainBrand.oebbRed)
        XCTAssertEqual(ModeStyle.fallbackHex(Ride(mode: "NIGHT_RAIL", routeShortName: "NJ 40466")), TrainBrand.nightjet)
        // Other ÖBB trains keep their tier colour.
        XCTAssertEqual(ModeStyle.fallbackHex(Ride(mode: "REGIONAL_RAIL", routeShortName: "REX 2514")), "17707F")
    }

    func testBrandsOnlyForTheirOwnTrains() {
        let german = Ride(routeShortName: "S1", brandAgency: "DB Regio AG", brandTripId: "20261205_10:12_de-DELFI_123")
        XCTAssertEqual(ModeStyle.fallbackHex(german), TrainBrand.germanSBahn)
        let swiss = Ride(routeShortName: "S12", brandAgency: "SBB", brandTripId: "20261205_10:12_ch-opentransportdata_1")
        XCTAssertEqual(ModeStyle.fallbackHex(swiss), ModeStyle.defaultHex("SUBURBAN"))
        XCTAssertNil(TrainBrand.hex(mode: "BUS", line: "S3", routeId: nil, tripId: nil, agency: "ÖBB-Postbus"))
    }

    /// 09.12.2026: a badge is the map's colour of its kind, whatever the feed or the operator says.
    func testBadgesTakeTheMapColourNotTheFeedsOrTheBrand() {
        let train = MapPalette.swatch("Train")
        XCTAssertEqual(Ride(routeColor: "e3000f", routeTextColor: "ffffff", routeShortName: "S3").lineColors,
                       LineColors.Pair(background: train.fill, text: train.text))
        XCTAssertEqual(Ride(routeShortName: "S45").lineColors.background, train.fill)
        XCTAssertEqual(Ride(mode: "HIGHSPEED_RAIL", routeShortName: "RJX 165").lineColors.background, train.fill)
        XCTAssertEqual(Ride(mode: "BUS", routeColor: "FFD800", routeShortName: "13A").lineColors.background, MapPalette.swatch("Bus").fill)
        XCTAssertEqual(Ride(mode: "OTHER", routeShortName: "X").paletteSwatch, MapPalette.fallback)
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

    /// The map's lines take the same colour as the badges: the kind's (09.12.2026).
    func testMapUsesTheSameColours() {
        let at = "20261205_10:12_at-Railway-Current-Reference-Data-2026_1"
        let train = MapPalette.swatch("Train").fill
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "SUBURBAN", tier: .city, line: "S45", tripId: at), train)
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "SUBURBAN", tier: .detail, line: "S7", tripId: at), train)
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "HIGHSPEED_RAIL", tier: .overview, line: "RJ 252", tripId: at), train)
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "REGIONAL_RAIL", tier: .city, line: "R 5", tripId: "x_it-trenord_1"), train)
        XCTAssertEqual(LiveMap.colorHex(nil, mode: "REGIONAL_RAIL", tier: .detail, line: "IC 3037", tripId: "x_nl-ns_1"), train)
        XCTAssertEqual(LiveMap.colorHex("e3000f", mode: "SUBWAY", tier: .overview), MapPalette.swatch("Subway").fill)
        XCTAssertNotEqual(LiveMap.colorHex(nil, mode: "TRAM", tier: .city, line: "S1", tripId: at), LiveMap.cityGreyHex,
                          "Dec 2026: trams keep their colour over a city")
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// The town in front of every stop of a trip is left out only where the whole trip stays there.
final class CityPrefixTests: XCTestCase {
    func testViennaTripDropsWien() {
        let names = ["Wien Kagraner Platz", "Wien Kagran", "Wien Alte Donau", "Wien Schwedenplatz"]
        let p = CityPrefix.common(names)
        XCTAssertEqual(p, "Wien")
        XCTAssertEqual(CityPrefix.short("Wien Kagran", prefix: p), "Kagran")
        XCTAssertEqual(CityPrefix.short("Wien Alte Donau", prefix: p), "Alte Donau")
    }

    func testGenericRestKeepsTown() {
        let p = CityPrefix.common(["Wien Hbf", "Wien Meidling"])
        XCTAssertEqual(p, "Wien")
        XCTAssertEqual(CityPrefix.short("Wien Hbf", prefix: p), "Wien Hbf")
        XCTAssertEqual(CityPrefix.short("Wien Meidling", prefix: p), "Meidling")
    }

    func testTripBetweenTownsKeepsNames() {
        XCTAssertNil(CityPrefix.common(["Wien Hbf", "St. Pölten Hbf", "Linz Hbf"]))
        XCTAssertNil(CityPrefix.common(["Unter-Meisling Ort", "Gföhl Hauptplatz"]))
    }

    func testWordBoundaryAndCommaForm() {
        XCTAssertNil(CityPrefix.common(["Wiener Neustadt Hbf", "Wien Meidling"]))
        let p = CityPrefix.common(["München, Marienplatz", "München, Odeonsplatz"])
        XCTAssertEqual(p, "München")
        XCTAssertEqual(CityPrefix.short("München, Marienplatz", prefix: p), "Marienplatz")
    }

    func testTwoWordTown() {
        XCTAssertEqual(CityPrefix.common(["Bad Vöslau Bahnhof", "Bad Vöslau Kurpark"]), "Bad Vöslau")
        XCTAssertEqual(CityPrefix.common(["St. Pölten Hbf", "St. Pölten Spratzern"]), "St. Pölten")
        XCTAssertNil(CityPrefix.common(["Bad Vöslau Bahnhof", "Bad Ischl Bahnhof"]))
    }
}

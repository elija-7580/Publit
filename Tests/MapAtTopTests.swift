// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// The map at the top of a list can be hidden and brought back (#510).
final class MapAtTopTests: XCTestCase {
    /// Nothing changes for people who never touched the key.
    func testMapIsShownUntilSomeoneHidesIt() {
        XCTAssertEqual(MapAtTop.slot(hasMap: true, shown: MapAtTop.defaultValue), .map)
    }

    func testHiddenMapLeavesTheKeyThatBringsItBack() {
        XCTAssertEqual(MapAtTop.slot(hasMap: true, shown: true), .map)
        XCTAssertEqual(MapAtTop.slot(hasMap: true, shown: false), .showKey)
    }

    /// Nearby with its own map switched off, or the list beside the big iPad map: no key either.
    func testScreenWithoutAMapGetsNoKey() {
        XCTAssertEqual(MapAtTop.slot(hasMap: false, shown: true), .none)
        XCTAssertEqual(MapAtTop.slot(hasMap: false, shown: false), .none)
    }

    func testChoiceIsSyncedLikeTheOtherMapSettings() {
        XCTAssertTrue(CloudSettings.keys.contains(MapAtTop.defaultsKey))
    }

    #if canImport(SwiftUI)
    func testSettingsSearchFindsIt() {
        XCTAssertTrue(SettingsCategory.search("map at the top") { $0 }.contains { $0.category == .map })
    }
    #endif
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

#if canImport(UIKit)
import XCTest
@testable import Publit

/// The guided tour rings only what is in view and scrolls its element clear of the bars
/// (feedback on build 162: a ring around the tab bar, cut off at the screen's edge).
final class TourLayoutTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 402, height: 874)
    private let phoneBar = TourLayout.tabBar(compact: true)

    func testOnAnIPadNothingIsKeptFreeForATabBar() {
        // The tab bar is at the top there: a row just above the home indicator is in full view.
        let pad = CGRect(x: 0, y: 0, width: 1024, height: 1366)
        let row = CGRect(x: 40, y: 1240, width: 600, height: 90)
        XCTAssertEqual(TourLayout.tabBar(compact: false), 0)
        XCTAssertEqual(TourLayout.spot(row, screen: pad, bottom: 20, tabBar: TourLayout.tabBar(compact: false)), row)
        XCTAssertNotEqual(TourLayout.spot(row, screen: pad, bottom: 20, tabBar: phoneBar), row)
    }

    func testAnElementInViewKeepsItsFrame() {
        let row = CGRect(x: 16, y: 300, width: 370, height: 80)
        XCTAssertEqual(TourLayout.spot(row, screen: screen, bottom: 34, tabBar: phoneBar), row)
    }

    func testAnElementUnderTheTabBarGetsNoRing() {
        // The nearest station below a long list of shortcuts: its top edge peeks out above the tab bar.
        let row = CGRect(x: 16, y: 770, width: 370, height: 180)
        XCTAssertNil(TourLayout.spot(row, screen: screen, bottom: 34, tabBar: phoneBar))
        XCTAssertNil(TourLayout.spot(CGRect(x: 16, y: -300, width: 370, height: 120), screen: screen, bottom: 34, tabBar: phoneBar))
        XCTAssertNil(TourLayout.spot(nil, screen: screen, bottom: 34, tabBar: phoneBar))
    }

    func testAPartlyHiddenElementIsRingedWhereItShows() throws {
        let row = CGRect(x: 16, y: 700, width: 370, height: 180)
        let spot = try XCTUnwrap(TourLayout.spot(row, screen: screen, bottom: 34, tabBar: phoneBar))
        XCTAssertEqual(spot.maxY, 874 - 34 - phoneBar)
        XCTAssertEqual(spot.minY, 700)
    }

    func testAKeyInTheNavigationBarCounts() {
        XCTAssertNotNil(TourLayout.spot(CGRect(x: 340, y: 60, width: 44, height: 44), screen: screen, bottom: 34, tabBar: phoneBar))
    }

    func testScrollsDownToAnElementBelow() {
        // Page 874 high, bars 100 above and 98 below, content 2000; the row sits at 900…1000.
        let y = TourLayout.offset(revealing: CGRect(x: 0, y: 900, width: 370, height: 100), offset: -100,
                                  height: 874, content: 2000, top: 100, bottom: 98)
        XCTAssertEqual(y, 1000 - 874 + 98 + TourLayout.margin)
    }

    func testScrollsUpToAnElementAbove() {
        // The row at 40 shows just below the top bar: 100 of bar and 16 of air above it.
        let y = TourLayout.offset(revealing: CGRect(x: 0, y: 40, width: 370, height: 120), offset: 600,
                                  height: 874, content: 2000, top: 100, bottom: 98)
        XCTAssertEqual(y, 40 - 100 - TourLayout.margin)
    }

    func testNeverScrollsPastTheTopOfThePage() {
        let y = TourLayout.offset(revealing: CGRect(x: 0, y: 5, width: 370, height: 120), offset: 600,
                                  height: 874, content: 2000, top: 100, bottom: 98)
        XCTAssertEqual(y, -100)
    }

    func testLeavesAnElementInViewAlone() {
        XCTAssertNil(TourLayout.offset(revealing: CGRect(x: 0, y: 300, width: 370, height: 100), offset: -100,
                                       height: 874, content: 2000, top: 100, bottom: 98))
    }

    func testAPageThatCannotScrollStays() {
        XCTAssertNil(TourLayout.offset(revealing: CGRect(x: 0, y: 900, width: 370, height: 100), offset: -100,
                                       height: 874, content: 500, top: 100, bottom: 98))
    }

    func testStopsAtTheEndOfThePage() {
        let y = TourLayout.offset(revealing: CGRect(x: 0, y: 1950, width: 370, height: 100), offset: 0,
                                  height: 874, content: 2000, top: 100, bottom: 98)
        XCTAssertEqual(y, 2000 - 874 + 98)
    }
}
#endif

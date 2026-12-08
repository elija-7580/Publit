// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
// The tour is part of the iOS app, not of the core that SwiftPM builds on Linux.
#if canImport(UIKit)
import XCTest
@testable import Publit

/// The guided tour follows the five tabs: every step opens one of them, and the tour ends on its last step.
final class TourStepsTests: XCTestCase {
    func testEveryStepOpensOneOfTheFiveTabs() {
        let allowed: Set<AppTab> = [.home, .trips, .map, .tickets, .profile]
        for step in TourStep.all {
            if let tab = step.tab {
                XCTAssertTrue(allowed.contains(tab), "step \(step.id) opens a tab that is not one of the five")
            }
        }
    }

    func testTheTourCoversHomeMapAndTickets() {
        let tabs = Set(TourStep.all.compactMap(\.tab))
        XCTAssertTrue(tabs.contains(.home))
        XCTAssertTrue(tabs.contains(.map))
        XCTAssertTrue(tabs.contains(.tickets))
    }

    /// Home shows only alerts, saved stops and nearby stops: its steps point at the departures alone, and "Where to?"
    /// is searched on the map.
    func testHomeStepsPointOnlyAtWhatHomeShows() {
        let homeTargets = TourStep.all.filter { $0.tab == .home }.compactMap(\.target)
        XCTAssertTrue(homeTargets.allSatisfy { $0 == .departures }, "Home has no \(homeTargets) any more")
        let whereTo = TourStep.all.first { $0.id == "whereTo" }
        XCTAssertEqual(whereTo?.tab, .map)
        XCTAssertEqual(whereTo?.target, .stationMap)
    }

    func testTheTourEndsOnItsLastStep() {
        XCTAssertEqual(TourStep.all.last?.id, "done")
        XCTAssertEqual(Set(TourStep.all.map(\.id)).count, TourStep.all.count, "step ids are unique")
    }
}
#endif

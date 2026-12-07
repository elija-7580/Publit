// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
// The tour is part of the iOS app, not of the core that SwiftPM builds on Linux.
#if canImport(UIKit)
import XCTest
@testable import Publit

/// #301 (wish #44): with the Tickets tab switched off, the tour leaves its Tickets step out instead
/// of bringing the tab back.
final class TourStepsTests: XCTestCase {
    func testTheTourSkipsTicketsWhileTheTabIsOff() {
        let without = TourStep.steps(showsTickets: false)
        XCTAssertFalse(without.contains { $0.tab == .tickets })
        XCTAssertEqual(without.count, TourStep.all.count - 1)
        // Everything else stays, in the same order, and the tour still ends on the last step.
        XCTAssertEqual(without.map(\.id), TourStep.all.map(\.id).filter { $0 != "tickets" })
        XCTAssertEqual(without.last?.id, "done")
    }

    func testTheTourKeepsTicketsWhileTheTabIsOn() {
        XCTAssertEqual(TourStep.steps(showsTickets: true), TourStep.all)
        XCTAssertTrue(TourStep.all.contains { $0.tab == .tickets })
    }
}
#endif

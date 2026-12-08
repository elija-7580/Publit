// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import XCTest
@testable import Publit

/// Home's alerts for saved stops and usual-route cards, and the Trips link from a dated journey to its device trip.
final class StopAlertsAndCardsTests: XCTestCase {
    private func group(_ id: String, _ name: String, _ texts: [String?], url: String? = nil) -> StopNoticeGroup {
        let items = texts.map { StopNotice(header: $0, description: nil, level: nil, noticeUrl: url, ai: nil) }
        return StopNoticeGroup(operatorGlobalId: id, operatorName: name, officialName: nil, items: items)
    }

    func testTheAlertsSectionShowsOnlyWhenASavedStopHasANotice() {
        XCTAssertFalse(HomeRules.visible(HomeInput()).contains(.stopAlerts))
        let input = HomeInput(stopAlertCount: 1)
        XCTAssertEqual(HomeRules.visible(input).first, .stopAlerts)
    }

    func testNoticesAreGroupedPerAgencyInTheOrderSeen() {
        let perStop = [
            [group("gt-a", "Alpha", ["Works"]), group("gt-b", "Beta", [nil])],
            [group("gt-b", "Beta", ["Detour"]), group("gt-a", "Alpha", ["Works", "Strike"])],
        ]
        let groups = StopNotices.byAgency(perStop)
        XCTAssertEqual(groups.map(\.operatorGlobalId), ["gt-a", "gt-b"])
        XCTAssertEqual(groups[0].notices.compactMap(\.text), ["Works", "Strike"], "a notice of two stops is shown once")
        XCTAssertEqual(groups[1].notices.compactMap(\.text), ["Detour"], "a notice without text is left out")
    }

    func testNoAlertsWhenNoGroupHasText() {
        XCTAssertTrue(StopNotices.byAgency([[group("gt-a", "Alpha", [nil, "  "])]]).isEmpty)
        XCTAssertTrue(StopNotices.byAgency([]).isEmpty)
    }

    func testAUsualRouteIsCheckedWhenNeverCheckedOrWhenTheCheckIsThreeMinutesOld() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(HomeRules.usualRouteNeedsCheck(checkedAt: nil, now: now))
        XCTAssertFalse(HomeRules.usualRouteNeedsCheck(checkedAt: now.addingTimeInterval(-179), now: now))
        XCTAssertTrue(HomeRules.usualRouteNeedsCheck(checkedAt: now.addingTimeInterval(-180), now: now))
    }

    func testADatedJourneyOpensTheDeviceTripWithItsClientId() {
        let device = "6F9619FF-8B86-D011-B42D-00C04FC964FF"
        let lower = device.lowercased()
        XCTAssertEqual(TripsRules.deviceTripId(clientId: lower, among: ["other", device]), device)
        XCTAssertNil(TripsRules.deviceTripId(clientId: "not-a-uuid", among: [device]))
        XCTAssertNil(TripsRules.deviceTripId(clientId: nil, among: [device]))
        XCTAssertNil(TripsRules.deviceTripId(clientId: lower, among: ["saved-trip"]), "no device trip: the prices open instead")
    }
}

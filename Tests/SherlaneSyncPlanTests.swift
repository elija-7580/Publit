// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// The three-way plan behind the Sherlane account sync: saved trips, favourite stops and usual routes.
final class SherlaneSyncPlanTests: XCTestCase {
    func testFirstSignInUploadsWhatTheAccountLacksAndDownloadsTheRest() {
        let plan = SherlaneSyncPlan.plan(local: ["a", "b"], server: ["10"], state: SherlaneSyncState())
        XCTAssertEqual(plan.create, ["a", "b"])
        XCTAssertEqual(plan.adopt, ["10"])
        XCTAssertTrue(plan.deleteLocal.isEmpty)
        XCTAssertTrue(plan.deleteRemote.isEmpty)
    }

    func testLinkedOnBothSidesIsKept() {
        let state = SherlaneSyncState(links: ["a": "10"], base: ["10"])
        let plan = SherlaneSyncPlan.plan(local: ["a"], server: ["10"], state: state)
        XCTAssertEqual(plan.kept, ["a"])
        XCTAssertTrue(plan.create.isEmpty)
        XCTAssertTrue(plan.adopt.isEmpty)
    }

    func testDeletedOnAnotherPhoneIsDeletedHere() {
        let state = SherlaneSyncState(links: ["a": "10"], base: ["10"])
        let plan = SherlaneSyncPlan.plan(local: ["a"], server: [], state: state)
        XCTAssertEqual(plan.deleteLocal, ["a"])
        XCTAssertTrue(plan.create.isEmpty)
    }

    func testDeletedHereIsDeletedOnTheAccount() {
        let state = SherlaneSyncState(links: ["a": "10"], base: ["10"])
        let plan = SherlaneSyncPlan.plan(local: [], server: ["10"], state: state)
        XCTAssertEqual(plan.deleteRemote, ["10"])
        XCTAssertTrue(plan.adopt.isEmpty)
    }

    func testALinkTheAccountNeverConfirmedIsMadeAgain() {
        // Signed in to another account: the old link names a row this account does not have and never had.
        let state = SherlaneSyncState(links: ["a": "99"], base: [])
        let plan = SherlaneSyncPlan.plan(local: ["a"], server: [], state: state)
        XCTAssertEqual(plan.create, ["a"])
        XCTAssertTrue(plan.deleteLocal.isEmpty)
    }

    func testLimitCapsBothSidesAndCountsWhatDidNotFit() {
        // Nine on the account, three new here: only one fits up; nine come down to three here: seven fit.
        let server = (1...9).map(String.init)
        let plan = SherlaneSyncPlan.plan(local: ["a", "b", "c"], server: server, state: SherlaneSyncState(), limit: 10)
        XCTAssertEqual(plan.create, ["a"])
        XCTAssertEqual(plan.adopt.count, 7)
        XCTAssertEqual(plan.overLimit, 2 + 2)
    }

    func testRepeatedIdsCountOnce() {
        let plan = SherlaneSyncPlan.plan(local: ["a", "a"], server: ["1", "1"], state: SherlaneSyncState())
        XCTAssertEqual(plan.create, ["a"])
        XCTAssertEqual(plan.adopt, ["1"])
    }

    func testUUIDKeyIsLowerCaseAndRefusesOtherIds() {
        XCTAssertEqual(SherlaneSyncPlan.uuidKey("6F9619FF-8B86-D011-B42D-00C04FC964FF"), "6f9619ff-8b86-d011-b42d-00c04fc964ff")
        XCTAssertNil(SherlaneSyncPlan.uuidKey("trip-1"))
        XCTAssertNil(SherlaneSyncPlan.uuidKey(nil))
    }
}

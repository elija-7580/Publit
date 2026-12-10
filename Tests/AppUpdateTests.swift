// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
import Foundation
@testable import Publit

/// The update prompt (`GET app/version`): which verdict a build gets, when the check is due, and what the answer reads.
final class AppUpdateTests: XCTestCase {
    private func info(latest: Int, minimum: Int, url: String? = nil, messages: [String: String]? = nil) -> AppVersionInfo {
        AppVersionInfo(platform: "iOS", latestBuild: latest, minimumBuild: minimum, latestVersion: "1.5", storeUrl: url,
                       channel: "appstore", messages: messages)
    }

    func testABuildBelowTheMinimumIsBlocked() {
        XCTAssertEqual(AppUpdateRules.verdict(currentBuild: 150, info: info(latest: 160, minimum: 155), offeredBuild: nil), .required)
        // A dismissed or already shown note never hides the block.
        XCTAssertEqual(AppUpdateRules.verdict(currentBuild: 150, info: info(latest: 160, minimum: 155), offeredBuild: 160), .required)
        // A minimum alone (a store channel with no latest build) blocks too.
        XCTAssertEqual(AppUpdateRules.verdict(currentBuild: 150, info: info(latest: 0, minimum: 151), offeredBuild: nil), .required)
    }

    func testABuildBelowTheLatestGetsTheNoteOncePerVersion() {
        XCTAssertEqual(AppUpdateRules.verdict(currentBuild: 156, info: info(latest: 160, minimum: 100), offeredBuild: nil), .offer(build: 160))
        XCTAssertEqual(AppUpdateRules.verdict(currentBuild: 156, info: info(latest: 160, minimum: 100), offeredBuild: 158), .offer(build: 160))
        XCTAssertEqual(AppUpdateRules.verdict(currentBuild: 156, info: info(latest: 160, minimum: 100), offeredBuild: 160), AppUpdateVerdict.none)
        // A newer build than the one offered is offered again.
        XCTAssertEqual(AppUpdateRules.verdict(currentBuild: 156, info: info(latest: 161, minimum: 100), offeredBuild: 160), .offer(build: 161))
    }

    func testTheCurrentBuildSeesNothing() {
        XCTAssertEqual(AppUpdateRules.verdict(currentBuild: 160, info: info(latest: 160, minimum: 150), offeredBuild: nil), AppUpdateVerdict.none)
        XCTAssertEqual(AppUpdateRules.verdict(currentBuild: 170, info: info(latest: 160, minimum: 150), offeredBuild: nil), AppUpdateVerdict.none)
        XCTAssertEqual(AppUpdateRules.verdict(currentBuild: 160, info: info(latest: 0, minimum: 0), offeredBuild: nil), AppUpdateVerdict.none)
    }

    func testAFailedCheckShowsNothingAndNeverBlocks() {
        XCTAssertEqual(AppUpdateRules.verdict(currentBuild: 1, info: nil, offeredBuild: nil), AppUpdateVerdict.none)
        // An unreadable build number of this app blocks nothing either.
        XCTAssertEqual(AppUpdateRules.verdict(currentBuild: 0, info: info(latest: 160, minimum: 155), offeredBuild: nil), AppUpdateVerdict.none)
    }

    func testTheCheckIsMadeAtMostOnceADay() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(AppUpdateRules.isDue(lastCheck: nil, now: now, lastWasRequired: false))
        XCTAssertFalse(AppUpdateRules.isDue(lastCheck: now.addingTimeInterval(-3600), now: now, lastWasRequired: false))
        XCTAssertFalse(AppUpdateRules.isDue(lastCheck: now.addingTimeInterval(-23.9 * 3600), now: now, lastWasRequired: false))
        XCTAssertTrue(AppUpdateRules.isDue(lastCheck: now.addingTimeInterval(-24 * 3600), now: now, lastWasRequired: false))
        // A blocked build asks again at every launch, so it is let go as soon as the minimum is lowered.
        XCTAssertTrue(AppUpdateRules.isDue(lastCheck: now.addingTimeInterval(-60), now: now, lastWasRequired: true))
        // A last check in the future (the clock moved) is due, not fresh for a long time.
        XCTAssertTrue(AppUpdateRules.isDue(lastCheck: now.addingTimeInterval(3600), now: now, lastWasRequired: false))
    }

    func testTheAnswerIsReadAsTheServerWritesIt() throws {
        let json = """
        { "platform": "iOS", "latestBuild": 160, "minimumBuild": 150, "latestVersion": "1.5",
          "storeUrl": "https://apps.apple.com/app/id1", "channel": "appstore", "messages": { "de": "Bitte aktualisieren." } }
        """
        let decoded = try APITransport.decode(AppVersionInfo.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.latestBuild, 160)
        XCTAssertEqual(decoded.minimumBuild, 150)
        XCTAssertEqual(decoded.message(for: "de"), "Bitte aktualisieren.")
        XCTAssertEqual(decoded.message(for: "de-AT"), "Bitte aktualisieren.")
        XCTAssertNil(decoded.message(for: "fr"), "a language with no entry has no message")
        XCTAssertEqual(AppUpdateRules.storeURL(decoded).absoluteString, "https://apps.apple.com/app/id1")
        // A link that is not https is never opened; the App Store listing is.
        XCTAssertEqual(AppUpdateRules.storeURL(info(latest: 1, minimum: 0, url: "http://example.org")), AppUpdateRules.appStoreURL)
        XCTAssertEqual(AppUpdateRules.storeURL(nil), AppUpdateRules.appStoreURL)
    }

    func testTheQueryNamesPlatformAndChannel() {
        XCTAssertEqual(AppVersionService.query(), [URLQueryItem(name: "platform", value: "ios"), URLQueryItem(name: "channel", value: "appstore")])
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// The live trip at a glance: the platform on the stage card and how fresh the times are.
final class LiveGlanceTests: XCTestCase {
    /// Munich: walk → U (Hbf, platform 56) → change walk at Odeonsplatz → U (platform 51) → walk.
    private func munich(track: String? = nil) throws -> Itinerary {
        let res = try TransitousClient.makeDecoder().decode(PlanResponse.self, from: Fixtures.data("plan_walk_steps"))
        let it = try XCTUnwrap(res.itineraries.first)
        guard let track else { return it }
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONFile<Itinerary>.encoder.encode(it)) as? [String: Any])
        var legs = try XCTUnwrap(json["legs"] as? [[String: Any]])
        var from = try XCTUnwrap(legs[3]["from"] as? [String: Any])
        from["track"] = track
        legs[3]["from"] = from
        json["legs"] = legs
        return try TransitousClient.makeDecoder().decode(Itinerary.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func testPlatformForEachStage() throws {
        let it = try munich()
        // Walking to the first ride: where it leaves.
        XCTAssertEqual(LiveGlance.platform(GuideStep(kind: .walk, legIndex: 0), in: it)?.text, "56")
        XCTAssertEqual(LiveGlance.platform(GuideStep(kind: .wait, legIndex: 1), in: it)?.text, "56")
        // On the ride: where it arrives.
        XCTAssertEqual(LiveGlance.platform(GuideStep(kind: .ride, legIndex: 1), in: it)?.text, "54")
        // The change walk: the next ride's platform.
        XCTAssertEqual(LiveGlance.platform(GuideStep(kind: .walk, legIndex: 2), in: it)?.text, "51")
        XCTAssertEqual(LiveGlance.platform(GuideStep(kind: .wait, legIndex: 3), in: it)?.changed, false)
        // The last walk has no ride ahead, arriving has no platform.
        XCTAssertNil(LiveGlance.platform(GuideStep(kind: .walk, legIndex: 4), in: it))
        XCTAssertNil(LiveGlance.platform(GuideStep(kind: .arrive, legIndex: 4), in: it))
    }

    func testChangedPlatformIsMarked() throws {
        let it = try munich(track: "52")
        let p = try XCTUnwrap(LiveGlance.platform(GuideStep(kind: .wait, legIndex: 3), in: it))
        XCTAssertEqual(p.text, "52")
        XCTAssertTrue(p.changed)
    }

    func testFreshness() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let saved = now.addingTimeInterval(-3600)
        func f(_ age: TimeInterval?, failed: TimeInterval? = nil, live: Bool = true) -> LiveGlance.Freshness {
            LiveGlance.freshness(refreshedAt: age.map { now.addingTimeInterval(-$0) }, savedAt: saved,
                                 failedAt: failed.map { now.addingTimeInterval(-$0) }, hasLiveTimes: live, now: now)
        }
        XCTAssertEqual(f(10), .live(minutes: 0))
        XCTAssertEqual(f(130), .live(minutes: 2))
        XCTAssertEqual(f(10, live: false), .timetable)
        // Too old: the time it is as of, in orange.
        XCTAssertEqual(f(200), .stale(since: now.addingTimeInterval(-200)))
        XCTAssertTrue(f(200).isProblem)
        // Never loaded since saving: as of saving.
        XCTAssertEqual(f(nil), .stale(since: saved))
        // A failed load counts once the times are a minute old.
        XCTAssertEqual(f(40, failed: 5), .live(minutes: 0))
        XCTAssertEqual(f(90, failed: 5), .offline(since: now.addingTimeInterval(-90)))
        // A failure before the last good load is over.
        XCTAssertEqual(f(90, failed: 120), .live(minutes: 1))
    }
}

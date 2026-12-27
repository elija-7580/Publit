import XCTest
@testable import Publit

/// The interactive "What's new" story after a bigger update.
final class ReleaseStoryTests: XCTestCase {
    func testShownWhenItsBuildsWereNotSeen() {
        XCTAssertEqual(ReleaseStory.story(seen: 65, current: 85)?.version, "0.1.1", "from the App Store version 0.1.0")
        XCTAssertEqual(ReleaseStory.story(seen: 84, current: 85)?.version, "0.1.1", "testers on the build before")
        XCTAssertEqual(ReleaseStory.story(seen: 85, current: 117)?.version, "1.2", "from the App Store version 0.1.1")
        XCTAssertEqual(ReleaseStory.story(seen: 116, current: 117)?.version, "1.2", "testers on build 116")
        XCTAssertEqual(ReleaseStory.story(seen: 117, current: 118)?.version, "1.2", "testers on build 117")
        XCTAssertEqual(ReleaseStory.story(seen: 118, current: 119)?.version, "1.2", "testers on build 118")
        XCTAssertEqual(ReleaseStory.story(seen: 124, current: 125)?.version, "1.2", "testers on build 124")
        XCTAssertEqual(ReleaseStory.story(seen: 30, current: 117)?.version, "1.2", "the newest story wins")
        XCTAssertEqual(ReleaseStory.story(seen: 126, current: 152)?.version, "1.3", "from the App Store version 1.2")
        XCTAssertEqual(ReleaseStory.story(seen: 146, current: 147)?.version, "1.3", "testers on build 146")
        XCTAssertEqual(ReleaseStory.story(seen: 85, current: 152)?.version, "1.3", "the newest story wins")
    }

    func testNotShownWhenSeenOrDowngraded() {
        let latest = ReleaseStory.all.map(\.lastBuild).max() ?? 0
        XCTAssertNil(ReleaseStory.story(seen: latest, current: latest), "same build")
        XCTAssertNil(ReleaseStory.story(seen: latest + 1, current: latest), "downgrade")
    }

    func testNotShownForBuildsBeforeTheStory() {
        XCTAssertNil(ReleaseStory.story(seen: 10, current: 60), "an old build never gets a later story")
    }

    func testStaysShortAndConsistent() {
        for story in ReleaseStory.all {
            XCTAssertLessThanOrEqual(story.firstBuild, story.lastBuild)
            XCTAssertTrue((3...6).contains(story.cards.count), "\(story.version): 3 to 6 feature cards")
            XCTAssertLessThanOrEqual(story.fixes.count, 12, "\(story.version): the fixes page stays short")
            XCTAssertGreaterThanOrEqual(story.fixCount, story.fixes.count)
            XCTAssertLessThanOrEqual(story.alsoNew.count, 6, "\(story.version): \"Also new\" stays short")
            XCTAssertEqual(story.newCount, story.cards.count + story.alsoNew.count)
            XCTAssertEqual(Set(story.cards.map(\.id)).count, story.cards.count, "card ids are unique")
            for card in story.cards {
                XCTAssertLessThanOrEqual(card.title.split(separator: " ").count, 6, "\(card.id): short title")
            }
        }
    }

    /// Concept "Update-Screen": at most five feature cards; picked up nearby shows the live map.
    func testStoryOfVersion12() throws {
        let story = try XCTUnwrap(ReleaseStory.all.first { $0.version == "1.2" })
        XCTAssertLessThanOrEqual(story.cards.count, 5)
        XCTAssertGreaterThanOrEqual(story.lastBuild, 125)
        let nearby = try XCTUnwrap(story.cards.first { $0.id == "anywhere-nearby" })
        guard case .liveRadius = nearby.demo else { return XCTFail("Picked up nearby shows the live map") }
    }

    /// 1.3 covers all its TestFlight builds and follows 1.2 without a gap; five cards, each a feature
    /// 1.2 did not have (Elijá 20.12.2026: only the new features), offline timetables first (27.12.2026).
    func testCurrentStory() throws {
        let story = try XCTUnwrap(ReleaseStory.all.first)
        XCTAssertEqual(story.version, "1.3")
        XCTAssertEqual(story.cards.count, 5)
        let previous = try XCTUnwrap(ReleaseStory.all.dropFirst().first)
        XCTAssertEqual(story.firstBuild, previous.lastBuild + 1)
        XCTAssertGreaterThanOrEqual(story.lastBuild, 187)
        XCTAssertEqual(story.cards.map(\.id), ["offline", "commute", "flight", "reroute", "statistics"])
        XCTAssertEqual(story.newCount, 11)
        let commute = try XCTUnwrap(story.cards.first { $0.id == "commute" })
        XCTAssertEqual(commute.demo, .commute)
        let offline = try XCTUnwrap(story.cards.first)
        XCTAssertEqual(offline.demo, .offline)
        XCTAssertEqual(offline.target, .plan)
        XCTAssertEqual(story.cards.first { $0.id == "flight" }?.demo, .flight)
    }

    func testNewestFirst() {
        let builds = ReleaseStory.all.map(\.lastBuild)
        XCTAssertEqual(builds, builds.sorted(by: >))
    }
}

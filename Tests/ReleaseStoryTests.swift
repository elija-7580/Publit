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
        XCTAssertEqual(ReleaseStory.story(seen: 126, current: 148)?.version, "1.4", "from the App Store version 1.2")
        XCTAssertEqual(ReleaseStory.story(seen: 146, current: 147)?.version, "1.4", "testers on build 146")
        XCTAssertEqual(ReleaseStory.story(seen: 85, current: 148)?.version, "1.4", "the newest story wins")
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

    /// 1.4 covers the TestFlight builds of 1.3 and 1.4 and follows 1.2 without a gap; five cards, plan in
    /// sections with a night on the way.
    func testCurrentStory() throws {
        let story = try XCTUnwrap(ReleaseStory.all.first)
        XCTAssertEqual(story.version, "1.4")
        XCTAssertEqual(story.cards.count, 5)
        let previous = try XCTUnwrap(ReleaseStory.all.dropFirst().first)
        XCTAssertEqual(story.firstBuild, previous.lastBuild + 1)
        XCTAssertEqual(story.cards.map(\.id), ["live-tiles", "route-tiles", "city-buses", "plan-sections", "line-colours"])
        let sections = try XCTUnwrap(story.cards.first { $0.id == "plan-sections" })
        guard case .sections(let stops, let rides, let overnight, _) = sections.demo else {
            return XCTFail("Plan in sections shows the sections demo")
        }
        XCTAssertEqual(rides.count, stops.count - 1, "one ride per section")
        let night = try XCTUnwrap(overnight, "a night on the way")
        XCTAssertTrue(stops.indices.dropFirst().dropLast().contains(night), "the night is at a stop in between")
    }

    func testNewestFirst() {
        let builds = ReleaseStory.all.map(\.lastBuild)
        XCTAssertEqual(builds, builds.sorted(by: >))
    }
}

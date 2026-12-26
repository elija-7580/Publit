import XCTest
@testable import Publit

/// The short note after an update.
final class WhatsNewTests: XCTestCase {
    func testShowsItemsOfNewerBuildsOnly() {
        let latest = WhatsNew.entries.map(\.build).max() ?? 0
        XCTAssertFalse(WhatsNew.items(seen: latest - 1, current: latest).isEmpty)
        XCTAssertTrue(WhatsNew.items(seen: latest, current: latest).isEmpty, "same build: nothing new")
        XCTAssertTrue(WhatsNew.items(seen: latest + 1, current: latest).isEmpty, "downgrade: nothing")
    }

    func testStaysShort() {
        for entry in WhatsNew.entries {
            XCTAssertLessThanOrEqual(entry.items.count, 3, "build \(entry.build): at most three items")
        }
        XCTAssertLessThanOrEqual(WhatsNew.items(seen: 0, current: Int.max).count, 4)
    }

    func testEntriesAreNewestFirstAndUnique() {
        let builds = WhatsNew.entries.map(\.build)
        XCTAssertEqual(builds, builds.sorted(by: >))
        XCTAssertEqual(Set(builds).count, builds.count)
    }
}

/// `ReleaseNotes.json` (#138): one file for the update screen, Android, the watch and the store text.
final class ReleaseNotesFileTests: XCTestCase {
    static let languages = ["en", "de", "cs", "el", "es", "fr", "hu", "it", "nl", "pl", "pt-PT", "ro", "sv", "tr", "uk", "hr", "sl", "bg", "zh-Hans", "zh-Hant", "ja", "ko", "ar", "th"]
    /// App languages added later are required from this build on (as in scripts/release_notes.py).
    static let languagesSince = ["hr": 165, "sl": 165, "bg": 165, "zh-Hans": 182, "zh-Hant": 182, "ja": 182, "ko": 182, "ar": 182, "th": 182]

    func testFileIsValidAndEveryItemHasEveryLanguage() {
        let notes = ReleaseNotes.load()
        XCTAssertFalse(notes.entries.isEmpty, "ReleaseNotes.json is bundled and decodes")
        for entry in notes.entries {
            for item in entry.items {
                XCTAssertFalse(item.symbol.isEmpty)
                for language in Self.languages where entry.build >= Self.languagesSince[language, default: 0] {
                    XCTAssertFalse((item.title[language] ?? "").isEmpty, "build \(entry.build) title: \(language) missing")
                    XCTAssertFalse((item.text[language] ?? "").isEmpty, "build \(entry.build) text: \(language) missing")
                }
            }
            if let notes = entry.notes {
                XCTAssertEqual(notes["en"]?.count, notes["de"]?.count, "build \(entry.build): English and German notes match")
            }
        }
    }

    func testTheCurrentBuildHasAnEntryWithReleaseNotes() throws {
        #if SWIFT_PACKAGE
        // SwiftPM has no app bundle. Use the same build number XcodeGen puts in Info.plist.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let project = try String(contentsOf: root.appendingPathComponent("project.yml"), encoding: .utf8)
        let setting = try XCTUnwrap(project.split(separator: "\n").first {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("CURRENT_PROJECT_VERSION:")
        })
        let current = try XCTUnwrap(Int(setting.split(separator: ":").last.map { $0.filter { $0.isNumber } } ?? ""))
        #else
        let current = try XCTUnwrap(Int(AppInfo.build))
        #endif
        let entry = try XCTUnwrap(ReleaseNotes.load().entries.first { $0.build == current }, "an entry for build \(current)")
        XCTAssertFalse(entry.notes?["en"]?.isEmpty ?? true)
        XCTAssertFalse(entry.notes?["de"]?.isEmpty ?? true)
    }

    func testPicksTheAppLanguageWithFallbacks() {
        let texts = ["en": "Hello", "de": "Hallo", "pt-PT": "Olá"]
        XCTAssertEqual(ReleaseNotes.pick(texts, languages: ["de"]), "Hallo")
        XCTAssertEqual(ReleaseNotes.pick(texts, languages: ["de-AT"]), "Hallo")
        XCTAssertEqual(ReleaseNotes.pick(texts, languages: ["pt-BR"]), "Olá")
        XCTAssertEqual(ReleaseNotes.pick(texts, languages: ["ja"]), "Hello")
    }

    func testEarlierEntriesWereCarriedOver() {
        let builds = Set(WhatsNew.entries.map(\.build))
        XCTAssertTrue([81, 85, 111, 113].allSatisfy(builds.contains), "the entries written in Swift before #138 are all there")
    }
}

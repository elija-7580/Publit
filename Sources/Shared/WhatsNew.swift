import Foundation

/// The short "What's new" note after an update. Each build that changes something for users adds one
/// entry to `Sources/Shared/ReleaseNotes.json` (see CLAUDE.md): at most three items, a few words each,
/// in every app language.
struct WhatsNewItem: Hashable, Sendable {
    let symbol: String
    /// Already in the app's language.
    let title: String
    let text: String
}

struct WhatsNewEntry: Sendable {
    let build: Int
    let items: [WhatsNewItem]
}

enum WhatsNew {
    /// Last build whose note was shown (or skipped on a fresh install).
    static let seenKey = "whatsNewBuild"

    /// Newest first. Read from `ReleaseNotes.json` (#138), the one file that also feeds Android,
    /// the Apple Watch and the store text (`scripts/release_notes.py`).
    static let entries: [WhatsNewEntry] = ReleaseNotes.load().entries.map { entry in
        WhatsNewEntry(build: entry.build, items: entry.items.map {
            WhatsNewItem(symbol: $0.symbol, title: ReleaseNotes.pick($0.title), text: ReleaseNotes.pick($0.text))
        })
    }

    /// What to show when `current` starts after `seen`: the items of every newer build, newest first,
    /// at most `limit`. Empty on a fresh install (seen == nil is handled by the caller) or when nothing changed.
    static func items(seen: Int, current: Int, limit: Int = 4) -> [WhatsNewItem] {
        guard current > seen else { return [] }
        let newer = entries.filter { $0.build > seen && $0.build <= current }.sorted { $0.build > $1.build }
        return Array(newer.flatMap(\.items).prefix(limit))
    }
}

/// `ReleaseNotes.json`: per build the "What's new" items in every app language, and for a release
/// the full list of changes in English and German (store text, changelog on publit.eu).
struct ReleaseNotes: Decodable, Sendable {
    struct Item: Decodable, Sendable {
        let symbol: String
        /// Language code ("en", "de", "pt-PT", …) → text.
        let title: [String: String]
        let text: [String: String]
    }

    struct Entry: Decodable, Sendable {
        let build: Int
        let version: String?
        let date: String?
        let items: [Item]
        /// Every change of the release, "en" and "de".
        let notes: [String: [String]]?
    }

    let entries: [Entry]

    static let fileName = "ReleaseNotes"

    /// The app's bundle; the file sits in the package's own bundle when the core is built with SwiftPM (Linux CI).
    static var defaultBundle: Bundle {
        #if SWIFT_PACKAGE
        return .module
        #else
        return .main
        #endif
    }

    static func load(bundle: Bundle = defaultBundle) -> ReleaseNotes {
        guard let url = bundle.url(forResource: fileName, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let notes = try? JSONDecoder().decode(ReleaseNotes.self, from: data) else {
            assertionFailure("ReleaseNotes.json missing or invalid")
            return ReleaseNotes(entries: [])
        }
        return notes
    }

    /// The text in the app's language, else the base language ("pt" for "pt-BR"), else English.
    static func pick(_ texts: [String: String], languages: [String] = Bundle.main.preferredLocalizations) -> String {
        for language in languages {
            if let text = texts[language] { return text }
            let base = String(language.prefix { $0 != "-" && $0 != "_" })
            if let text = texts[base] ?? texts.first(where: { $0.key.hasPrefix(base + "-") })?.value { return text }
        }
        return texts["en"] ?? texts.values.first ?? ""
    }
}

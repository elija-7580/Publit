// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// `AppVersionResponse` of SherlaneAPI (`GET app/version`, anonymous): which builds of the app are published and which are
/// still supported, for one platform and install channel. Builds are compared as whole numbers (the build number), never
/// as display strings. `latestBuild` 0 means the server announces none; `minimumBuild` 0 means there is no minimum.
struct AppVersionInfo: Decodable, Equatable, Sendable {
    let platform: String?
    let latestBuild: Int
    let minimumBuild: Int
    /// Display text for the note ("1.4"); nil when the server has none.
    let latestVersion: String?
    /// Where this channel gets the build (an absolute https link), or nil.
    let storeUrl: String?
    let channel: String?
    /// Optional extra text by language code ("en", "de"). A language with no entry has no message.
    let messages: [String: String]?

    /// The server's extra text in `language` ("de", "pt-PT"), else in its base language ("pt"), else nil.
    func message(for language: String) -> String? {
        let base = language.split(separator: "-").first.map(String.init) ?? language
        let text = messages?[language] ?? messages?[base]
        return text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? text : nil
    }
}

/// What the app says about its own build after a check.
enum AppUpdateVerdict: Equatable, Sendable {
    /// Below the minimum: a blocking "Update needed" screen.
    case required
    /// Below the newest build, not offered for that build yet: one gentle, dismissible note.
    case offer(build: Int)
    /// Up to date, already offered, or the check failed: nothing is shown.
    case none
}

/// The update prompt's rules, with no platform dependency so they can be tested.
enum AppUpdateRules {
    /// A check is made at most once a day…
    static let checkInterval: TimeInterval = 24 * 3600

    /// …unless the last answer was Required: a blocked build asks again at every launch, so it is let go as soon as the
    /// minimum is lowered. No check yet, or a last check in the future (the clock moved), is due as well.
    static func isDue(lastCheck: Date?, now: Date, lastWasRequired: Bool) -> Bool {
        guard let lastCheck, !lastWasRequired else { return true }
        if lastCheck > now { return true }
        return now.timeIntervalSince(lastCheck) >= checkInterval
    }

    /// The verdict for the installed `currentBuild`. `info` is nil when the check failed (no answer, an error, an unreadable
    /// body): that shows nothing and never blocks. `offeredBuild` is the newest build the note was already shown for.
    static func verdict(currentBuild: Int, info: AppVersionInfo?, offeredBuild: Int?) -> AppUpdateVerdict {
        guard let info, currentBuild > 0 else { return .none }
        if info.minimumBuild > 0, currentBuild < info.minimumBuild { return .required }
        if info.latestBuild > currentBuild, info.latestBuild > (offeredBuild ?? 0) { return .offer(build: info.latestBuild) }
        return .none
    }

    /// The store link to open: the server's (https only), else the App Store listing.
    static func storeURL(_ info: AppVersionInfo?) -> URL {
        if let text = info?.storeUrl, let url = URL(string: text), url.scheme?.lowercased() == "https", url.host != nil { return url }
        return appStoreURL
    }

    static let appStoreURL = URL(string: "https://apps.apple.com/app/id6824481988")!
}

/// The one call of the update prompt: `GET app/version?platform=ios&channel=appstore` on SherlaneAPI. It is anonymous and
/// sends no account token, even when signed in. Any failure throws; the caller shows nothing then.
enum AppVersionService {
    static let platform = "ios"
    /// The App Store and TestFlight are the same channel.
    static let channel = "appstore"

    static func query() -> [URLQueryItem] {
        [URLQueryItem(name: "platform", value: platform), URLQueryItem(name: "channel", value: channel)]
    }

    static func fetch(session: URLSession = .shared, base: URL = AppConfig.apiBaseURL) async throws -> AppVersionInfo {
        var request = URLRequest(url: try APITransport.url(base: base, path: "app/version", query: query()))
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // A slow answer must not hold the launch prompts back for long.
        request.timeoutInterval = 10
        let (status, data) = try await APITransport.send(request, on: session)
        guard (200..<300).contains(status) else { throw ApiProblem.decode(status: status, data: data) }
        return try APITransport.decode(AppVersionInfo.self, from: data)
    }
}

import Foundation

/// Features that are built but not shipped yet.
enum Features {
    /// Stored tickets, ticket apps and "Buy ticket" links. Off until the ticket screen is redesigned.
    static let tickets = false
    /// Tickets as passes (Tickets tab, trip tickets, Wallet). Replaces `tickets`.
    static let passes = true
}

enum AppInfo {
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.6.0"
    }
    static var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?" }

    /// The source code's address (Settings → About). Set `PublitContact` in project.yml.
    static var contact: String {
        Bundle.main.infoDictionary?["PublitContact"] as? String ?? "https://github.com"
    }

    static var repositoryURL: URL { URL(string: contact) ?? URL(string: "https://github.com")! }
    static let websiteURL = URL(string: "https://publit.eu/")!
    /// Where "Report a problem → By email" goes.
    static let supportEmail = "support@publit.eu"
    static let privacyURL = URL(string: "https://publit.eu/privacy/")!
    /// The wish list (suggest features and vote), opened in the browser: Publit calls no server but the map's.
    static let wishesURL = URL(string: "https://publit.eu/wuensche/")!
    /// Apple's standard licence agreement, which covers monthly support.
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let osmCopyrightURL = URL(string: "https://www.openstreetmap.org/copyright")!
}

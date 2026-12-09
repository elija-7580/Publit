import Foundation

/// Features that are built but not shipped yet.
enum Features {
    /// Tickets as passes (Tickets tab, trip tickets, Wallet).
    static let passes = true
}

enum AppInfo {
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.6.0"
    }
    static var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?" }

    /// Contact sent in the User-Agent. Set `PublitContact` in project.yml.
    static var contact: String {
        Bundle.main.infoDictionary?["PublitContact"] as? String ?? "https://github.com"
    }

    static var userAgent: String { "Publit/\(version) (iOS; +\(contact))" }

    static var repositoryURL: URL { URL(string: contact) ?? URL(string: "https://github.com")! }
    static let websiteURL = URL(string: "https://publit.eu/")!
    /// Publit's privacy policy and terms of use, on the SherlaneAPI server (Profile → Support and more).
    static let privacyURL = URL(string: "https://api.sherlane.unseenhorizonshq.com/legal/privacy.html")!
    static let termsURL = URL(string: "https://api.sherlane.unseenhorizonshq.com/legal/terms.html")!
    static let osmCopyrightURL = URL(string: "https://www.openstreetmap.org/copyright")!
}

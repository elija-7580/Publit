// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI
import UIKit

/// Short links for shared routes: `https://publit.eu/r/Ab3xK9q` instead of the long
/// `publit.eu/open/#route?i=…` address (700+ characters with the itinerary ID), with a link preview in
/// WhatsApp, iMessage and co. ("Spiez → Brig-Glis", day and times, picture). Made by Publit's own server
/// (Publit-core `services/links`) only when someone taps Share; it keeps the route link for 30 days after
/// the trip. The page forwards to `publit.eu/open/`, so opening works exactly as with the long link.
/// No answer within 3 seconds, or any error: the long link, as before.
@MainActor
enum ShortLinks {
    static let endpoint = URL(string: "https://\(ShareLinks.webHost)/r")!
    /// Asked once per route while the app runs (the server gives the same route the same address anyway).
    private static var made: [String: URL] = [:]
    /// 3 s for the whole request: `timeoutInterval` alone only limits silence, a slow trickle could run longer.
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 3
        c.timeoutIntervalForResource = 3
        return URLSession(configuration: c)
    }()

    static func route(_ route: SharedRoute, arrival: Date?, timeZone: String?) async -> URL {
        let long = ShareLinks.web(.route(route))
        let link = "route?" + route.query
        if let url = made[link] { return url }
        var request = URLRequest(url: endpoint, timeoutInterval: 3)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["link": link,
                                   "lang": Bundle.main.preferredLocalizations.first ?? "en",
                                   "tz": timeZone.flatMap { TimeZone(identifier: $0)?.identifier } ?? TimeZone.current.identifier]
        if let arrival { body["arrival"] = Int(arrival.timeIntervalSince1970) }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 201,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let url = (object["url"] as? String).flatMap(URL.init(string:)), isShort(url) else { return long }
        made[link] = url
        return url
    }

    /// Only an address of our own short links is ever shared in place of the long one.
    nonisolated static func isShort(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == ShareLinks.webHost
            && url.path.range(of: #"^/r/[0-9A-Za-z]{7}$"#, options: .regularExpression) != nil
    }
}

/// The system share sheet for something that needs a step first (the short link above); `ShareLink`
/// only takes an item that is ready when the view is drawn. Text first, link after it, as messengers
/// show a sent link with its preview; the subject goes to Mail.
@MainActor
enum ShareSheet {
    static func present(text: String?, url: URL, subject: String) {
        // Right after a tap the app is in front, so a key window exists; the rest only covers odd states
        // (a scene still activating, several windows on iPad).
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .sorted { ($0.activationState == .foregroundActive ? 0 : 1) < ($1.activationState == .foregroundActive ? 0 : 1) }
        let windows = scenes.flatMap { [$0.keyWindow].compactMap { $0 } + $0.windows.filter { !$0.isHidden } }
        guard let root = windows.lazy.compactMap(\.rootViewController).first else { return }
        var top = root
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        let items: [Any] = (text.map { [$0] } ?? []) + [LinkItem(url: url, subject: subject)]
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let popover = sheet.popoverPresentationController {
            // iPad: from the bottom middle, where the action bar is.
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 60, width: 1, height: 1)
            popover.permittedArrowDirections = [.down]
        }
        top.present(sheet, animated: true)
    }

    private final class LinkItem: NSObject, UIActivityItemSource {
        let url: URL, subject: String
        init(url: URL, subject: String) { self.url = url; self.subject = subject }
        func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { url }
        func activityViewController(_ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?) -> Any? { url }
        func activityViewController(_ controller: UIActivityViewController, subjectForActivityType type: UIActivity.ActivityType?) -> String { subject }
    }
}

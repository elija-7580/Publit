// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import AppIntents
import Foundation

/// Passes Siri/Shortcuts actions to the running app (or holds them until it has launched).
/// In the app and the widget extension: the controls' intent runs in the app (`openAppWhenRun`),
/// where `PublitApp` connects the handler; the extension only needs the type to build the button.
@MainActor
enum IntentBridge {
    private static var handler: ((URL) -> Void)?
    private static var pending: URL?

    static func connect(_ open: @escaping (URL) -> Void) {
        handler = open
        if let url = pending { pending = nil; open(url) }
    }

    static func open(_ url: URL) {
        if let handler { handler(url) } else { pending = url }
    }

}

/// The action behind the Control Center, Lock Screen and Action Button controls (iOS 18): opens
/// Publit with the routes from here to Home, Work or a saved place, leaving now. Hidden in the
/// Shortcuts app, where "Route to a place" does the same.
struct OpenShortcutIntent: AppIntent {
    static var title: LocalizedStringResource = "Route to a place"
    static var description = IntentDescription("Shows the best ways from where you are to one of your saved places, leaving now.")
    static var openAppWhenRun = true
    static var isDiscoverable = false

    @Parameter(title: "Place")
    var target: ShortcutEntity

    init() {}

    init(target: ShortcutEntity) {
        self.target = target
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.open(target.deepLink)
        return .result()
    }
}

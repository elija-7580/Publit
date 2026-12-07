// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import AppIntents
import SwiftUI
import WidgetKit

/// Control settings: where the button routes to. Nothing chosen: Home.
@available(iOS 18.0, *)
struct RouteControlIntent: ControlConfigurationIntent {
    static var title: LocalizedStringResource = "Route"
    static var description = IntentDescription("Shows the best ways from where you are to one of your saved places, leaving now.")

    @Parameter(title: "Place")
    var place: ShortcutEntity?

    var target: ShortcutEntity { place ?? ShortcutEntity(role: .home) }

    func perform() async throws -> some IntentResult { .result() }
}

/// "Route home" in Control Center, on the Lock Screen and on the Action Button (iOS 18): one press
/// opens Publit with the routes from here to Home, Work or a saved place, leaving now. Add it several
/// times for several places.
@available(iOS 18.0, *)
struct RouteControl: ControlWidget {
    static let kind = "io.github.elija7580.publit.route-control"

    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: Self.kind, intent: RouteControlIntent.self) { configuration in
            ControlWidgetButton(action: OpenShortcutIntent(target: configuration.target)) {
                Label(configuration.target.title, systemImage: configuration.target.symbol)
            }
        }
        .displayName("Route")
        .description("Shows the best ways from where you are to one of your saved places, leaving now.")
    }
}

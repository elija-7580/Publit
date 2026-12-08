// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Publit's appearance: the phone's own choice, or light or dark. Stored under `defaultsKey` and applied in `PublitApp`.
enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system, light, dark

    static let defaultsKey = "appearance"

    var id: String { rawValue }

    /// What `.preferredColorScheme` gets: nil follows the phone.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    /// The name on screen.
    var title: String {
        switch self {
        case .system: return L10n.t("Same as phone")
        case .light: return L10n.t("Light")
        case .dark: return L10n.t("Dark")
        }
    }

    /// The choice a stored value names; anything unknown follows the phone.
    static func stored(_ raw: String) -> AppearanceChoice {
        AppearanceChoice(rawValue: raw) ?? .system
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The map at the top of a list (`MapHero`) can be hidden and brought back (#510): one choice for every
/// screen that has one (Nearby, a stop, a route, Go now, a trip, a line), kept between launches.
/// The full maps (station map, live trip, the big map beside the iPad panel) do not depend on it.
enum MapAtTop {
    static let defaultsKey = "mapAtTop"
    /// Shown until someone hides it.
    static let defaultValue = true

    /// What the top of a list holds.
    enum Slot: Equatable {
        /// The screen has no map here: nothing.
        case none
        /// The map is hidden: only the small "Show map" key.
        case showKey
        case map
    }

    static func slot(hasMap: Bool, shown: Bool) -> Slot {
        guard hasMap else { return .none }
        return shown ? .map : .showKey
    }

    static func isShown(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: defaultsKey) as? Bool ?? defaultValue
    }
}

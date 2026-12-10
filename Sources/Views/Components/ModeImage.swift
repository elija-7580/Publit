// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

extension ModeStyle {
    /// The mode's symbol as an image. A funicular has Publit's own symbol since 10.12.2026 (`funicular.symbolset`, a stepped
    /// car on an inclined track, as on Android); before it shared the gondola's. Every other mode is the SF Symbol of
    /// `symbol(_:)`. A target whose catalog lacks the symbol (a widget, the watch) keeps the SF Symbol, never a blank image.
    static func image(_ mode: String) -> Image {
        mode == "FUNICULAR" && hasFunicularSymbol ? Image("funicular") : Image(systemName: symbol(mode))
    }

    private static let hasFunicularSymbol: Bool = {
        #if canImport(UIKit)
        return UIImage(named: "funicular") != nil
        #else
        return false
        #endif
    }()
}

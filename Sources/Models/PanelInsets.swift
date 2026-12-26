// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// A floating panel is already inside the safe area. UIKit's compositional layout
/// can still add a second horizontal inset to a List whose scroll area is full width.
/// Ignore rounding and leave legitimate scroll insets alone.
enum PanelInsets {
    static func needsLocalReference(left: CGFloat, right: CGFloat,
                                    adjustedLeft: CGFloat, adjustedRight: CGFloat) -> Bool {
        max(left - adjustedLeft, right - adjustedRight) > 0.5
    }
}

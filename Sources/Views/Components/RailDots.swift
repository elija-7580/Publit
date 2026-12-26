// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Dots of 4 pt down the middle, about 8 pt apart and spaced evenly over the full height: half a step of
/// room at both ends, so two rows of dots meet at the same rhythm.
struct RailDots: Shape {
    static func count(height: CGFloat) -> Int { max(1, Int((height / 8).rounded())) }

    func path(in rect: CGRect) -> Path {
        let n = Self.count(height: rect.height)
        let step = rect.height / CGFloat(n)
        var path = Path()
        for i in 0..<n {
            path.addEllipse(in: CGRect(x: rect.midX - 2, y: rect.minY + step * (CGFloat(i) + 0.5) - 2, width: 4, height: 4))
        }
        return path
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The floating panel of the wide layout (iPad, iPhone Duo unfolded) has no horizontal safe area of
/// its own (#113): it floats 12 pt inside the screen and never touches a side edge. When UIKit still
/// hands its navigation controller a side inset (iPhone Duo: the upright tab bar and status bar on
/// the trailing edge), the panel's list laid out about 100 pt narrower and left a dead black strip.
/// This works out the extra safe area that cancels such an inset; `PanelMargins.swift` applies it.
enum PanelInsets {
    struct Sides: Equatable {
        var left: Double
        var right: Double
        static let zero = Sides(left: 0, right: 0)
    }

    /// Anything below this is rounding, not an inset.
    static let tolerance = 0.5

    /// The additional safe area to set so the panel's horizontal safe area becomes zero, or nil when
    /// nothing needs to change. `measured` is the safe area the panel has now (with `additional`
    /// already in it). Sides that are already zero keep their value, so a correction is never undone
    /// by the next pass and two passes cannot take turns.
    static func additional(measured: Sides, current: Sides) -> Sides? {
        let left = measured.left > tolerance
        let right = measured.right > tolerance
        guard left || right else { return nil }
        return Sides(left: left ? current.left - measured.left : current.left,
                     right: right ? current.right - measured.right : current.right)
    }

    /// At most this many corrections in a row within `burstWindow` seconds: if something else keeps
    /// putting the inset back, the panel stops fighting it instead of laying out without end.
    static let burstLimit = 6
    static let burstWindow: TimeInterval = 1

    /// Whether another correction is allowed, given the times of the earlier ones.
    static func mayCorrect(at now: Date, after earlier: [Date]) -> Bool {
        earlier.filter { now.timeIntervalSince($0) < burstWindow }.count < burstLimit
    }
}

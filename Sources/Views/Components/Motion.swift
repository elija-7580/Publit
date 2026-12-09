// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

// Motion building blocks (docs/design §5): one piece per job, so every screen moves the same way.

/// Pulse to confirm: a save or favourite key swells once and a light tap is felt when it turns on.
/// The symbol swaps with the system's blurred crossfade (filled ↔ outline) instead of jumping.
/// Reduce Motion: no swell, the swap and the tap stay.
struct ConfirmPulse: ViewModifier {
    let isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var swell = false

    func body(content: Content) -> some View {
        content
            .contentTransition(.symbolEffect(.replace))
            .scaleEffect(swell ? 1.18 : 1)
            .onChange(of: isOn) { _, on in
                guard on, !reduceMotion else { return }
                withAnimation(.snappy(duration: 0.12)) { swell = true } completion: {
                    withAnimation(.snappy(duration: 0.22)) { swell = false }
                }
            }
            .sensoryFeedback(.success, trigger: isOn) { _, on in on }
    }
}

extension View {
    /// A save / favourite key: blurred symbol swap, one swell and a tap when it turns on.
    func confirmPulse(_ isOn: Bool) -> some View { modifier(ConfirmPulse(isOn: isOn)) }

    /// Expand the same element: marks a row that opens a page, so the page grows out of it (iOS 18+;
    /// before that a normal push). Pair with `expands(from:in:)` on the page.
    @ViewBuilder
    func expandSource(id: some Hashable, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) { matchedTransitionSource(id: id, in: namespace) } else { self }
    }

    /// The page grows out of the row marked with `expandSource(id:in:)` and shrinks back into it.
    /// The system turns the zoom into a crossfade with Reduce Motion.
    @ViewBuilder
    func expands(from id: some Hashable, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) { navigationTransition(.zoom(sourceID: id, in: namespace)) } else { self }
    }
}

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
            .scaleEffect(isOn && swell && !reduceMotion ? 1.18 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: swell ? 0.12 : 0.22), value: swell)
            .onChange(of: isOn) { _, on in swell = on && !reduceMotion }
            .onChange(of: reduceMotion) { _, reduced in if reduced { swell = false } }
            // SwiftUI cancels the previous pulse if the rider taps again.
            .task(id: swell) {
                guard swell else { return }
                do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
                swell = false
            }
            .sensoryFeedback(.success, trigger: isOn) { _, on in on }
    }
}

/// Press: every key gives way under the finger. It shrinks a little with a quick spring while held and
/// springs back on release, so a tap is seen as well as done (feedback 10 Dec 2026: "the button click
/// itself"). One piece for every button style (ink, soft, chip, map control, pressable), so a change here
/// reaches every key. Reduce Motion: no shrink, the styles still dim.
struct PressFeel: ViewModifier {
    let pressed: Bool
    var scale: CGFloat = 0.96
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(pressed && !reduceMotion ? scale : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.62), value: pressed)
    }
}

/// A tappable thing with its own look (the "Earlier/Later connections" capsule, a card): no frame of its
/// own, only the press (shrink + slight dim).
struct PressableButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
            .pressFeel(configuration.isPressed, scale: scale)
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
    /// A whole list row or wide card: it gives way only a little.
    static var pressableRow: PressableButtonStyle { PressableButtonStyle(scale: 0.985) }
    static func pressable(scale: CGFloat) -> PressableButtonStyle { PressableButtonStyle(scale: scale) }
}

extension View {
    /// Shrink-and-spring while `pressed` (see `PressFeel`).
    func pressFeel(_ pressed: Bool, scale: CGFloat = 0.96) -> some View { modifier(PressFeel(pressed: pressed, scale: scale)) }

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

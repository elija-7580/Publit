// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI
import UIKit

// The floating panel of the wide layout keeps its own margins (#113).
//
// The panel floats 12 pt inside the safe area, so no horizontal inset or margin of the screen belongs to
// its content. Two things still reached it:
// - Safe area. iPhone Duo, unfolded: the tab bar stands upright on the trailing edge, and its inset
//   reached the panel's list although the panel never touches that edge. The rows were laid out about
//   100 pt narrower than the panel: cards ended early, the date chips were cut, "Route options" wrapped
//   letter by letter. The panel now ignores horizontal safe-area insets (top and bottom stay).
// - Layout margins. The panel's navigation stack is a UIKit navigation controller, and UIKit lets its
//   view take over the margins of the tab around it. Those are measured from the screen edge (and from
//   the iPad tab sidebar when it is open), not from the panel's edge: the large title sat 8 pt from the
//   panel's edge, and right on it with the sidebar open. Cut off from the tab's margins, the navigation
//   controller uses its own system margins, like an iPhone screen of the panel's width.

extension View {
    /// On the panel's navigation stack: no horizontal safe-area insets inside the panel.
    func panelSafeArea() -> some View {
        ignoresSafeArea(.container, edges: .horizontal)
    }

    /// On the panel's root screen, inside the navigation stack: the navigation controller keeps its
    /// own margins.
    func panelMargins() -> some View {
        background { PanelMarginsAnchor().frame(width: 0, height: 0).accessibilityHidden(true) }
    }
}

/// Sits inside the panel's navigation stack, finds the navigation controller through the responder
/// chain and stops its view from taking over the margins of the views around the panel.
private struct PanelMarginsAnchor: UIViewRepresentable {
    func makeUIView(context: Context) -> AnchorView { AnchorView() }
    func updateUIView(_ uiView: AnchorView, context: Context) { uiView.isolate() }

    final class AnchorView: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            isolate()
        }

        func isolate() {
            guard window != nil, let view = navigationControllerView, view.preservesSuperviewLayoutMargins else { return }
            view.preservesSuperviewLayoutMargins = false
        }

        /// The view of the nearest navigation controller above this view.
        private var navigationControllerView: UIView? {
            var responder: UIResponder? = next
            while let current = responder {
                if let nav = current as? UINavigationController { return nav.view }
                if let nav = (current as? UIViewController)?.navigationController { return nav.view }
                responder = current.next
            }
            return nil
        }
    }
}

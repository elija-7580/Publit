// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI
import UIKit

// The navigation controller keeps its own title margins. Its safe area is already
// zero on Duo. The inner List still gets the tab's 84 pt on its own host (#113).
private struct PanelKey: EnvironmentKey {
    static let defaultValue = false
}

private extension EnvironmentValues {
    var inFloatingPanel: Bool {
        get { self[PanelKey.self] }
        set { self[PanelKey.self] = newValue }
    }
}

extension View {
    /// On the panel's navigation stack: no horizontal safe-area insets inside the panel.
    func panelSafeArea() -> some View {
        ignoresSafeArea(.container, edges: .horizontal)
            .environment(\.inFloatingPanel, true)
    }

    // The safe area is reintroduced *inside* the nested navigation controller.
    // Apply this at the hosted screen boundary, including pushed destinations.
    func panelContent() -> some View { modifier(PanelContent()) }

    /// Keep the title margins independent of the iPad sidebar.
    func panelMargins() -> some View {
        panelContent().background { PanelMarginsAnchor().frame(width: 0, height: 0).accessibilityHidden(true) }
    }
}

private struct PanelContent: ViewModifier {
    @Environment(\.inFloatingPanel) private var floating

    func body(content: Content) -> some View {
        content
            #if DEBUG
            .background { if floating && LayoutAudit.enabled { LayoutMarker(name: "content") } }
            #endif
            // A bottom safeAreaInset can insist on its ideal width during the
            // initial, narrower proposal (263 pt here). Accept the proposal
            // before expanding, so the stack cannot shift the list sideways.
            .frame(minWidth: floating ? 0 : nil, maxWidth: floating ? .infinity : nil)
            .ignoresSafeArea(.container, edges: floating ? .horizontal : [])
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
            guard window != nil, let nav = navigationController, let view = nav.view else { return }
            if view.preservesSuperviewLayoutMargins {
                view.preservesSuperviewLayoutMargins = false
            }
        }

        /// The nearest navigation controller above this view.
        private var navigationController: UINavigationController? {
            var responder: UIResponder? = next
            while let current = responder {
                if let nav = current as? UINavigationController { return nav }
                if let nav = (current as? UIViewController)?.navigationController { return nav }
                responder = current.next
            }
            return nil
        }
    }
}

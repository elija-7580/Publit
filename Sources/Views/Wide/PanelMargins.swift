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

    /// Keep the title margins independent of the iPad sidebar.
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

/// Used by inkList, including destinations pushed after the panel appeared.
struct PanelListMargins: View {
    @Environment(\.inFloatingPanel) private var floating
    var body: some View {
        if floating { PanelListAnchor().allowsHitTesting(false).accessibilityHidden(true) }
    }
}

private struct PanelListAnchor: UIViewRepresentable {
    func makeUIView(context: Context) -> Anchor { Anchor() }
    func updateUIView(_ uiView: Anchor, context: Context) { uiView.schedule() }

    final class Anchor: UIView {
        private var pending = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            schedule()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            schedule()
        }

        func schedule() {
            guard window != nil, !pending else { return }
            pending = true
            DispatchQueue.main.async { [weak self] in
                self?.pending = false
                self?.isolateList()
            }
        }

        private func isolateList() {
            guard let window, !bounds.isEmpty else { return }
            let frame = convert(bounds, to: window)
            // The background and its List are siblings in the same hosting view.
            // Stop at the panel edge. Never descend into cells or nested carousels.
            func find(in view: UIView) -> UICollectionView? {
                guard view !== self, !view.isHidden else { return nil }
                if let list = view as? UICollectionView {
                    let rect = list.convert(list.bounds, to: window)
                    return abs(rect.minX - frame.minX) < 1 && abs(rect.width - frame.width) < 1
                        && rect.intersection(frame).height > frame.height / 2 ? list : nil
                }
                if view is UIScrollView { return nil }
                for child in view.subviews {
                    if let list = find(in: child) { return list }
                }
                return nil
            }
            var parent = superview
            while let view = parent, view.bounds.width <= frame.width + 1 {
                if let list = find(in: view),
                   let layout = list.collectionViewLayout as? UICollectionViewCompositionalLayout {
                    let safe = list.safeAreaInsets, adjusted = list.adjustedContentInset
                    guard PanelInsets.needsLocalReference(left: safe.left, right: safe.right,
                                                          adjustedLeft: adjusted.left, adjustedRight: adjusted.right)
                    else { return }
                    // UIKit copies the configuration. Reassign to invalidate the sections.
                    // Keep adjustedContentInset (title and bottom bars) and the style's own gutters.
                    let config = layout.configuration
                    if config.contentInsetsReference != .none {
                        config.contentInsetsReference = .none
                        layout.configuration = config
                    }
                    return
                }
                parent = view.superview
            }
        }
    }
}

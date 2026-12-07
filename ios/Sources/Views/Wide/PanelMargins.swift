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
// - UIKit's own safe area (still seen on iPhone Duo after the two fixes above, Dec 2026). The panel's
//   navigation controller and the list inside it (a UICollectionView) take their side insets from
//   UIKit, not from SwiftUI, so `ignoresSafeArea` does not reach them: the list's rows still ended
//   about 100 pt before the panel's edge, and the rest of the panel was a dead black strip. A
//   sentinel view inside the navigation controller now measures the side safe area the controller
//   gets and cancels it with `additionalSafeAreaInsets` (`PanelInsets`), on every screen of the
//   stack and again after rotating or resizing.

extension View {
    /// On the panel's navigation stack: no horizontal safe-area insets inside the panel.
    func panelSafeArea() -> some View {
        ignoresSafeArea(.container, edges: .horizontal)
    }

    /// On the panel's root screen, inside the navigation stack: the navigation controller keeps its
    /// own margins and gets no side safe area from UIKit.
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
            PanelSafeAreaSentinel.install(in: nav)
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

/// Lives at the back of the panel's navigation controller view (so it stays when screens are pushed)
/// and keeps the controller's side safe area at zero: whatever UIKit hands it on the left or right is
/// cancelled with a negative `additionalSafeAreaInsets` (#113). Top and bottom are left as they are.
private final class PanelSafeAreaSentinel: UIView {
    private weak var navigationController: UINavigationController?
    private var lastSize: CGSize = .zero
    private var corrections: [Date] = []
    private var pending = false

    static func install(in nav: UINavigationController) {
        guard let view = nav.view else { return }
        if let existing = view.subviews.first(where: { $0 is PanelSafeAreaSentinel }) as? PanelSafeAreaSentinel {
            existing.schedule()
            return
        }
        let sentinel = PanelSafeAreaSentinel(frame: view.bounds)
        sentinel.navigationController = nav
        sentinel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.insertSubview(sentinel, at: 0)
        sentinel.schedule()
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { nil }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        schedule()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // A new size (rotation, resizing, unfolding) may change which side the inset is on: start the
        // correction over, so an earlier one never cuts into the panel's content.
        if bounds.size != lastSize {
            lastSize = bounds.size
            if let nav = navigationController, nav.additionalSafeAreaInsets.left != 0 || nav.additionalSafeAreaInsets.right != 0 {
                nav.additionalSafeAreaInsets.left = 0
                nav.additionalSafeAreaInsets.right = 0
                corrections.removeAll()
            }
        }
        schedule()
    }

    /// Corrects after the current layout pass, once, however many changes came in it.
    func schedule() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in
            self?.pending = false
            self?.correct()
        }
    }

    private func correct() {
        guard window != nil, let nav = navigationController, let view = nav.view else { return }
        let measured = PanelInsets.Sides(left: Double(view.safeAreaInsets.left), right: Double(view.safeAreaInsets.right))
        let current = PanelInsets.Sides(left: Double(nav.additionalSafeAreaInsets.left),
                                        right: Double(nav.additionalSafeAreaInsets.right))
        guard let fix = PanelInsets.additional(measured: measured, current: current) else { return }
        let now = Date()
        guard PanelInsets.mayCorrect(at: now, after: corrections) else { return }
        corrections = corrections.filter { now.timeIntervalSince($0) < PanelInsets.burstWindow } + [now]
        nav.additionalSafeAreaInsets.left = CGFloat(fix.left)
        nav.additionalSafeAreaInsets.right = CGFloat(fix.right)
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI
import UIKit

/// Places on the screens the guided tour points at. A view marks itself with `.tourTarget(_:)`.
enum TourTarget: String, Hashable, CaseIterable, Sendable {
    case whereTo, departures, stationMap, planEndpoints, addTicket, homeWork
    /// The Work row: the "Home and Work" step rings both rows, not only Home (simulator check of #424).
    case homeWorkEnd

    /// A second element the ring stretches to, when one step is about two rows.
    var companion: TourTarget? { self == .homeWork ? .homeWorkEnd : nil }
}

/// One stop of the guided tour: which tab it opens, what it points at and what it says.
/// Texts are English keys of the String Catalog.
struct TourStep: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        /// Dims the screen around a marked element; the element itself stays usable.
        case spotlight(TourTarget)
        /// The location permission, asked here with the reason, not out of the blue.
        case location
        /// The live trip: no trip is running yet, so a small demo shows it.
        case live
        /// The end.
        case done
    }

    let id: String
    let tab: AppTab?
    let kind: Kind
    let chip: String
    let title: String
    let text: String
    /// What to try on the marked element, nil when there is nothing to tap.
    let hint: String?

    var target: TourTarget? {
        if case .spotlight(let t) = kind { return t }
        return nil
    }

    /// Nearby, the map, Plan, the live trip, Tickets and Saved; a minute in all.
    static let all: [TourStep] = [
        TourStep(id: "location", tab: .nearby, kind: .location, chip: "Nearby",
                 title: "Departures where you are",
                 text: "Publit uses your location to show what leaves nearby and to plan from here. It is only sent with a search, never stored or shared.",
                 hint: nil),
        TourStep(id: "whereTo", tab: .nearby, kind: .spotlight(.whereTo), chip: "Nearby",
                 title: "Where to now?",
                 text: "Type any address, stop or place. Publit finds the way from where you are, leaving now.",
                 hint: "Tap the field to try it."),
        TourStep(id: "departures", tab: .nearby, kind: .spotlight(.departures), chip: "Nearby",
                 title: "Live departures",
                 text: "The stations around you with their next departures, always up to date. Tap a station for its full board.",
                 hint: "Tap a station to open it."),
        TourStep(id: "map", tab: .nearby, kind: .spotlight(.stationMap), chip: "Map",
                 title: "The map",
                 text: "Stations, lines and vehicles moving live, from your street to trains across borders.",
                 hint: "Tap the map key to open it."),
        TourStep(id: "plan", tab: .plan, kind: .spotlight(.planEndpoints), chip: "Plan",
                 title: "Plan for later",
                 text: "Pick a start, a destination and a time: tonight, next week, across borders. Trains, buses, trams and ferries in one search.",
                 hint: "Tap To and enter a destination."),
        TourStep(id: "live", tab: nil, kind: .live, chip: "On the way",
                 title: "Guided, live",
                 text: "Start a route and Publit follows along: delays, platforms, changes and where to get off, also on the Lock Screen and your Apple Watch.",
                 hint: nil),
        TourStep(id: "tickets", tab: .tickets, kind: .spotlight(.addTicket), chip: "Tickets",
                 title: "All your tickets",
                 text: "Add a ticket from a PDF, a photo or a screenshot. It stays on your iPhone, ready for inspections, even offline.",
                 hint: "Tap + to add one."),
        TourStep(id: "saved", tab: .favorites, kind: .spotlight(.homeWork), chip: "Saved",
                 title: "Home and Work",
                 text: "One tap to get home or to work, from anywhere. Set them now or any time later.",
                 hint: "Tap a row to set it."),
        TourStep(id: "done", tab: .nearby, kind: .done, chip: "Publit",
                 title: "You're all set",
                 text: "You can take this tour again any time in Settings.",
                 hint: nil),
    ]

    /// The steps of one tour. With the Tickets tab switched off in Settings (wish #44) its step is
    /// left out: the tour would otherwise bring the tab back that the person has put away.
    static func steps(showsTickets: Bool) -> [TourStep] {
        showsTickets ? all : all.filter { $0.tab != .tickets }
    }
}

/// Runs the guided tour over the app: the step, the tab it needs and where the marked elements are.
/// One for the app; the overlay (`TourOverlay`) and the marked views read it.
@MainActor
@Observable
final class TourGuide {
    static let shared = TourGuide()
    /// Set once the tour was finished or ended; the tour can always be taken again from Settings.
    static let doneKey = "tourDone"

    /// Set at the start of each tour, so a tour taken again from Settings follows the tab bar of that moment.
    private(set) var steps = TourStep.all
    /// The current step; nil while no tour runs.
    private(set) var index: Int?
    /// Where the marked elements are on screen (global coordinates), while a tour runs.
    private(set) var frames: [TourTarget: CGRect] = [:]
    /// The marked element of this step was on screen, then went (the person tapped it and is trying
    /// it out): the tour steps back into a small bar until they come back or go on.
    private(set) var exploring = false
    /// Opens a tab; set by the root view.
    @ObservationIgnored var showTab: ((AppTab) -> Void)?
    /// Frames recorded while no tour runs, so a tour starting finds the elements already on screen.
    @ObservationIgnored private var latest: [TourTarget: CGRect] = [:]

    var isActive: Bool { index != nil }

    /// Where the ring of `target` goes: the element, stretched over its companion when that is on screen too.
    func spotFrame(_ target: TourTarget) -> CGRect? {
        guard let main = frames[target] else { return nil }
        guard let other = target.companion.flatMap({ frames[$0] }) else { return main }
        return main.union(other)
    }
    var step: TourStep? { index.map { steps[$0] } }

    func start() {
        steps = TourStep.steps(showsTickets: TabBar.showsTickets)
        frames = latest
        go(0)
    }

    func next() {
        guard let i = index else { return }
        if i + 1 < steps.count { go(i + 1) } else { finish() }
    }

    func back() {
        guard let i = index, i > 0 else { return }
        go(i - 1)
    }

    /// Ends the tour (finished or skipped); it does not come back by itself.
    func finish() {
        withAnimation(.easeOut(duration: 0.25)) {
            index = nil
            exploring = false
        }
        UserDefaults.standard.set(true, forKey: Self.doneKey)
    }

    private func go(_ i: Int) {
        if let tab = steps[i].tab { showTab?(tab) }
        withAnimation(.spring(duration: 0.4, bounce: 0.15)) {
            index = i
            exploring = false
        }
        // The tab just changed and its bar keys come in late: measure again once things have settled.
        Task { @MainActor [weak self] in
            for wait in [350, 900] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard let self, self.index == i else { return }
                NotificationCenter.default.post(name: Self.remeasure, object: nil)
                self.findBarKey()
                self.reveal()
            }
        }
    }

    static let remeasure = Notification.Name("TourRemeasure")

    /// The probes of the marked views, to scroll one into view.
    @ObservationIgnored private var probes: [TourTarget: TourProbeBox] = [:]

    func register(_ probe: TourProbeView, for target: TourTarget) {
        if probes[target]?.view !== probe {
            let box = TourProbeBox()
            box.view = probe
            probes[target] = box
        }
    }

    /// Brings the marked element of this step into view (feedback on build 162: the nearest station lay
    /// under the tab bar below a long list of shortcuts, with the ring cut off at the screen's edge, and
    /// Plan was scrolled down, with From and To out of sight and nothing marked). An element in a
    /// scrolling page is scrolled until it is clear of the bars; one that is not there at all (its row
    /// was scrolled away and let go) is at the top of its page, so the page goes back to the top.
    private func reveal() {
        guard let target = step?.target, Self.barKeys[target] == nil else { return }
        if let probe = probes[target]?.view, probe.window != nil {
            probe.reveal()
        } else if target != .departures {
            Self.scrollPagesToTop()
        }
    }

    /// Every page-sized list on screen back to its top.
    private static func scrollPagesToTop() {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        for window in windows where window.isKeyWindow {
            for scroll in pages(in: window) {
                let top = -scroll.adjustedContentInset.top
                if scroll.contentOffset.y > top + 1 {
                    scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: top), animated: true)
                }
            }
        }
    }

    private static func pages(in view: UIView) -> [UIScrollView] {
        guard !view.isHidden, view.window != nil else { return [] }
        var found: [UIScrollView] = []
        if let scroll = view as? UIScrollView, let window = view.window,
           scroll.bounds.height > window.bounds.height / 2, scroll.bounds.width > window.bounds.width / 3,
           scroll.contentSize.height > scroll.bounds.height - scroll.adjustedContentInset.top - scroll.adjustedContentInset.bottom {
            found.append(scroll)
        }
        for sub in view.subviews { found += pages(in: sub) }
        return found
    }

    /// Keys in the navigation bar that the tour points at, by accessibility identifier.
    static let barKeys: [TourTarget: String] = [.stationMap: "stationMapKey", .addTicket: "addPass"]

    /// Fallback for a key in the navigation bar that did not report a usable place (UIKit can turn a
    /// toolbar button into its own bar item): look it up in the window by its identifier.
    private func findBarKey() {
        guard let target = step?.target, let id = Self.barKeys[target] else { return }
        if let f = frames[target], f.minX > 1 || f.minY > 1 { return }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        for window in windows where !window.isHidden {
            if let view = Self.find(id, in: window) {
                report(target, frame: view.convert(view.bounds, to: nil))
                return
            }
        }
    }

    private static func find(_ id: String, in view: UIView) -> UIView? {
        if view.accessibilityIdentifier == id, view.window != nil, !view.bounds.isEmpty { return view }
        for sub in view.subviews { if let hit = find(id, in: sub) { return hit } }
        return nil
    }

    /// A marked view reports where it is (nil: gone from the screen).
    func report(_ target: TourTarget, frame: CGRect?) {
        let shown = frame.flatMap { $0.isEmpty ? nil : $0 }
        latest[target] = shown
        guard isActive, frames[target] != shown else { return }
        frames[target] = shown
        // Gone while it was the spotlight: the person went into it.
        if shown == nil, step?.target == target { exploring = true }
        if shown != nil, step?.target == target, exploring { exploring = false }
    }
}

/// Measures the marked view in window coordinates. SwiftUI's `.global` space is the hosting view's,
/// and a toolbar key has a hosting view of its own: the map key and "+" came out at the top left
/// corner, so the tour showed no ring on them.
final class TourProbeView: UIView {
    var target: TourTarget?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        NotificationCenter.default.addObserver(self, selector: #selector(remeasure), name: TourGuide.remeasure, object: nil)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func remeasure() { report() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        report()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        report()
    }

    func report() {
        guard let target else { return }
        TourGuide.shared.register(self, for: target)
        TourGuide.shared.report(target, frame: window == nil ? nil : convert(bounds, to: nil))
    }

    /// Scrolls the page until this view is clear of the bars above and below, if it is not already.
    func reveal() {
        var up = superview
        while let view = up {
            if let scroll = view as? UIScrollView, scroll.isScrollEnabled,
               let y = TourLayout.offset(revealing: convert(bounds, to: scroll), offset: scroll.contentOffset.y,
                                         height: scroll.bounds.height, content: scroll.contentSize.height,
                                         top: scroll.adjustedContentInset.top, bottom: scroll.adjustedContentInset.bottom) {
                scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: y), animated: true)
                return
            }
            up = view.superview
        }
    }
}

/// Where the tour's ring goes and how far a page scrolls for it: plain geometry, tested on its own.
enum TourLayout {
    /// Room the tab bar takes above the bottom safe area where it sits at the bottom (iPhone, narrow
    /// windows); on an iPad it is at the top and nothing is kept free.
    static func tabBar(compact: Bool) -> CGFloat { compact ? 64 : 0 }
    /// Air around a revealed element.
    static let margin: CGFloat = 16

    /// The part of `target` to ring: what of it lies on the screen above the tab bar (`bottom` is the
    /// height of the home indicator's safe area, `tabBar` the bar's own height above it, 0 without one there). Nil when too little of it shows to point at: a ring
    /// around a sliver at the screen's edge, or around the tab bar it hides under, points at the wrong thing.
    static func spot(_ target: CGRect?, screen: CGRect, bottom: CGFloat, tabBar: CGFloat) -> CGRect? {
        guard let target, !target.isEmpty else { return nil }
        var clear = screen
        clear.size.height -= bottom + tabBar
        let shown = target.intersection(clear)
        guard !shown.isNull, shown.width >= min(target.width, 44) * 0.75,
              shown.height >= min(target.height, 44) * 0.75 else { return nil }
        return shown
    }

    /// The scroll offset that brings `rect` (in the scroll view's content coordinates) clear of the bars,
    /// nil when it already is or the page cannot scroll. A rect higher than the page shows its top.
    static func offset(revealing rect: CGRect, offset: CGFloat, height: CGFloat, content: CGFloat,
                       top: CGFloat, bottom: CGFloat) -> CGFloat? {
        let lowest = -top
        let highest = max(lowest, content - height + bottom)
        guard highest > lowest else { return nil }
        let visibleTop = offset + top + margin
        let visibleBottom = offset + height - bottom - margin
        var y = offset
        if rect.minY < visibleTop || rect.height > visibleBottom - visibleTop {
            y = rect.minY - top - margin
        } else if rect.maxY > visibleBottom {
            y = rect.maxY - height + bottom + margin
        } else {
            return nil
        }
        y = min(max(y, lowest), highest)
        return abs(y - offset) < 1 ? nil : y
    }
}

@MainActor
final class TourProbeBox {
    weak var view: TourProbeView?
}

private struct TourProbe: UIViewRepresentable {
    let target: TourTarget
    let box: TourProbeBox

    func makeUIView(context: Context) -> TourProbeView {
        let view = TourProbeView()
        view.target = target
        box.view = view
        return view
    }

    func updateUIView(_ view: TourProbeView, context: Context) {
        view.target = target
        box.view = view
    }
}

private struct TourTargetModifier: ViewModifier {
    let target: TourTarget?
    @State private var box = TourProbeBox()

    func body(content: Content) -> some View {
        if let target {
            content
                .background(TourProbe(target: target, box: box).allowsHitTesting(false).accessibilityHidden(true))
                // Scrolling moves the view without a new layout of the probe: measure on every move.
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { _ in
                    box.view?.report()
                }
                .onDisappear { TourGuide.shared.report(target, frame: nil) }
        } else {
            content
        }
    }
}

extension View {
    /// Marks this view for the guided tour; nil leaves it unmarked (e.g. all but the first row).
    func tourTarget(_ target: TourTarget?) -> some View {
        modifier(TourTargetModifier(target: target))
    }
}

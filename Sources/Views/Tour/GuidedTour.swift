// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Places on the screens the guided tour points at. A view marks itself with `.tourTarget(_:)`.
enum TourTarget: String, Hashable, CaseIterable, Sendable {
    case whereTo, departures, stationMap, planEndpoints, addTicket, homeWork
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

private struct TourTargetModifier: ViewModifier {
    let target: TourTarget?

    func body(content: Content) -> some View {
        if let target {
            content
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    TourGuide.shared.report(target, frame: frame)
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

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Observation
import SwiftUI

// What Home (`NearbyView`) shows besides the stops around you (UI rework, 10.12.2026):
// notices of the saved stops, the saved stops with their next departures, usual routes that a change touches,
// the saved places, and the way to the hidden stops. Trips shows the trip being followed (`ActiveTripSection`).

// MARK: - Saved stops: departures and notices

/// The boards and notices of the saved stops, asked while Home is on screen. A failed load is said, never an empty board.
@MainActor
@Observable
final class SavedStopsBoard {
    struct Board {
        var departures: [StopTime] = []
        var error: String?
        var offlinePack: OfflinePackSource?
        var loaded = false
    }

    private(set) var boards: [String: Board] = [:]
    private(set) var alerts: [String: [Alert]] = [:]
    private(set) var notices: [String: [NoticeGroup]] = [:]
    /// The words of a failed notices load; the departures are never touched by it.
    private(set) var noticesFailed: String?
    @ObservationIgnored private var noticesAt: [String: Date] = [:]

    /// Notices change slowly: asked again after five minutes, or on Try again.
    private static let noticesMaxAge: TimeInterval = 300

    func refresh(_ stops: [SavedPlace], force: Bool = false) async {
        let ids = Set(stops.map(\.id))
        boards = boards.filter { ids.contains($0.key) }
        alerts = alerts.filter { ids.contains($0.key) }
        notices = notices.filter { ids.contains($0.key) }
        for stop in stops {
            guard !Task.isCancelled else { return }
            await loadBoard(stop)
            await loadNotices(stop, force: force)
        }
    }

    private func loadBoard(_ stop: SavedPlace) async {
        let stopId = stop.stopId ?? stop.id
        let exact = stop.exact == true
        do {
            let res = try await TransitousClient.shared.departures(stopId: stopId, count: 20,
                                                                  radius: exact ? nil : StopDeparturesView.stationRadius)
            guard !Task.isCancelled else { return }
            let own = exact ? res.stopTimes : StopDeparturesView.sameStation(res.stopTimes, stopId: stopId, name: stop.name)
            boards[stop.id] = Board(departures: StopTime.upcoming(own), error: nil, offlinePack: res.offlinePack, loaded: true)
            alerts[stop.id] = Alert.relevant((res.place?.alertsList ?? []) + res.stopTimes.flatMap { $0.place.alertsList })
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            var board = boards[stop.id] ?? Board()
            board.error = error.localizedDescription
            board.loaded = true
            boards[stop.id] = board
        }
    }

    private func loadNotices(_ stop: SavedPlace, force: Bool) async {
        guard !OwnTimetables.isOwn(stopId: stop.stopId ?? stop.id) else { return }
        if !force, let at = noticesAt[stop.id], Date().timeIntervalSince(at) < Self.noticesMaxAge { return }
        do {
            notices[stop.id] = try await TransitousClient.shared.stationNotices(stopId: stop.stopId ?? stop.id)
            noticesAt[stop.id] = Date()
            noticesFailed = nil
        } catch is CancellationError {
            return
        } catch {
            // A failure clears what it would have shown: never an older copy as if current.
            notices[stop.id] = []
            noticesFailed = ApiMessages.textOr(for: error, screenGeneric: L10n.t("Couldn't load the notices for this stop."))
        }
    }
}

/// Alerts and notices of the saved stops, as the stop page's one section (`StopNoticesSection`); nothing when none.
struct SavedStopAlerts: View {
    let board: SavedStopsBoard
    @Environment(FavoritesStore.self) private var favorites

    var body: some View {
        let merged = Self.merged(board, stops: favorites.stops)
        StopNoticesSection(alerts: merged.alerts, groups: merged.groups, events: [], failed: board.noticesFailed) {
            Task { await board.refresh(favorites.stops, force: true) }
        }
    }

    /// One alert or notice group once, even when two saved stops share it.
    private static func merged(_ board: SavedStopsBoard, stops: [SavedPlace]) -> (alerts: [Alert], groups: [NoticeGroup]) {
        var seenAlerts = Set<Alert>()
        var alerts: [Alert] = []
        var seenGroups = Set<String>()
        var groups: [NoticeGroup] = []
        for stop in stops {
            for a in board.alerts[stop.id] ?? [] where seenAlerts.insert(a).inserted { alerts.append(a) }
            for g in board.notices[stop.id] ?? [] where seenGroups.insert(g.id).inserted { groups.append(g) }
        }
        return (alerts, groups)
    }
}

/// Each saved stop as a card, as on Nearby: its name, the next departures, "All departures".
struct SavedStopSections: View {
    @Environment(AppState.self) private var app
    let board: SavedStopsBoard
    @Environment(FavoritesStore.self) private var favorites

    var body: some View {
        ForEach(favorites.stops) { stop in
            let entry = board.boards[stop.id]
            let stopId = stop.stopId ?? stop.id
            Section {
                HStack(spacing: 12) {
                    // The stop on the Map tab with its board open (one map); "All departures" below opens its page here.
                    Button { app.showOnMap(stopId: stopId, name: stop.name, coordinate: stop.coordinate) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: stop.name).font(.title3.weight(.bold))
                            if let subtitle = stop.subtitle, !subtitle.isEmpty {
                                Text(verbatim: subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .combine)
                    }
                    .accessibilityIdentifier("savedStop")
                    // Unsaved by its star again, the same star that saved it (owner, 2026-12-10, as the MAUI app and Android):
                    // filled while saved, a tap takes the stop off Home. No swipe or long-press Remove.
                    Button { favorites.toggle(stop) } label: {
                        Label("Save", systemImage: favorites.contains(stop) ? "star.fill" : "star")
                            .labelStyle(.iconOnly)
                            .foregroundStyle(Color.ink)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                            .confirmPulse(favorites.contains(stop))
                    }
                    .accessibilityLabel(Text("Remove"))
                    .accessibilityIdentifier("savedStopStar")
                }
                // Two keys in one row: each takes only its own taps.
                .buttonStyle(.borderless)
                if let pack = entry?.offlinePack {
                    OfflinePackNote(source: pack) { Task { await board.refresh(favorites.stops, force: true) } }
                }
                if let entry {
                    if let error = entry.error, entry.departures.isEmpty {
                        NoticeLoadFailedRow(message: error) { Task { await board.refresh(favorites.stops, force: true) } }
                    } else if entry.departures.isEmpty {
                        Text("No upcoming departures.").foregroundStyle(.secondary)
                    } else {
                        ForEach(entry.departures.prefix(5)) { st in
                            if st.ownTimetable != nil || st.isOfflineTimetable {
                                DepartureRow(stopTime: st)
                            } else {
                                // By value: the trip page is the one `NearbyView` registers.
                                NavigationLink(value: TripTarget(stopTime: st, stationId: stopId, stationName: stop.name,
                                                                 coordinate: stop.coordinate)) {
                                    DepartureRow(stopTime: st)
                                }
                                .linkIndicatorHidden()
                            }
                        }
                        NavigationLink {
                            StopDeparturesView(stopId: stopId, name: stop.name, coordinate: stop.coordinate, exact: stop.exact == true)
                        } label: {
                            Text("All departures").font(.subheadline.weight(.medium))
                        }
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .inkCard()
        }
    }
}

// MARK: - Usual routes, only when something touches them

/// A usual route's card, shown only when its check found a notice or change (a warning line or a price change). A route with
/// nothing to say, a check that failed or one not yet made shows nothing; "Edit usual routes" stays on Trips. The checks
/// are made by the screen (`UsualRouteChecks` is passed in), because a hidden card makes no check of its own.
struct UsualRoutesChangesSection: View {
    let checks: UsualRouteChecks
    @State private var store = UsualRouteStore.shared

    private var touched: [UsualRoute] {
        store.routes.filter { route in
            guard let r = checks.results[route.id] else { return false }
            return r.lines.contains(where: \.warning) || !r.priceLines.isEmpty
        }
    }

    var body: some View {
        let routes = touched
        if !routes.isEmpty {
            Section {
                ForEach(routes) { route in
                    UsualRouteCard(route: route, result: checks.results[route.id]) {
                        Task { await checks.check(route, force: true) }
                    }
                }
            } header: {
                Text("Usual routes")
            }
            .inkCard()
        }
    }
}

// MARK: - Saved places

/// What the "Saved places" section asks the screen to open: the search that sets Home or Work, or adds a shortcut.
@MainActor
@Observable
final class SavedPlaceEditor {
    var settingRole: PlaceRole?
    var addingShortcut = false
}

/// The searches behind `SavedPlacesSection`, attached once to the screen (a row could leave the screen with its sheet).
struct SavedPlaceSheets: ViewModifier {
    @Bindable var editor: SavedPlaceEditor
    @Environment(FavoritesStore.self) private var favorites

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $editor.addingShortcut) {
                PlaceSearchView(title: "Add shortcut", allowCurrentLocation: false) { endpoint in
                    if case .place(let p) = endpoint { favorites.addShortcut(p) }
                }
            }
            .sheet(item: $editor.settingRole) { role in
                PlaceSearchView(title: "Set \(role.title)", allowCurrentLocation: false) { endpoint in
                    if case .place(let p) = endpoint { favorites.set(p, as: role) }
                }
            }
    }
}

/// Home, Work, own shortcuts and other saved places: each opens a route there. Moved here from the Saved screen (now Trips).
struct SavedPlacesSection: View {
    let editor: SavedPlaceEditor
    @Environment(FavoritesStore.self) private var favorites
    @Environment(AppState.self) private var app

    var body: some View {
        Section {
            ForEach(PlaceRole.allCases, id: \.self) { role in
                if let p = favorites.place(for: role) {
                    Button { app.route(to: p, source: .favorite) } label: {
                        PlaceKeyRow(symbol: role.symbol, title: role.title, detail: p.name, routes: true)
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button(role: .destructive) { favorites.clear(role) } label: { Label("Remove", systemImage: "trash") }.tint(Color.danger)
                        Button { editor.settingRole = role } label: { Label("Change", systemImage: "pencil") }
                    }
                    .swipeActions(edge: .leading) { lastConnectionButton(p) }
                    // Change and Remove on a long press too, not only behind a swipe (wish #53).
                    .contextMenu {
                        lastConnectionButton(p)
                        Button { editor.settingRole = role } label: { Label("Change", systemImage: "pencil") }
                        Button(role: .destructive) { favorites.clear(role) } label: { Label("Remove", systemImage: "trash") }
                    }
                    .accessibilityHint("Plans a route to \(role.title)")
                    .tourTarget(role == PlaceRole.allCases.first ? .homeWork : nil)
                } else {
                    Button { editor.settingRole = role } label: {
                        PlaceKeyRow(symbol: "plus", title: L10n.f("Set %@", role.title))
                    }
                    .buttonStyle(.plain)
                    .tourTarget(role == PlaceRole.allCases.first ? .homeWork : nil)
                }
            }
            // Own shortcuts next to Home and Work (#22): a gym, a school, someone's flat.
            ForEach(favorites.shortcuts) { p in
                Button { app.route(to: p, source: .favorite) } label: {
                    PlaceKeyRow(symbol: p.shownSymbol, title: p.name, detail: p.subtitle, routes: true)
                }
                .buttonStyle(.plain)
                .swipeActions {
                    Button(role: .destructive) { favorites.removeShortcut(p.id) } label: {
                        Label("Remove", systemImage: "trash")
                    }.tint(Color.danger)
                }
                .swipeActions(edge: .leading) { lastConnectionButton(p) }
                .contextMenu {
                    lastConnectionButton(p)
                    ShortcutSymbolMenu(place: p)
                    Button(role: .destructive) { favorites.removeShortcut(p.id) } label: {
                        Label("Remove shortcut", systemImage: "minus.circle")
                    }
                }
                .accessibilityHint(L10n.f("Plans a route to %@", p.name))
            }
            // Other saved places (saved from a search or the map).
            ForEach(favorites.places) { p in
                Button { app.route(to: p, source: .favorite) } label: {
                    PlaceKeyRow(symbol: p.shownSymbol, title: p.name, detail: p.subtitle, routes: true)
                }
                .buttonStyle(.plain)
                .swipeActions {
                    Button(role: .destructive) { favorites.remove([p.id]) } label: { Label("Remove", systemImage: "trash") }.tint(Color.danger)
                }
                .swipeActions(edge: .leading) {
                    Button { favorites.set(p, as: .home) } label: { Label("Home", systemImage: "house") }.tint(Color.inkAction)
                    Button { favorites.set(p, as: .work) } label: { Label("Work", systemImage: "briefcase") }.tint(Color.inkAction)
                    lastConnectionButton(p)
                }
                .contextMenu {
                    lastConnectionButton(p)
                    Button { favorites.addShortcut(p) } label: { Label("Make a shortcut", systemImage: "star.circle") }
                    Button(role: .destructive) { favorites.remove([p.id]) } label: { Label("Remove", systemImage: "trash") }
                }
                .accessibilityHint(L10n.f("Plans a route to %@", p.name))
            }
            Button { editor.addingShortcut = true } label: {
                PlaceKeyRow(symbol: "plus", title: L10n.t("Add shortcut"))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("addShortcut")
        } header: {
            Text("Saved places")
        } footer: {
            Text("Shortcuts are also on the Nearby screen, in widgets and in the Shortcuts app.")
        }
        .inkCard()
    }

    /// Tonight's last connection from here to a saved place.
    private func lastConnectionButton(_ p: SavedPlace) -> some View {
        Button { app.lastConnection(to: p) } label: {
            Label("Last connection", systemImage: SmartRouting.Badge.lastConnection.symbol)
        }
        .tint(Color.inkAction)
        .accessibilityIdentifier("lastConnection")
    }
}

// MARK: - Hidden stops

/// The stops taken out of the nearby list, each with Show again (the same list Settings shows).
struct HiddenStopsView: View {
    @AppStorage(NearbyPrefs.hiddenKey) private var stored = ""

    var body: some View {
        let hidden = NearbyPrefs.hidden(stored)
        List {
            Section {
                if hidden.isEmpty {
                    Text(L10n.t("No hidden stops. Hide one from its menu in Nearby (touch and hold the stop)."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(hidden) { stop in
                    HStack {
                        Text(verbatim: stop.name)
                        Spacer()
                        Button(L10n.t("Show again")) { stored = NearbyPrefs.removing(stop.id, from: stored) }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("showStopAgain")
                    }
                }
            } footer: {
                if !hidden.isEmpty {
                    Text(L10n.t("Hidden from Nearby only. Search, the map and routes still use them."))
                }
            }
            .inkCard()
        }
        .readableWidth()
        .inkList()
        .navigationTitle(L10n.t("Hidden stops"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - The trip being followed

/// The trip being followed now, as a card that opens it. Nothing when none runs.
struct ActiveTripSection: View {
    @Environment(TripStore.self) private var trips

    var body: some View {
        if let trip = trips.activeTrip {
            Section("Active trip") {
                NavigationLink { SavedTripView(tripId: trip.id) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(trip.toName, systemImage: "location.north.circle.fill").font(.headline)
                        Text(TripStatus.at(.now, trip.itinerary).headline).font(.subheadline).foregroundStyle(.secondary)
                        if let leg = trip.itinerary.firstTransitLeg { LineBadge(leg) }
                    }
                }
                .accessibilityIdentifier("activeTrip")
            }
            .inkCard()
        }
    }
}

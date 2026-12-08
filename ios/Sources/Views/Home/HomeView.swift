import SwiftUI

/// The Home tab: what matters now, in the order of `HomeSection`. Nothing here is a copy of another
/// screen's data: saved stops and nearby stops read the same sources as the Nearby board and the stop page.
struct HomeView: View {
    @Environment(AppState.self) private var app
    @Environment(FavoritesStore.self) private var favorites
    @Environment(TripStore.self) private var trips
    @Environment(PassStore.self) private var passes
    @Environment(LocationManager.self) private var location
    @State private var nearby: [NearbyStop] = []
    @State private var nearbyFailed = false
    @State private var usualRoutes: [SherlaneJourney] = []
    @State private var stopAlerts: [StopAgencyNotices] = []
    @State private var settingRole: PlaceRole?
    @State private var addingShortcut = false

    var body: some View {
        let now = Date()
        let nextTrip = HomeRules.nextTrip(trips.upcoming(now: now), followedId: trips.activeTripId) { $0.id }
        let validTickets = passes.passes.filter { pass in
            if case .valid = pass.validity(at: now) { return true }
            return false
        }
        let input = HomeInput(hasNextTrip: nextTrip != nil, validTicketCount: validTickets.count,
                              savedStopCount: favorites.stops.count, usualRouteCount: usualRoutes.count,
                              nearbyCount: nearby.count,
                              savedLineOrConnectionCount: favorites.lines.count + favorites.connections.count,
                              savedPlaceCount: favorites.items.filter { !$0.isStop }.count,
                              stopAlertCount: stopAlerts.count)
        let sections = HomeRules.visible(input)

        List {
            ForEach(sections, id: \.self) { section in
                switch section {
                case .stopAlerts:
                    stopAlertsSection
                case .nextTrip:
                    if let nextTrip { nextTripSection(nextTrip, now: now) }
                case .validTickets:
                    Section {
                        PassCards(passes: validTickets, now: now)
                    } header: {
                        Text("Valid now")
                    }
                case .savedStops:
                    Section {
                        ForEach(favorites.stops) { stop in
                            HomeStopBoard(place: stop, isFirst: stop.id == favorites.stops.first?.id)
                        }
                    } header: {
                        Text("Saved stops")
                    }
                case .usualRoutes:
                    Section {
                        ForEach(usualRoutes) { route in
                            HomeUsualRouteCard(route: route)
                        }
                    } header: {
                        Text("Usual routes")
                    }
                case .nearby:
                    Section {
                        ForEach(nearby, id: \.stopId) { stop in
                            HomeNearbyRow(stop: stop, isFirst: stop.stopId == nearby.first?.stopId)
                        }
                        NavigationLink { NearbyView() } label: {
                            Label(L10n.t("All nearby departures"), systemImage: "location.circle")
                        }
                    } header: {
                        Text("Nearby")
                    } footer: {
                        if nearbyFailed {
                            Text("Couldn't load nearby stops.")
                        }
                    }
                case .whereTo:
                    whereToSection
                case .saved:
                    savedSection
                }
            }
            if HomeRules.isEmpty(input) {
                Section {
                    EmptyState(title: L10n.t("Nothing saved yet"), systemImage: "map",
                               message: L10n.t("Flag a stop on the map to see its departures here.")) {
                        Button { app.tab = .map } label: { Label(L10n.t("Open Map"), systemImage: "map") }
                            .buttonStyle(.bordered)
                    }
                }
            }
        }
        .readableWidth()
        .inkList()
        .navigationTitle("Home")
        .screenTrail("Home")
        .withSettingsButton()
        .navigationDestination(for: PassRoute.self) { PassDetailView(passId: $0.id) }
        .navigationDestination(isPresented: Bindable(app).showGoNow) { GoNowView() }
        .sheet(isPresented: $addingShortcut) {
            PlaceSearchView(title: "Add shortcut", allowCurrentLocation: false) { endpoint in
                if case .place(let p) = endpoint { favorites.addShortcut(p) }
            }
        }
        .sheet(item: $settingRole) { role in
            PlaceSearchView(title: "Set \(role.title)", allowCurrentLocation: false) { endpoint in
                if case .place(let p) = endpoint { favorites.set(p, as: role) }
            }
        }
        .task {
            // Nearby stops, usual routes and the notices of saved stops; the board refreshes every 30 seconds while Home is on screen.
            while !Task.isCancelled {
                await refreshNearby()
                await refreshUsualRoutes()
                await refreshStopAlerts()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    // MARK: Sections

    /// Notices of the saved stops: one collapsible group per agency, each notice with its words and the AI note.
    private var stopAlertsSection: some View {
        Section {
            ForEach(stopAlerts) { agency in
                DisclosureGroup {
                    ForEach(Array(agency.notices.enumerated()), id: \.offset) { _, notice in
                        StopNoticeRow(notice: notice)
                    }
                } label: {
                    Label(agency.name, systemImage: "exclamationmark.bubble")
                }
            }
        } header: {
            Text("Alerts for saved stops")
        }
    }

    @ViewBuilder
    private func nextTripSection(_ trip: SavedTrip, now: Date) -> some View {
        let tickets = passes.passes(forTrip: trip.id, at: trip.startTime)
        Section {
            NavigationLink { SavedTripView(tripId: trip.id, detailsFirst: true) } label: { SavedTripRow(trip: trip) }
                .linkIndicatorHidden()
            if let ticket = HomeRules.singleTicket(tickets) {
                Button { app.deepLink = .ticket(ticket.id) } label: { Label(L10n.t("Show ticket"), systemImage: "ticket") }
                    .accessibilityIdentifier("homeShowTicket")
            }
        } header: {
            Text("Next trip")
        }
    }

    private var whereToSection: some View {
        Section {
            Button { app.showPlan = true } label: {
                Label(L10n.t("Where to?"), systemImage: "magnifyingglass")
            }
            .tourTarget(.whereTo)
            .accessibilityIdentifier("whereTo")
            ForEach(PlaceRole.allCases, id: \.self) { role in
                if let p = favorites.place(for: role) {
                    Button { app.route(to: p, source: .favorite) } label: {
                        PlaceKeyRow(symbol: role.symbol, title: role.title, detail: p.name, routes: true)
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button(role: .destructive) { favorites.clear(role) } label: { Label("Remove", systemImage: "trash") }.tint(Color.danger)
                        Button { settingRole = role } label: { Label("Change", systemImage: "pencil") }
                    }
                    .contextMenu {
                        Button { app.lastConnection(to: p) } label: { Label("Last connection", systemImage: SmartRouting.Badge.lastConnection.symbol) }
                        Button { settingRole = role } label: { Label("Change", systemImage: "pencil") }
                        Button(role: .destructive) { favorites.clear(role) } label: { Label("Remove", systemImage: "trash") }
                    }
                    .accessibilityHint("Plans a route to \(role.title)")
                    .tourTarget(role == PlaceRole.allCases.first ? .homeWork : nil)
                } else {
                    Button { settingRole = role } label: {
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
                .contextMenu {
                    ShortcutSymbolMenu(place: p)
                    Button(role: .destructive) { favorites.removeShortcut(p.id) } label: {
                        Label("Remove shortcut", systemImage: "minus.circle")
                    }
                }
                .accessibilityHint(L10n.f("Plans a route to %@", p.name))
            }
            Button { addingShortcut = true } label: {
                PlaceKeyRow(symbol: "plus", title: L10n.t("Add shortcut"))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("addShortcut")
            // Saved places (not stops): one tap plans to them; Home or Work from the swipe.
            ForEach(favorites.places) { p in
                Button { app.route(to: p, source: .favorite) } label: {
                    HStack(spacing: 8) {
                        PlaceLabel(name: p.name, subtitle: p.subtitle, isStop: false)
                        Spacer(minLength: 0)
                    }
                }
                .swipeActions(edge: .leading) {
                    Button { favorites.set(p, as: .home) } label: { Label("Home", systemImage: "house") }.tint(Color.inkAction)
                    Button { favorites.set(p, as: .work) } label: { Label("Work", systemImage: "briefcase") }.tint(Color.inkAction)
                    Button { app.lastConnection(to: p) } label: { Label("Last connection", systemImage: SmartRouting.Badge.lastConnection.symbol) }
                        .tint(Color.inkAction)
                }
                .swipeActions {
                    Button(role: .destructive) { favorites.remove([p.id]) } label: { Label("Remove", systemImage: "trash") }
                        .tint(Color.danger)
                }
                .contextMenu {
                    Button { favorites.addShortcut(p) } label: { Label("Make a shortcut", systemImage: "star.circle") }
                    Button(role: .destructive) { favorites.remove([p.id]) } label: { Label("Remove", systemImage: "trash") }
                }
            }
        } header: {
            Text("Home and Work")
        } footer: {
            Text("Shortcuts are also on the Nearby screen, in widgets and in the Shortcuts app.")
        }
    }

    /// Saved connections and lines: what the Saved screen held before (its places and stops are above).
    private var savedSection: some View {
        Section {
            ForEach(favorites.connections) { c in
                Button { app.route(c) } label: { SavedConnectionRow(connection: c) }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .leading) {
                        Button { app.route(c.reversed) } label: {
                            Label("Way back", systemImage: "arrow.uturn.backward")
                        }.tint(Color.inkAction)
                    }
            }
            ForEach(favorites.lines) { line in
                NavigationLink {
                    // One direction (#21): straight to its next departures there.
                    if line.directionId != nil {
                        LineDeparturesView(line: line)
                    } else {
                        LineDetailView(line: LineRef(saved: line))
                    }
                } label: {
                    SavedLineRow(line: line)
                }
            }
        } header: {
            Text("Saved")
        }
    }

    // MARK: Loading

    /// Stops within 500 m, nearest first, from the same source as the Nearby board.
    private func refreshNearby() async {
        guard let here = await location.freshCoordinate(maxAge: 120, wait: 4) else {
            nearby = []
            nearbyFailed = false
            return
        }
        do {
            let stops = try await NearbyStops.load(at: here, radius: Int(HomeRules.nearbyRadius), limit: NearbyStops.defaultLimit)
            nearby = HomeRules.nearby(stops, savedIds: Set(favorites.stops.compactMap(\.stopId))) { $0.stopId }
            nearbyFailed = false
        } catch {
            nearbyFailed = true
        }
    }

    /// The account's usual routes, when signed in.
    private func refreshUsualRoutes() async {
        guard SherlaneAuth.shared.isSignedIn else {
            usualRoutes = []
            return
        }
        usualRoutes = (try? await SherlaneJourneyService.list(usual: true)) ?? usualRoutes
    }

    /// The notices of each saved stop, grouped by agency. A stop whose notices cannot be read adds none: no alert is invented.
    private func refreshStopAlerts() async {
        var perStop: [[StopNoticeGroup]] = []
        for stop in favorites.stops {
            guard let key = try? TransitousClient.stationKey(fromSaved: stop.stopId ?? stop.id),
                  let groups = try? await TransitGraphClient.shared.stationNotices(stationKey: key) else { continue }
            perStop.append(groups)
        }
        stopAlerts = StopNotices.byAgency(perStop)
    }
}

/// One saved stop with its next departures (up to five), reloaded every 30 seconds while Home is on screen.
private struct HomeStopBoard: View {
    let place: SavedPlace
    var isFirst = false
    @State private var departures: [StopTime] = []
    @State private var failed = false

    var body: some View {
        NavigationLink {
            StopDeparturesView(stopId: place.stopId ?? place.id, name: place.name, coordinate: place.coordinate, exact: place.exact == true)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                PlaceLabel(name: place.name, subtitle: place.subtitle, isStop: true)
                if failed {
                    HStack {
                        Text("Couldn't load departures").font(.subheadline).foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Button(L10n.t("Try again")) { Task { await load() } }
                            .buttonStyle(.borderless)
                    }
                } else if departures.isEmpty {
                    Text("No departures soon").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    ForEach(departures.prefix(5)) { DepartureRow(stopTime: $0) }
                }
            }
        }
        .tourTarget(isFirst ? .departures : nil)
        .task {
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func load() async {
        guard let res = try? await TransitousClient.shared.departures(stopId: place.stopId ?? place.id, count: 20,
                                                                      radius: StopDeparturesView.stationRadius) else {
            failed = true
            return
        }
        departures = StopTime.upcoming(res.stopTimes)
        failed = false
    }
}

/// A nearby stop: its name, distance, and the next departure when the board has one.
private struct HomeNearbyRow: View {
    let stop: NearbyStop
    var isFirst = false

    var body: some View {
        NavigationLink {
            StopDeparturesView(stopId: stop.stopId, name: stop.name, coordinate: stop.coordinate)
        } label: {
            HStack(spacing: 8) {
                PlaceLabel(name: stop.name, subtitle: Fmt.distance(meters: stop.distance), isStop: true)
                Spacer(minLength: 0)
            }
        }
        .tourTarget(isFirst ? .departures : nil)
    }
}

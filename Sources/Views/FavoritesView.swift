import SwiftUI

struct FavoritesView: View {
    @Environment(FavoritesStore.self) private var favorites
    @Environment(AppState.self) private var app
    @Environment(TripStore.self) private var trips
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var removed: FavoritesStore.Removal?
    @State private var adding = false
    @State private var settingRole: PlaceRole?
    @State private var addingShortcut = false
    /// The quiet "Support Publit" card at the end (`SupportNudge`): only after ten arrived trips.
    @State private var showSupport = false
    @State private var openSupport = false
    /// Smart Commute (#444): the connection whose commute is being set, and a learned regular trip.
    @State private var commuteFor: CommuteEdit?
    @State private var suggestion: CommuteLearning.Suggestion?
    /// "New commute": pick the start, then the destination, then the commute sheet (each after the last sheet closed).
    @State private var newCommute: NewCommuteStep?
    @State private var newCommuteNext: NewCommuteStep?
    @State private var newCommuteEdit: CommuteEdit?

    private enum NewCommuteStep: Identifiable {
        case from
        case to(SavedPlace)
        var id: String { if case .to(let p) = self { return "to|\(p.id)" } else { return "from" } }
    }

    private struct CommuteEdit: Identifiable {
        let connection: SavedConnection
        var proposed: Commute?
        /// Save the connection too (a suggestion whose connection is not saved yet).
        var saveConnection = false
        var id: String { connection.id }
    }

    var body: some View {
        List {
            Section {
                ForEach(PlaceRole.allCases, id: \.self) { role in
                    if let p = favorites.place(for: role) {
                        Button { app.route(to: p, source: .favorite) } label: {
                            PlaceKeyRow(symbol: role.symbol, title: role.title, detail: p.name, routes: true)
                        }
                        .buttonStyle(.pressableRow)
                        .swipeActions {
                            Button(role: .destructive) { favorites.clear(role) } label: { Label("Remove", systemImage: "trash") }.tint(Color.danger)
                            Button { settingRole = role } label: { Label("Change", systemImage: "pencil") }
                        }
                        .swipeActions(edge: .leading) {
                            lastConnectionButton(p)
                            commuteButton(from: role)
                        }
                        // Change and Remove on a long press too, not only behind a swipe (wish #53).
                        .contextMenu {
                            lastConnectionButton(p)
                            commuteButton(from: role)
                            Button { settingRole = role } label: { Label("Change", systemImage: "pencil") }
                            Button(role: .destructive) { favorites.clear(role) } label: { Label("Remove", systemImage: "trash") }
                        }
                        .accessibilityHint("Plans a route to \(role.title)")
                        .tourTarget(role == PlaceRole.allCases.first ? .homeWork : role == PlaceRole.allCases.last ? .homeWorkEnd : nil)
                    } else {
                        Button { settingRole = role } label: {
                            PlaceKeyRow(symbol: "plus", title: L10n.f("Set %@", role.title))
                        }
                        .buttonStyle(.pressableRow)
                        .tourTarget(role == PlaceRole.allCases.first ? .homeWork : role == PlaceRole.allCases.last ? .homeWorkEnd : nil)
                    }
                }
                // Smart Commute (#444) where people look for it: with Home and Work set and no commute
                // between them yet, one row sets it up (Elijá 20.12.2026: "nowhere to see how it works").
                if commuteHomeWork == nil, let home = favorites.place(for: .home), let work = favorites.place(for: .work) {
                    Button { editCommute(from: home, to: work) } label: {
                        PlaceKeyRow(symbol: "calendar.badge.clock", title: L10n.t("Set up a commute"),
                                    detail: "\(PlaceRole.home.title) → \(PlaceRole.work.title)")
                    }
                    .buttonStyle(.pressableRow)
                    .accessibilityIdentifier("commuteSetUp")
                }
                // Own shortcuts next to Home and Work (#22): a gym, a school, someone's flat.
                ForEach(favorites.shortcuts) { p in
                    Button { app.route(to: p, source: .favorite) } label: {
                        PlaceKeyRow(symbol: p.shownSymbol, title: p.name, detail: p.subtitle, routes: true)
                    }
                    .buttonStyle(.pressableRow)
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
                .onMove { favorites.moveShortcuts(fromOffsets: $0, toOffset: $1) }
                Button { addingShortcut = true } label: {
                    PlaceKeyRow(symbol: "plus", title: L10n.t("Add shortcut"))
                }
                .buttonStyle(.pressableRow)
                .accessibilityIdentifier("addShortcut")
            } header: {
                Text("Home and Work")
            }

            upcomingTrips

            if let suggestion {
                Section {
                    CommuteSuggestionCard(suggestion: suggestion, open: { accept(suggestion) }, dismiss: {
                        CommuteStore.shared.dismiss(suggestion.key)
                        withAnimation(.snappy(duration: 0.25)) { self.suggestion = nil }
                    })
                }
            }

            commutesSection

            if !plainConnections.isEmpty {
                Section("Connections") {
                    ForEach(plainConnections) { c in
                        Button { app.route(c) } label: { SavedConnectionRow(connection: c) }
                            .buttonStyle(.pressableRow)
                            .swipeActions(edge: .leading) {
                                Button { app.route(c.reversed) } label: {
                                    Label("Way back", systemImage: "arrow.uturn.backward")
                                }.tint(Color.inkAction)
                                Button { commuteFor = CommuteEdit(connection: c) } label: {
                                    Label(L10n.t("Commute"), systemImage: "calendar.badge.clock")
                                }
                            }
                            .contextMenu {
                                Button { app.route(c.reversed) } label: {
                                    Label("Way back", systemImage: "arrow.uturn.backward")
                                }
                                Button { commuteFor = CommuteEdit(connection: c) } label: {
                                    Label(L10n.t("Commute"), systemImage: "calendar.badge.clock")
                                }
                                .accessibilityIdentifier("commuteEdit")
                            }
                    }
                    .onDelete { idx in favorites.removeConnections(idx.map { plainConnections[$0].id }) }
                    // Moving needs the whole list; with commutes listed above it is the subset, so no moving then.
                    .onMove(perform: plainConnections.count == favorites.connections.count
                            ? { favorites.moveConnections(fromOffsets: $0, toOffset: $1) } : nil)
                }
            }

            if !favorites.lines.isEmpty {
                Section("Lines") {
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
                    .onDelete { idx in favorites.removeLines(idx.map { favorites.lines[$0].id }) }
                    .onMove { favorites.moveLines(fromOffsets: $0, toOffset: $1) }
                }
            }
            if favorites.stops.isEmpty && favorites.places.isEmpty && favorites.lines.isEmpty && favorites.connections.isEmpty {
                Section {
                    EmptyState(title: L10n.t("Nothing else saved yet"), systemImage: "star",
                               message: L10n.t("Save stops from their departure board, lines from a trip, connections from Plan, or add places with +."))
                }
            }
            if !favorites.stops.isEmpty {
                Section("Stops") {
                    ForEach(favorites.stops) { s in
                        NavigationLink {
                            StopDeparturesView(stopId: s.stopId ?? s.id, name: s.name, coordinate: s.coordinate, exact: s.exact == true)
                        } label: {
                            SavedStopRow(stop: s)
                        }
                    }
                    .onDelete { idx in removed = favorites.removeFavorites(idx.map { favorites.stops[$0] }) }
                    .onMove { favorites.moveStops(fromOffsets: $0, toOffset: $1) }
                }
            }
            if !favorites.places.isEmpty {
                Section("Places") {
                    ForEach(favorites.places) { p in
                        Button { app.route(to: p, source: .favorite) } label: {
                            HStack(spacing: 8) {
                                PlaceLabel(name: p.name, subtitle: p.subtitle, isStop: false)
                                Spacer(minLength: 0)
                                CoverageMark(point: p.coordinate)
                            }
                        }
                        .swipeActions(edge: .leading) {
                            Button { favorites.set(p, as: .home) } label: { Label("Home", systemImage: "house") }.tint(Color.inkAction)
                            Button { favorites.set(p, as: .work) } label: { Label("Work", systemImage: "briefcase") }.tint(Color.inkAction)
                            lastConnectionButton(p)
                        }
                        .contextMenu {
                            lastConnectionButton(p)
                            Button { favorites.addShortcut(p) } label: { Label("Make a shortcut", systemImage: "star.circle") }
                        }
                    }
                    .onDelete { idx in removed = favorites.removeFavorites(idx.map { favorites.places[$0] }) }
                    .onMove { favorites.movePlaces(fromOffsets: $0, toOffset: $1) }
                }
            }
            // Last, after everything that is the user's own: never between their places and trips.
            if showSupport {
                Section {
                    SupportNudgeCard(open: { openSupport = true }, dismiss: {
                        SupportNudge.dismiss()
                        withAnimation(.snappy(duration: 0.25)) { showSupport = false }
                    })
                }
            }
        }
        .readableWidth()
        .inkList()
        .safeAreaInset(edge: .bottom) {
            if let removed, let first = removed.rows.first {
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                        favorites.restore(removed)
                        self.removed = nil
                    }
                } label: {
                    HStack {
                        Text(verbatim: first.element.name).lineLimit(1)
                        Spacer()
                        Label(UndoManager().undoMenuItemTitle, systemImage: "arrow.uturn.backward")
                    }
                }
                .buttonStyle(.ink)
                .padding(.horizontal)
                .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: removed?.id)
        .task(id: removed?.id) {
            guard let id = removed?.id else { return }
            do { try await Task.sleep(for: .seconds(voiceOver ? 30 : 8)) } catch { return }
            if removed?.id == id { removed = nil }
        }
        .navigationDestination(isPresented: $openSupport) { SupportView() }
        // Back from the support page: after a purchase the card has nothing left to ask.
        .onChange(of: openSupport) { _, open in
            if !open, showSupport, !SupportNudge.shouldShow(supporter: SupportStore.shared.thanked || SupportStore.shared.hasMonthly) {
                withAnimation(.snappy(duration: 0.25)) { showSupport = false }
            }
        }
        .task {
            // Asked of the store only once the card is due at all, so Saved opens without a StoreKit call.
            guard SupportNudge.shouldShow(supporter: false) else { return }
            let store = SupportStore.shared
            if !store.loaded { await store.load() }
            withAnimation(.snappy(duration: 0.25)) {
                showSupport = SupportNudge.shouldShow(supporter: store.thanked || store.hasMonthly)
            }
        }
        .navigationTitle("Saved")
        .screenTrail("Saved")
        .withSettingsButton()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { adding = true } label: { Label("Add", systemImage: "plus") }
            }
        }
        .sheet(item: $commuteFor) { edit in
            CommuteSheet(connection: edit.connection, current: CommuteStore.shared.commute(for: edit.connection.id), proposed: edit.proposed,
                         onSave: edit.saveConnection ? {
                             let c = edit.connection
                             if !favorites.containsConnection(from: c.from, to: c.to) { favorites.toggleConnection(from: c.from, to: c.to) }
                         } : nil)
        }
        .sheet(item: $newCommute, onDismiss: {
            if let next = newCommuteNext { newCommuteNext = nil; newCommute = next }
            else if let edit = newCommuteEdit { newCommuteEdit = nil; commuteFor = edit }
        }) { step in
            switch step {
            case .from:
                PlaceSearchView(title: "Start", allowCurrentLocation: false) { endpoint in
                    if case .place(let p) = endpoint { newCommuteNext = .to(p) }
                }
            case .to(let from):
                PlaceSearchView(title: "Destination", allowCurrentLocation: false) { endpoint in
                    if case .place(let p) = endpoint, p.id != from.id {
                        newCommuteEdit = CommuteEdit(connection: SavedConnection(from: from, to: p),
                                                     saveConnection: !favorites.containsConnection(from: from, to: p))
                    }
                }
            }
        }
        .task(id: "\(trips.travelLog.count)|\(CommuteStore.shared.commutes.count)|\(CommuteStore.shared.dismissed.count)") { learn() }
        .onChange(of: favorites.connections.map(\.id)) { _, ids in CommuteStore.shared.keepOnly(Set(ids)) }
        .sheet(isPresented: $adding) {
            PlaceSearchView(title: "Save a place", allowCurrentLocation: false) { endpoint in
                if case .place(let p) = endpoint, !favorites.contains(p) { favorites.toggle(p) }
            }
        }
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
    }

    /// Saved trips still to come, right below Home and Work; past ones on their own screen.
    @ViewBuilder
    private var upcomingTrips: some View {
        let upcoming = trips.upcoming()
        // No section at all while nothing is saved (UI polish 10.12.2026: no explaining footer).
        if !upcoming.isEmpty || !trips.past().isEmpty || !trips.lostTime.isEmpty {
        Section {
            ForEach(upcoming) { t in
                NavigationLink { SavedTripView(tripId: t.id, detailsFirst: true) } label: { SavedTripRow(trip: t) }
                    .linkIndicatorHidden()
            }
            .onDelete { idx in idx.map { upcoming[$0].id }.forEach { id in
                LeaveReminder.cancel(id); Task { await LiveTripActivity.end(id) }; trips.remove(id)
            } }
            if !trips.past().isEmpty || !trips.lostTime.isEmpty || !trips.travelLog.isEmpty {
                NavigationLink { PastTripsView() } label: {
                    Label("Your statistics", systemImage: "chart.bar.xaxis")
                }
                .accessibilityIdentifier("pastTrips")
            }
        } header: {
            Text("Upcoming trips")
        }
        }
    }

    /// A learned regular trip, unless switched off, put away or already a commute.
    private func learn() {
        guard CommuteLearning.isEnabled else { suggestion = nil; return }
        let store = CommuteStore.shared
        var skip = store.dismissed
        for c in favorites.connections where store.commute(for: c.id) != nil {
            skip.insert(CommuteLearning.key(from: c.from.coordinate, to: c.to.coordinate))
        }
        suggestion = CommuteLearning.suggest(trips.travelLog, skip: skip, now: Date())
    }

    /// "Make this a commute?": opens its commute; Save there also saves the connection (with your saved place where one is close).
    private func accept(_ s: CommuteLearning.Suggestion) {
        func place(_ end: TravelLog.End) -> SavedPlace {
            if let near = favorites.items.min(by: { $0.coordinate.distance(to: end.coordinate) < $1.coordinate.distance(to: end.coordinate) }),
               near.coordinate.distance(to: end.coordinate) <= 250 {
                return near
            }
            return SavedPlace(id: UUID().uuidString, name: end.name, subtitle: nil, lat: end.lat, lon: end.lon, stopId: end.stopId)
        }
        let from = place(s.from), to = place(s.to)
        let c = SavedConnection(from: from, to: to)
        // Saved only on Save in the sheet: Cancel leaves Saved as it was.
        commuteFor = CommuteEdit(connection: c, proposed: s.commute, saveConnection: !favorites.containsConnection(from: from, to: to))
    }

    /// Saved connections that are no commute (those are listed under "Commutes").
    private var plainConnections: [SavedConnection] {
        favorites.connections.filter { CommuteStore.shared.commute(for: $0.id) == nil }
    }

    /// Commutes (#444, Elijá 21.12.2026: their own place): each with its days and time and the next connections live;
    /// tapping plans its next commute day, swiping edits it or plans the way back. "New commute" sets one up from any
    /// start to any destination.
    @ViewBuilder
    private var commutesSection: some View {
        let store = CommuteStore.shared
        let list = favorites.connections.filter { store.commute(for: $0.id) != nil }
        Section {
            ForEach(list) { c in
                let commute = store.commute(for: c.id) ?? Commute(weekdays: [], arriveBy: 0)
                Button { app.route(c, commute: commute) } label: { CommuteRow(connection: c, commute: commute) }
                    .buttonStyle(.pressableRow)
                    .swipeActions {
                        Button(role: .destructive) {
                            store.set(nil, for: c.id)
                            CommuteMonitor.cancel(c.id)
                        } label: { Label(L10n.t("Remove commute"), systemImage: "trash") }.tint(Color.danger)
                    }
                    .swipeActions(edge: .leading) {
                        Button { commuteFor = CommuteEdit(connection: c) } label: { Label("Edit", systemImage: "pencil") }
                            .tint(Color.inkAction)
                        Button { app.route(c.reversed) } label: { Label("Way back", systemImage: "arrow.uturn.backward") }
                    }
                    .contextMenu {
                        Button { commuteFor = CommuteEdit(connection: c) } label: { Label("Edit", systemImage: "pencil") }
                            .accessibilityIdentifier("commuteEdit")
                        Button { app.route(c.reversed) } label: { Label("Way back", systemImage: "arrow.uturn.backward") }
                        Button(role: .destructive) {
                            store.set(nil, for: c.id)
                            CommuteMonitor.cancel(c.id)
                        } label: { Label(L10n.t("Remove commute"), systemImage: "trash") }
                    }
            }
            Button { newCommute = .from } label: {
                PlaceKeyRow(symbol: "plus", title: L10n.t("New commute"))
            }
            .buttonStyle(.pressableRow)
            .accessibilityIdentifier("commuteNew")
        } header: {
            Text(L10n.t("Commutes"))
        }
    }

    /// The commute between Home and Work in either direction, if one is set.
    private var commuteHomeWork: Commute? {
        guard let home = favorites.place(for: .home), let work = favorites.place(for: .work) else { return nil }
        let store = CommuteStore.shared
        return store.commute(for: SavedConnection(from: home, to: work).id) ?? store.commute(for: SavedConnection(from: work, to: home).id)
    }

    /// The commute sheet for a connection between two saved places; Save also saves the connection.
    private func editCommute(from: SavedPlace, to: SavedPlace) {
        let c = SavedConnection(from: from, to: to)
        commuteFor = CommuteEdit(connection: c, saveConnection: !favorites.containsConnection(from: from, to: to))
    }

    /// "Commute" on Home (to Work) and on Work (to Home), once both are set.
    @ViewBuilder
    private func commuteButton(from role: PlaceRole) -> some View {
        let other: PlaceRole = role == .home ? .work : .home
        if let from = favorites.place(for: role), let to = favorites.place(for: other) {
            Button { editCommute(from: from, to: to) } label: {
                Label(L10n.t("Commute"), systemImage: "calendar.badge.clock")
            }
        }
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

/// "Your statistics" (Dec 2026): the charts of the user's own trips, the "Lost time" card (#321) and the
/// trips that are over, newest first. Swipe right on a trip to plan the same route again next week.
struct PastTripsView: View {
    @Environment(AppState.self) private var app
    @Environment(TripStore.self) private var trips

    var body: some View {
        let past = Array(trips.past().prefix(50))
        List {
            TravelStatsSections()
            // Lost time (#321): what delays cost these trips.
            if !past.isEmpty || !trips.lostTime.isEmpty { LostTimeSection() }
            if !past.isEmpty { Section {
                ForEach(past) { t in
                    NavigationLink { SavedTripView(tripId: t.id) } label: { SavedTripRow(trip: t).opacity(0.7) }
                        .swipeActions(edge: .leading) {
                            Button { planAgain(t) } label: { Label("Plan again", systemImage: "arrow.clockwise") }
                                .tint(Color.inkAction)
                        }
                }
                .onDelete { idx in idx.map { past[$0].id }.forEach(trips.remove) }
            } header: {
                Text("Past trips")
            } }
        }
        .readableWidth()
        .inkList()
        .onAppear { trips.recordLostTime() }
        .navigationTitle("Your statistics")
        .screenTrail("Your statistics")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Same route again: same places, next week at the same time, in the Plan tab.
    private func planAgain(_ t: SavedTrip) {
        app.plan.from = .place(SavedPlace(id: "trip-from-\(t.id)", name: t.fromName, subtitle: nil,
            lat: t.itinerary.legs.first?.from.lat ?? 0, lon: t.itinerary.legs.first?.from.lon ?? 0, stopId: nil))
        app.plan.to = .place(SavedPlace(id: "trip-to-\(t.id)", name: t.toName, subtitle: nil,
            lat: t.itinerary.legs.last?.to.lat ?? 0, lon: t.itinerary.legs.last?.to.lon ?? 0, stopId: nil))
        app.plan.timeMode = .departAt
        app.plan.date = PlanView.nextOccurrence(of: t.startTime)
        app.plan.searchStarted = true
        app.tab = .plan
    }
}

/// Picks the symbol of an own shortcut.
struct ShortcutSymbolMenu: View {
    let place: SavedPlace
    @Environment(FavoritesStore.self) private var favorites

    var body: some View {
        Menu {
            ForEach(SavedPlace.shortcutSymbols, id: \.self) { symbol in
                Button { favorites.setSymbol(symbol, for: place.id) } label: { Image(systemName: symbol) }
            }
        } label: {
            Label("Icon", systemImage: place.shownSymbol)
        }
    }
}

/// A saved line: badge, its direction (when saved for one) and stop, and the next times there.
struct SavedLineRow: View {
    let line: SavedLine
    @State private var next: [StopTime] = []

    var body: some View {
        HStack(spacing: 10) {
            LineBadge(line)
            VStack(alignment: .leading, spacing: 1) {
                if let h = line.headsign { Text(verbatim: "→ \(h)").font(.subheadline.weight(.semibold)).lineLimit(1) }
                Text(L10n.f("At %@", line.stopName)).font(line.headsign == nil ? .body : .caption)
                    .foregroundStyle(line.headsign == nil ? .primary : .secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if !next.isEmpty {
                Text(verbatim: next.prefix(2).map { Fmt.time($0.departureTime, tz: $0.place.tz) }.joined(separator: " · "))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(next.first?.realTime == true ? Color.live : .secondary)
            }
        }
        .task(id: line.id) {
            // Only for a line saved in one direction: the times say when to leave.
            guard line.directionId != nil,
                  let res = try? await TransitousClient.shared.departures(stopId: line.stopId, count: 60,
                                                                          radius: StopDeparturesView.stationRadius) else { return }
            next = Array(StopTime.upcoming(res.stopTimes).filter { line.matches($0) && !$0.isCancelled }.prefix(2))
        }
    }

    /// "→ Destination · At Stop", or "At Stop" for every direction.
    static func subtitle(_ line: SavedLine) -> String {
        let at = L10n.f("At %@", line.stopName)
        return line.headsign.map { "→ \($0) · \(at)" } ?? at
    }
}

/// A saved stop: its name and, at the right, the next two departures from there (line and time, green
/// when live), so Saved says something before a tap. Loaded each time the row appears; the client keeps answers for some seconds, so scrolling back asks nothing new.
struct SavedStopRow: View {
    let stop: SavedPlace
    @State private var next: [StopTime] = []

    var body: some View {
        HStack(spacing: 8) {
            PlaceLabel(name: stop.name, subtitle: stop.subtitle, isStop: true)
            Spacer(minLength: 4)
            CoverageMark(point: stop.coordinate)
            if !next.isEmpty {
                VStack(alignment: .trailing, spacing: 3) {
                    ForEach(next) { st in
                        HStack(spacing: 6) {
                            LineBadge(st, compact: true).fixedSize()
                            Text(verbatim: Fmt.time(st.departureTime, tz: st.place.tz))
                                .font(.subheadline.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(st.realTime ? Color.live : .secondary)
                        }
                    }
                }
                // The times keep their width, the stop's name gives way: a long line name ("SIM26") never wraps.
                .fixedSize()
                .accessibilityElement(children: .combine)
            }
        }
        .task(id: stop.id) {
            guard let res = try? await TransitousClient.shared.departures(
                stopId: stop.stopId ?? stop.id, count: 12,
                radius: stop.exact == true ? nil : StopDeparturesView.stationRadius) else { return }
            next = Array(StopTime.upcoming(res.stopTimes).filter { !$0.isCancelled }.prefix(2))
        }
    }
}

/// A saved connection: from → to, and when the next one leaves (with its first line).
struct SavedConnectionRow: View {
    let connection: SavedConnection
    /// Smart Commute (#444): its days and arrival time, shown under the destination.
    var commute: Commute? = nil
    @State private var next: Itinerary?
    @State private var loaded = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.swap")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.ink)
                .frame(width: 34, height: 34)
                .background(Color.inkFill, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: connection.from.name).font(.body.weight(.semibold)).lineLimit(1)
                Text(verbatim: "→ " + connection.to.name).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                if let commute {
                    Label(CommuteSchedule.summary(commute), systemImage: "calendar.badge.clock")
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        .accessibilityIdentifier("commuteSummary")
                }
            }
            Spacer(minLength: 4)
            if let next {
                VStack(alignment: .trailing, spacing: 2) {
                    if let leg = next.firstTransitLeg { LineBadge(leg) }
                    Text(Fmt.time(next.firstDeparture ?? next.startTime))
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(next.hasRealtime ? Color.live : .primary)
                }
            } else if !loaded {
                ProgressView().controlSize(.small)
            }
        }
        .frame(minHeight: 46)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .task(id: connection.id) {
            let res = try? await TransitousClient.shared.plan(
                from: connection.from.coordinate, to: connection.to.coordinate, time: nil, arriveBy: false,
                stops: PlanStops(from: connection.from.stopId, to: connection.to.stopId))
            next = res?.itineraries.first { !$0.isCancelled && ($0.firstDeparture ?? $0.startTime) > .now.addingTimeInterval(-60) }
            loaded = true
        }
    }
}

/// A commute in Saved (#444): start → destination, "Mon–Fri · arrive 8:30 · U1" and the next three connections from now
/// (on its line first, when one is set), live times in the live colour.
struct CommuteRow: View {
    let connection: SavedConnection
    let commute: Commute
    @State private var next: [Itinerary] = []
    @State private var loaded = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "calendar.badge.clock")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color(white: 0.07))
                .frame(width: 34, height: 34)
                .background(Color.signature, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: connection.from.name).font(.body.weight(.semibold)).lineLimit(1)
                Text(verbatim: "→ " + connection.to.name).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                Text(verbatim: CommuteSchedule.summary(commute)).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    .accessibilityIdentifier("commuteSummary")
                if !next.isEmpty {
                    HStack(spacing: 6) {
                        if let leg = next.first?.firstTransitLeg { LineBadge(leg) }
                        ForEach(next) { it in
                            Text(Fmt.time(it.firstDeparture ?? it.startTime))
                                .font(.subheadline.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(it.hasRealtime ? Color.live : .primary)
                        }
                    }
                    .padding(.top, 2)
                    .accessibilityIdentifier("commuteNext")
                } else if !loaded {
                    ProgressView().controlSize(.small).padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .task(id: "\(connection.id)|\(commute.line ?? "")") {
            let res = try? await TransitousClient.shared.plan(
                from: connection.from.coordinate, to: connection.to.coordinate, time: nil, arriveBy: false,
                stops: PlanStops(from: connection.from.stopId, to: connection.to.stopId))
            let upcoming = (res?.itineraries ?? []).filter { !$0.isCancelled && ($0.firstDeparture ?? $0.startTime) > .now.addingTimeInterval(-60) }
            let onLine = commute.line.map { l in upcoming.filter { $0.firstTransitLeg?.lineName == l } } ?? []
            next = Array((onLine.isEmpty ? upcoming : onLine).prefix(3))
            loaded = true
        }
    }
}

/// "Support Publit" at the end of Saved, once Publit has helped for a while (`SupportNudge`): a row that
/// opens the support page (heart, why support matters in one sentence) and under it "Not now", which puts
/// it away for half a year; a swipe does the same. Two rows, one key each: two keys inside one list row
/// would both answer a tap.
private struct SupportNudgeCard: View {
    let open: () -> Void
    let dismiss: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "heart.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(white: 0.07))
                    .frame(width: 34, height: 34)
                    .background(Color.signature, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Support Publit").font(.body.weight(.semibold)).foregroundStyle(.primary)
                    Text("Publit has no ads and no tracking. Your support pays for servers and keeps development going.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    .padding(.top, 10)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableRow)
        .swipeActions {
            Button(action: dismiss) { Label("Not now", systemImage: "xmark") }
        }
        .accessibilityIdentifier("supportNudge")
        Button(action: dismiss) {
            Text("Not now").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableRow)
        .accessibilityIdentifier("supportNudgeHide")
    }
}

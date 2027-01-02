import SwiftUI

struct NearbyView: View {
    @Environment(LocationManager.self) private var location
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(FavoritesStore.self) private var favorites
    @Environment(TripStore.self) private var trips
    /// The live bar is showing the trip already: no second card for it.
    @Environment(\.liveBarInset) private var liveBarInset
    @State private var isVisible = false
    @State private var notices = PublitNoticeStore.shared
    @State private var searching = false
    @State private var openedStop: StopTarget?
    /// A line found by name in the stop search (#428).
    @State private var openedLine: LineRef?
    /// The lines of the board, for the stop search (#428).
    @State private var nearbyLines: [LineRef] = []
    @State private var showMap = false
    /// "I'm already on board": pick the vehicle you sit in and plan on from it.
    @State private var showsAboard = false
    /// The station map grows out of the map at the top (iOS 18).
    @Namespace private var mapZoom
    @AppStorage(NearbyMap.defaultsKey) private var showNearbyMap = true
    @AppStorage(MapAtTop.defaultsKey) private var mapAtTop = MapAtTop.defaultValue
    /// The iPad layout has its own big map behind the panel: there the board stays a plain list.
    @Environment(WideMapState.self) private var wideMap: WideMapState?
    @State private var groups: [StopGroup] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    /// Mode filter, kept between launches ("I never take the bus").
    @AppStorage("nearbyModes") private var storedModes = ""
    /// Stops hidden for good (wish #38) and kinds shown less (wish #39), see `NearbyPrefs`.
    @AppStorage(NearbyPrefs.hiddenKey) private var storedHidden = ""
    @AppStorage(NearbyPrefs.lessKey) private var storedLess = ""
    /// Lines hidden for good (tester feedback 12.12.2026), see `NearbyPrefs.HiddenLine`.
    @AppStorage(NearbyPrefs.hiddenLinesKey) private var storedHiddenLines = ""
    @AppStorage(NearbyPrefs.foldedKey) private var storedFolded = ""
    /// #430: stops ordered by their next departure instead of by distance.
    @AppStorage(NearbyPrefs.soonestKey) private var soonestFirst = false
    @AppStorage(NearbyPrefs.withinKey) private var withinMinutes = 0
    @State private var lessOpen = false
    private var hiddenStops: [NearbyPrefs.HiddenStop] { NearbyPrefs.hidden(storedHidden) }
    private var lessKinds: Set<ModeGroup> { NearbyPrefs.less(storedLess) }
    /// Modes seen around here, so the chips offer only what runs nearby.
    @State private var seenGroups: Set<ModeGroup> = []
    /// Last answer, to re-filter at once when a chip is tapped.
    @State private var lastStopTimes: [StopTime] = []
    @State private var lastCenter: LatLon?
    /// Distance to the nearest departures when they are beyond `Reach.farDistance`: said above the board.
    @State private var farDistance: Double?

    private var filter: ModeFilter { ModeFilter(storageValue: storedModes) }
    private var filterBinding: Binding<ModeFilter> {
        Binding(get: { ModeFilter(storageValue: storedModes) }, set: { storedModes = $0.storageValue })
    }
    private var availableGroups: [ModeGroup] {
        ModeGroup.allCases.filter { seenGroups.contains($0) || filter.included.contains($0) }
    }

    /// Where and when the board was last requested. A refined GPS fix does not restart a running request.
    @State private var loadedCenter: LatLon?
    @State private var loadedAt = Date.distantPast
    @State private var loadedModes = ""
    @State private var refreshes = BoardRefresh()

    /// Reload after moving this far (metres) or after `refreshInterval` seconds.
    static let reloadDistance = 150.0
    static var refreshInterval: TimeInterval { Energy.interval(30) }

    /// iPhone with the map on: the map is the picture at the top and the board scrolls over it
    /// (`MapHero`). A tap on it or the expand key opens the station map. Before, the board was a
    /// panel to drag over the map; dragging it opened the search by mistake and moved the map along.
    private var mapLayout: Bool { showNearbyMap && wideMap == nil && !location.isDenied }
    /// The map is really there, not hidden with its key (#510).
    private var mapShown: Bool { MapAtTop.slot(hasMap: mapLayout, shown: mapAtTop) == .map }

    var body: some View {
        let hasFix = location.hasFix
        ScrollViewReader { proxy in
            board(hero: mapLayout)
                // The tour's departures step: the nearest station in view, not under the live bar;
                // the steps before it scroll back up to the field and the map key.
                .onChange(of: TourGuide.shared.step?.id) { old, id in
                    if id == "departures", let first = shownStops.main.first?.id {
                        withAnimation(.smooth(duration: 0.35)) { proxy.scrollTo(first, anchor: .center) }
                    } else if old == "departures", id == "whereTo" || id == "map" {
                        withAnimation(.smooth(duration: 0.35)) { proxy.scrollTo(Self.whereToRow, anchor: .bottom) }
                    }
                }
        }
        .navigationTitle("Nearby")
        .navigationBarTitleDisplayMode(mapLayout ? .inline : .automatic)
        .screenTrail("Nearby")
        .withSettingsButton()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showMap = true } label: { Label("Station map", systemImage: "map") }
                    .accessibilityIdentifier("stationMapKey")
                    // With the map on top the tour points at the key on the map instead, as on Android.
                    .tourTarget(mapShown ? nil : .stationMap)
            }
        }
        // The search opens as a page of its own, not as a window over the board.
        .navigationDestination(isPresented: $searching) {
            PlaceSearchView(title: "Where to?", allowCurrentLocation: false, embedded: true) { endpoint in
                // Back from the search without a second slide, then on to the routes.
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { searching = false }
                Task {
                    try? await Task.sleep(for: .milliseconds(120))
                    go(endpoint)
                }
            }
        }
        .navigationDestination(isPresented: Bindable(app).showGoNow) { GoNowView() }
        .navigationDestination(item: $openedLine) { line in LineDetailView(line: line) }
        .navigationDestination(item: $openedStop) { s in
            StopDeparturesView(stopId: s.id, name: s.name, coordinate: s.coordinate, exact: s.exact)
        }
        .navigationDestination(for: TripTarget.self) { t in
            TripView(stopTime: t.stopTime, stationId: t.stationId, stationName: t.stationName, stationCoordinate: t.coordinate)
        }
        .sheet(isPresented: $showsAboard) { AboardView() }
        .fullScreenCover(isPresented: $showMap) { StationMapView().modifier(MapZoomDestination(zoom: mapShown ? mapZoom : nil)) }
        // "Route here/from here" on a map stop switches to Plan: the map closes so Plan is visible.
        .onChange(of: app.tab) { if app.tab != .nearby { showMap = false } }
        .refreshable {
            // A pull far enough to open the station map is no refresh: reloading under the opening map made it stutter.
            try? await Task.sleep(for: .milliseconds(80))
            guard !showMap else { return }
            await load(force: true)
        }
        .onChange(of: storedModes) {
            // Show the matching part of the current board at once, then ask the server for more.
            if let c = lastCenter { regroup(lastStopTimes, around: c) }
        }
        .onChange(of: storedHiddenLines) {
            // A line hidden (or shown again): the board without it at once, then a fresh one,
            // which looks further when nothing else leaves nearby.
            if let c = lastCenter { regroup(lastStopTimes, around: c) }
            Task { await load(force: true) }
        }
        .onAppear { isVisible = true; CalendarSuggestions.shared.refresh(here: location.coordinate) }
        .onDisappear { isVisible = false }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, isVisible { CalendarSuggestions.shared.refresh(here: location.coordinate) }
        }
        .onChange(of: wantsHeading, initial: true) { _, on in location.setHeading(on, for: "nearby") }
        // The first location wakes the board immediately. Better fixes leave a running request alone.
        .task(id: "\(refreshEnabled)|\(storedModes)|\(hasFix)") {
            guard refreshEnabled else { return }
            if location.isDenied { app.firstBoardReady = true }
            await showLastBoard()
            guard hasFix else { return }
            // One loop for the screen. Before, every ~100 m change of the first, still improving GPS
            // fixes cancelled the running request and started over, so the board took many seconds.
            while !Task.isCancelled {
                await load()
                // Once GPS is available, one wake-up every five seconds is enough to notice
                // movement; server requests remain capped at once per 30 seconds.
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private static let whereToRow = "whereToRow"

    /// The stations of the list and the map, only those with a departure soon when that is chosen.
    private var soonGroups: [StopGroup] { NearbyPrefs.within(groups, minutes: withinMinutes, now: Date()) }

    /// The stations on the board: the main ones, and those of kinds shown less (folded).
    private var shownStops: (main: [StopGroup], folded: [StopGroup]) {
        let visible = NearbyPrefs.visible(soonGroups, hidden: hiddenStops)
        return NearbyPrefs.split(soonestFirst ? NearbyPrefs.bySoonest(visible, now: Date()) : visible, less: lessKinds)
    }

    /// The time filter alone leaves the board empty: there are stops, and not all of them are hidden.
    private var nothingSoon: Bool {
        NearbyPrefs.visible(soonGroups, hidden: hiddenStops).isEmpty && !NearbyPrefs.visible(groups, hidden: hiddenStops).isEmpty
    }

    /// The closest stop on the board, which gets the logo's dot also when the order is by departure.
    private func nearestId(_ stops: [StopGroup]) -> String? {
        guard soonestFirst else { return stops.first?.id }
        return stops.min { ($0.distance ?? .infinity) < ($1.distance ?? .infinity) }?.id
    }

    /// The commute for the card at the top (its connection must still be saved).
    private var commuteToday: (connection: SavedConnection, snapshot: CommuteSnapshot)? {
        let store = CommuteStore.shared
        let saved = favorites.connections.filter { store.commute(for: $0.id) != nil }
        guard !saved.isEmpty, let pick = CommuteSchedule.card(store.snapshots, ids: Set(saved.map(\.id)), now: Date()),
              let connection = saved.first(where: { $0.id == pick.id }) else { return nil }
        return (connection, pick.snapshot)
    }

    /// The board: where to, your next trip, notes, mode chips and the stations with their departures.
    /// With `hero` the map is the picture at its top.
    private func board(hero: Bool) -> some View {
        List {
            if hero { MapHeroSpace() }
            goSection(search: true)
            activeTripSection
            OfflineNote()
            // Smart Commute (#444): the next planned commute, when to leave and whether its ride is late.
            if let today = commuteToday {
                CommuteTodayCard(connection: today.connection, snapshot: today.snapshot) {
                    app.route(today.connection, arriveBy: today.snapshot.target,
                              departs: CommuteStore.shared.commute(for: today.connection.id)?.departs ?? false)
                }
                .coverageRow()
            }
            // A notice from Publit to everyone (publit.eu/hinweise), until it is closed or expires.
            if let notice = notices.current() {
                PublitNoticeCard(notice: notice) {
                    withAnimation(.snappy(duration: 0.25)) { notices.dismiss(notice.id) }
                }
                .coverageRow()
            }
            // Where you are, data is missing: the board below may be only a part of what runs.
            if !location.isDenied, let notice = CoverageGuide.notice(at: location.coordinate) {
                CoverageBanner(notices: [notice]).coverageRow()
            }
            if !location.isDenied, availableGroups.count > 1 || filter.isActive || soonestFirst || withinMinutes > 0 || groups.count > 1 {
                ModeFilterBar(available: availableGroups, filter: filterBinding, soonestFirst: $soonestFirst, withinMinutes: $withinMinutes).chipRow()
            }
            if location.isDenied {
                EmptyState(title: L10n.t("Location is off"), systemImage: "location.slash",
                           message: L10n.t("Allow location access in Settings to see departures near you. Trip planning works without it.")) {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .buttonStyle(.soft)
                }
                // Wish #52 (#337): without location, any stop's departures right here, no detour via the map.
                NearbyStopSearch { openedStop = $0 }
            } else if groups.isEmpty {
                if let errorMessage {
                    EmptyState(title: L10n.t("Departures unavailable"), systemImage: "exclamationmark.triangle", message: errorMessage)
                } else if isLoading || !location.hasFix {
                    LogoLoader()
                } else if filter.isActive {
                    EmptyState(title: L10n.t("No departures for these modes"), systemImage: "line.3.horizontal.decrease.circle",
                               message: filter.summary) {
                        Button("Show all modes") { storedModes = "" }.buttonStyle(.soft)
                    }
                } else {
                    EmptyState(title: L10n.t("No departures nearby"), systemImage: "tram",
                               message: L10n.t("No departures within 5 km. The station map shows stops further away.")) {
                        Button("Station map") { showMap = true }.buttonStyle(.soft)
                    }
                }
            } else if nothingSoon {
                EmptyState(title: L10n.f("No departures in the next %lld min", withinMinutes), systemImage: "clock") {
                    Button("Show all stops") { withinMinutes = 0 }.buttonStyle(.soft)
                        .accessibilityIdentifier("nearbyWithinOff")
                }
            }
            if !groups.isEmpty, let farDistance {
                // Far is not empty: the stops are listed, with how long the walk is.
                InlineNotice(text: Reach.farNote(meters: farDistance), systemImage: "figure.walk")
                    .accessibilityIdentifier("nearbyFarNote")
            }
            if !groups.isEmpty, errorMessage != nil, !Connectivity.shared.isOffline {
                Label("Couldn't refresh. Times may be out of date.", systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            let shown = shownStops
            // Wish 74: "Wiesbaden Kirchgasse", "Wiesbaden Webergasse" … read as "Kirchgasse", "Webergasse".
            let town = CityPrefix.dominant(groups.map(\.name))
            let folded = NearbyPrefs.folded(storedFolded)
            let nearest = nearestId(shown.main)
            ForEach(shown.main) { group in
                stopCard(group, nearest: group.id == nearest, town: town, folded: folded.contains(group.id))
            }
            // Wish #39: stops served only by kinds shown less, folded into one row below the others.
            if !shown.folded.isEmpty {
                Section {
                    Button {
                        withAnimation(.snappy(duration: 0.25)) { lessOpen.toggle() }
                    } label: {
                        HStack {
                            Label(L10n.f("%lld more stops: %@", shown.folded.count,
                                         ModeGroup.allCases.filter(lessKinds.contains).map(\.title).joined(separator: ", ")),
                                  systemImage: lessOpen ? "chevron.down" : "chevron.right")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressableRow)
                    .accessibilityIdentifier("nearbyLessRow")
                    Button(L10n.t("Show normally")) { storedLess = "" }
                        .font(.footnote)
                        .accessibilityIdentifier("nearbyLessUndo")
                }
                .inkCard()
                if lessOpen {
                    ForEach(shown.folded) { group in stopCard(group, nearest: false, town: town, folded: folded.contains(group.id)) }
                }
            }
            // Another stop's departures, without the detour via the station map (#337). Under the board:
            // "Where to now?" already heads it, and the stops around you come first.
            if !location.isDenied {
                NearbyStopSearch(lines: nearbyLines, onOpenLine: { openedLine = $0 }) { openedStop = $0 }
            }
        }
        .readableWidth()
        // Pulled far down, the board gives way to the station map (#17).
        .inkList(hero: hero, pullToExpand: true, zoom: mapZoom, tourTarget: .stationMap, onExpand: { showMap = true }) { insets in
            NearbyMap(here: location.coordinate, groups: soonGroups, onOpenStation: { openedStop = StopTarget($0) }, preview: true,
                      heading: location.heading)
                .safeAreaPadding(insets)
        }
        .tint(Color.ink)
    }

    /// One stop's card: its name and distance, the next departures, "All departures".
    @ViewBuilder
    private func stopCard(_ group: StopGroup, nearest: Bool, town: String? = nil, folded: Bool = false) -> some View {
        Section {
            // Ink & Dot: the station heads its own card instead of a grey header above it.
            // Tap the station for its page; the arrow plans a route there from here, now.
            HStack(spacing: 12) {
                Button { openedStop = StopTarget(group) } label: {
                    StopGroupHeader(group: group, nearest: nearest, title: CityPrefix.short(group.name, prefix: town))
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("nearbyStation")
                // Wish 74: a stop folded to its name; its departures open again with a tap.
                Button {
                    withAnimation(.snappy(duration: 0.25)) { storedFolded = NearbyPrefs.togglingFold(group.id, in: storedFolded) }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(folded ? -90 : 0))
                        .frame(width: 32, height: 40)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text(folded ? "Show departures" : "Fold stop"))
                .accessibilityIdentifier("nearbyFold")
                Button { go(.place(StopTarget(group).place)) } label: {
                    Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.ink)
                        .frame(width: 40, height: 40)
                        .raisedKey(radius: 20)
                }
                .accessibilityLabel(Text("Route here"))
                .accessibilityIdentifier("nearbyRouteHere")
            }
            .buttonStyle(.borderless)
            .tint(.primary)
            .tourTarget(nearest ? .departures : nil)
            .id(group.id)
            .contextMenu {
                Button { go(.place(StopTarget(group).place)) } label: {
                    Label("Route here", systemImage: "arrow.triangle.turn.up.right.diamond")
                }
                Button { openedStop = StopTarget(group) } label: {
                    Label("All departures", systemImage: "list.bullet")
                }
                Button {
                    withAnimation(.snappy(duration: 0.25)) { storedFolded = NearbyPrefs.togglingFold(group.id, in: storedFolded) }
                } label: {
                    Label(folded ? "Show departures" : "Fold stop", systemImage: folded ? "chevron.down" : "chevron.up")
                }
                // Wish #39: a kind of transport less prominent, not off.
                ForEach(NearbyPrefs.kinds(at: group).filter { !lessKinds.contains($0) && $0 != .other }) { kind in
                    Button {
                        storedLess = NearbyPrefs.encode(lessKinds.union([kind]))
                    } label: {
                        Label(L10n.f("Show %@ less", kind.title), systemImage: "arrow.down.to.line")
                    }
                }
                // Wish #38: gone from Nearby for good; Settings → Stations brings it back.
                Button(role: .destructive) {
                    withAnimation { storedHidden = NearbyPrefs.adding(group, to: storedHidden) }
                } label: {
                    Label("Hide this stop", systemImage: "eye.slash")
                }
            }
            .listRowSeparator(.hidden, edges: .bottom)
            // The station sits right on its first departure, without an empty band between.
            .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 0, trailing: 16))
            if !folded {
            ForEach(group.departures.prefix(5)) { st in
                if st.ownTimetable != nil {
                    // An own timetable has no trip page (the server does not know the trip).
                    DepartureRow(stopTime: st)
                } else {
                    // By value: the trip stays open when the board refreshes and this row
                    // changes or leaves (the departure has gone).
                    NavigationLink(value: TripTarget(stopTime: st, stationId: group.id, stationName: group.name,
                                                     coordinate: group.coordinate)) {
                        DepartureRow(stopTime: st)
                    }
                    .linkIndicatorHidden()
                    .contextMenu {
                        // Gone from Nearby for good; Settings → Stations brings it back.
                        if NearbyPrefs.lineKey(st) != nil {
                            Button(role: .destructive) {
                                withAnimation { storedHiddenLines = NearbyPrefs.addingLine(st, to: storedHiddenLines) }
                            } label: {
                                Label(L10n.f("Hide line %@ in Nearby", st.lineName), systemImage: "eye.slash")
                            }
                        }
                    }
                }
            }
            NavigationLink {
                StopDeparturesView(stopId: group.id, name: group.name, coordinate: group.coordinate, exact: group.isPole)
            } label: {
                Text("All departures").font(.subheadline.weight(.medium))
            }
            }
        }
        .inkCard()
    }

    private var refreshEnabled: Bool { isVisible && scenePhase == .active && app.tab == .nearby && !showMap && !app.showGoNow }

    /// The compass while the map is on screen: your position shows the way you face, as in the live trip.
    private var wantsHeading: Bool { refreshEnabled && mapShown }

    @ViewBuilder
    private var activeTripSection: some View {
        if let trip = trips.activeTrip, liveBarInset == 0 {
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

    /// "I have to get there now": route from the current location, leaving now.
    private func go(_ destination: Endpoint) {
        app.goNow.from = .currentLocation
        app.goNow.to = destination
        app.goNow.timeMode = .now
        app.showGoNow = true
    }

    /// Your next saved trip if it starts within three hours (and is not the one running).
    private var nextTrip: SavedTrip? {
        guard let next = trips.upcoming().first, next.id != trips.activeTrip?.id,
              next.startTime.timeIntervalSinceNow < 3 * 3600 else { return nil }
        return next
    }

    /// "Where to now?": the search for a route from here, leaving now.
    private var whereToButton: some View {
        HStack(spacing: 8) {
            Button { searching = true } label: {
                // Plan's look: same label column, same semibold text, same round ink search key.
                WhereToField(label: "To", prompt: "Where to now?")
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Where to now? Route from your location")
            .accessibilityIdentifier("whereToNow")
            .tourTarget(.whereTo)
            // Already sitting in a tram, bus or train: plan on from it (beta tester wish, 02.12.2026).
            // A key in this row, so the board below keeps its height.
            if !location.isDenied {
                Button { showsAboard = true } label: {
                    Image(systemName: "tram.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.ink)
                        .frame(width: 34, height: 34)
                        .background(Color.ink.opacity(0.08), in: Circle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("I'm already on board")
                .accessibilityIdentifier("nearbyAboard")
            }
        }
    }

    @ViewBuilder
    private func goSection(search: Bool) -> some View {
        Section {
            if search { whereToButton.id(Self.whereToRow) }
            ForEach(favorites.pinned) { p in
                Button { go(.place(p)) } label: {
                    PlaceKeyRow(symbol: p.shownSymbol, title: p.keyTitle, detail: p.role == nil ? p.subtitle : p.name, routes: true)
                }
                .buttonStyle(.pressableRow)
            }
            if let next = nextTrip {
                NavigationLink { SavedTripView(tripId: next.id) } label: {
                    // Same weight as the other rows of this card ("Where to now?", Home, Work).
                    PlaceKeyRow(symbol: "calendar", title: L10n.f("Next trip: %@", next.toName),
                                detail: TripStatus.at(.now, next.itinerary).headline)
                }
            }
            // The next calendar event with a place, when it starts within a few hours (turned on in Plan or Settings).
            if CalendarSuggestions.shared.isActive,
               let a = CalendarTrips.next(CalendarSuggestions.shared.appointments, now: Ticker.minute.now) {
                Button { CalendarRouting.open(a, app: app, near: location.coordinate) } label: {
                    PlaceKeyRow(symbol: "calendar", title: L10n.f("Next appointment: %@", a.displayTitle),
                                detail: "\(Fmt.time(a.start)) · \(a.placeName)", routes: true)
                }
                .buttonStyle(.pressableRow)
                .accessibilityIdentifier("nearbyAppointment")
            }
        }
        .inkCard()
    }

    /// The last board (up to 30 min old, past departures removed) right away, so the screen is not
    /// empty while GPS and network start. It is replaced as soon as fresh times arrive.
    private func showLastBoard() async {
        let generation = refreshes.current
        let modes = filter.apiValue
        guard groups.isEmpty, let last = await TransitousClient.shared.lastNearby(maxAge: 1800, modes: modes),
              refreshes.accepts(generation), groups.isEmpty, filter.apiValue == modes else { return }
        let here = location.coordinate ?? last.center
        guard here.distance(to: last.center) < 400 else { return }
        let filter = filter
        seenGroups = Set(ModeGroup.present(in: last.response.stopTimes.map(\.mode)))
        let lines = NearbyPrefs.hiddenLines(storedHiddenLines)
        groups = StopGrouping.group(NearbyPrefs.visible(StopTime.upcoming(last.response.stopTimes), lines: lines).filter { filter.allows($0.mode) }, around: here)
        farDistance = Self.far(groups)
        if !groups.isEmpty { app.firstBoardReady = true }
    }

    private func regroup(_ stopTimes: [StopTime], around here: LatLon) {
        let filter = filter
        let lines = NearbyPrefs.hiddenLines(storedHiddenLines)
        groups = OwnTimetables.networkFirst(StopGrouping.group(NearbyPrefs.visible(StopTime.upcoming(stopTimes), lines: lines).filter { filter.allows($0.mode) }, around: here))
        farDistance = Self.far(groups)
    }

    /// Distance of the nearest stop when even that one is far.
    private static func far(_ groups: [StopGroup]) -> Double? {
        guard let nearest = groups.compactMap(\.distance).min(), nearest >= Reach.farDistance else { return nil }
        return nearest
    }

    /// Groups a loaded board and puts it on screen.
    private func show(_ stopTimes: [StopTime], radius: Int, around here: LatLon, modes: String, request: UUID) async {
        // The filter may have changed while the request ran: keep to the current one.
        let current = self.filter
        let lines = NearbyPrefs.hiddenLines(storedHiddenLines)
        let result = await refreshes.result(for: request) {
            await Task.detached(priority: .userInitiated) {
                (OwnTimetables.networkFirst(StopGrouping.group(NearbyPrefs.visible(StopTime.upcoming(stopTimes), lines: lines).filter { current.allows($0.mode) }, around: here)),
                 // Own timetables have no line page.
                 LineCatalog.build(stopTimes.filter { $0.ownTimetable == nil }, around: here))
            }.value
        }
        guard let (regrouped, catalog) = result else { return }
        let present = Set(ModeGroup.present(in: stopTimes.map(\.mode)))
        // A full board says what runs here; a filtered one can only add to it.
        if current.isActive { seenGroups.formUnion(present) } else { seenGroups = present }
        lastStopTimes = stopTimes
        lastCenter = here
        nearbyLines = catalog
        HangLog.shared.note("nearby loaded: \(regrouped.count) stops, \(stopTimes.count) departures, radius \(radius) m")
        groups = regrouped
        farDistance = Self.far(regrouped)
        loadedCenter = here
        loadedModes = modes
        loadedAt = Date()
        errorMessage = nil
        if !app.firstBoardReady { app.firstBoardReady = true }
    }

    private func load(force: Bool = false) async {
        guard refreshEnabled, let here = location.coordinate else { return }
        if isLoading, !force { return }
        if !force, loadedModes == storedModes, let c = loadedCenter, here.distance(to: c) < Self.reloadDistance,
           Date().timeIntervalSince(loadedAt) < Self.refreshInterval { return }
        let generation = refreshes.begin()
        isLoading = true
        defer {
            if refreshes.current == generation {
                isLoading = false
                if !app.firstBoardReady { app.firstBoardReady = true }
            }
        }
        let filter = filter
        let modes = storedModes
        do {
            // Wider and wider until something runs: 500 m, 1.5 km, 5 km. A stop 3 km away is
            // listed with its walking time instead of an empty "no departures".
            var res = StopTimesResponse(stopTimes: [], place: nil, nextPageCursor: nil)
            var radius = 0
            // Hidden lines do not count: where only a hidden bus leaves nearby, the board looks further.
            let hiddenLines = NearbyPrefs.hiddenLines(storedHiddenLines)
            for r in Reach.nearbyRadii where NearbyPrefs.visible(res.stopTimes, lines: hiddenLines).isEmpty {
                radius = r
                res = try await TransitousClient.shared.departures(near: here, radius: r, count: 40, modes: filter.apiValue, overlay: false)
                try Task.checkCancellation()
                guard refreshes.current == generation else { return }
            }
            // Own timetables (#171) within the same radius: scheduled times, marked on their rows.
            let own = await OwnTimetableStore.shared.departures(near: here, radius: Double(radius))
            try Task.checkCancellation()
            guard refreshes.current == generation else { return }
            // Shown at once, then once more when slow extra live sources (ÖBB, Wiener Linien …) answered.
            await LiveOverlay.applyInStages(res) { corrected in
                guard refreshes.accepts(generation) else { return }
                await show(corrected.stopTimes + own, radius: radius, around: here, modes: modes, request: generation)
            }
            try Task.checkCancellation()
            guard refreshes.current == generation else { return }
            errorMessage = nil
        } catch {
            guard refreshes.current == generation else { return }
            if !(error is CancellationError) && (error as? URLError)?.code != .cancelled {
                errorMessage = error.localizedDescription
                // Try again soon instead of waiting for the next regular refresh.
                loadedAt = Date().addingTimeInterval(10 - Self.refreshInterval)
            } else {
                loadedCenter = nil
            }
        }
    }
}

/// Station name and distance; a street stop also says where its buses go, to tell it from the one across the road.
/// A station from the board, to open its page or route there.
struct StopTarget: Hashable, Identifiable {
    let id: String
    let name: String
    let lat: Double
    let lon: Double
    let exact: Bool

    init(_ group: StopGroup) {
        id = group.id; name = group.name
        lat = group.coordinate.lat; lon = group.coordinate.lon
        exact = group.isPole
    }

    /// A stop picked in Nearby's own search (#337).
    init(id: String, name: String, coordinate: LatLon, exact: Bool) {
        self.id = id; self.name = name
        lat = coordinate.lat; lon = coordinate.lon
        self.exact = exact
    }

    var coordinate: LatLon { LatLon(lat: lat, lon: lon) }

    var place: SavedPlace {
        var p = SavedPlace(id: id, name: name, subtitle: nil, lat: lat, lon: lon, stopId: id)
        if exact { p.exact = true }
        return p
    }
}

struct StopGroupHeader: View {
    let group: StopGroup
    /// The closest stop gets the logo's dot by its distance: "you are this close".
    var nearest = false
    /// The name as shown, e.g. without the town every stop around shares (wish 74).
    var title: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: title ?? group.name).font(.title3.weight(.bold))
                Spacer()
                if let d = group.distance {
                    HStack(spacing: 5) {
                        if nearest { SignatureDot(size: 7) }
                        // At the stop: "here", not "18 m".
                        Text(verbatim: Reach.isAtStop(meters: d) ? L10n.t("Here") : Fmt.distance(meters: d))
                            .font(.subheadline.weight(.medium).monospacedDigit())
                        if d >= Reach.walkHintDistance {
                            // Far stops say how long the walk is, not only how far.
                            Label(L10n.f("%lld min", Reach.walkMinutes(meters: d)), systemImage: "figure.walk")
                                .font(.subheadline.weight(.medium).monospacedDigit())
                                .labelStyle(CompactLabelStyle())
                        }
                    }
                    .foregroundStyle(.secondary)
                }
            }
            if group.isPole, !group.directions.isEmpty {
                Label(group.directions.joined(separator: " · "), systemImage: "arrow.right")
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    .labelStyle(CompactLabelStyle())
            }
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
    }
}

/// Icon and text closer together than the default label.
struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon.imageScale(.small); configuration.title }
    }
}

struct StopDeparturesView: View {
    /// Includes the other platforms of the station (feeds often split them across IDs).
    static let stationRadius = 150

    static func sameStation(_ list: [StopTime], stopId: String, name: String) -> [StopTime] {
        let n = StopGrouping.normalizedName(name)
        let kept = list.filter { st in
            if st.place.stationId == stopId || st.place.stopId == stopId { return true }
            let m = StopGrouping.normalizedName(st.place.name)
            return m == n || m.hasPrefix(n + " ") || n.hasPrefix(m + " ")
        }
        return kept.isEmpty ? list : kept
    }

    let stopId: String
    let name: String
    let coordinate: LatLon
    /// Only this street stop, not the platforms around it (the stop across the road goes the other way).
    var exact = false

    enum Mode: String, CaseIterable, Identifiable { case departures, lines, platforms; var id: String { rawValue } }

    @Environment(FavoritesStore.self) private var favorites
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var isVisible = false
    @Environment(\.accessibilityReduceMotion) private var reduceBoardMotion
    @State private var departures: [StopTime] = []
    @State private var alerts: [Alert] = []
    @State private var errorMessage: String?
    @State private var loaded = false
    @State private var refreshes = BoardRefresh()
    @State private var lastUpdated: Date?
    @State private var mode: Mode = .departures
    @State private var filter = ModeFilter()
    /// Modes that run here, from the last unfiltered answer.
    @State private var available: [ModeGroup] = []
    @AppStorage(StationViews.platformMapKey) private var platformMap = true
    @AppStorage(StationViews.byPlatformKey) private var byPlatform = false
    @AppStorage(StopPhotos.enabledKey) private var stopPhotos = true
    /// Free photos of the stop from Wikimedia Commons (#240), loaded once per visit.
    @State private var photos: [StopPhoto] = []
    /// "Departures by platform" opens first when it is switched on, once per visit.
    @State private var modeChosen = false
    /// The platform tapped on the map or in the row of platform keys.
    @State private var selectedPlatform: String?
    @State private var showsMap = false
    @Environment(WideMapState.self) private var wideMap: WideMapState?

    /// The map at the top of the page, as on Nearby, a trip and a route (not on iPad: the big map is beside the panel).
    private var hero: Bool { wideMap == nil }

    private var saved: SavedPlace {
        var p = SavedPlace(id: stopId, name: name, subtitle: nil, lat: coordinate.lat, lon: coordinate.lon, stopId: stopId)
        if exact { p.exact = true }
        return p
    }

    /// Filtered right away on a chip tap; the reload then brings more of the chosen modes.
    private var shown: [StopTime] { departures.filter { filter.allows($0.mode) } }

    /// The station by platform, for the platform map and "Departures by platform".
    private var platforms: [PlatformGroup] { PlatformGrouping.groups(shown) }

    /// The board narrowed to the chosen platform (wish #57, #348); everything without a choice.
    private var onPlatform: [StopTime] { exact ? shown : PlatformGrouping.departures(shown, platform: selectedPlatform) }

    private var modeOptions: [(Mode, String)] {
        var options: [(Mode, String)] = [(.departures, L10n.t("Departures")), (.lines, L10n.t("Lines"))]
        if byPlatform { options.append((.platforms, L10n.t("Platforms"))) }
        return options
    }

    /// Platforms as pins on the stop's map: a station with several, with the platform map on.
    private var mapPlatforms: [PlatformGroup] { platformMap && !exact ? platforms : [] }

    var body: some View {
        List {
            if hero { MapHeroSpace() }
            // The board of a stop in an area with missing data can be only a part of what runs.
            if let notice = CoverageGuide.notice(at: coordinate) {
                CoverageBanner(notices: [notice]).coverageRow()
            }
            if !alerts.isEmpty {
                Section("Alerts") {
                    ServiceAlertsView(alerts: alerts)
                }
            }
            Section {
                if exact, !departures.isEmpty {
                    Label(StopGrouping.directions(departures, limit: 3).joined(separator: " · "), systemImage: "arrow.right")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .accessibilityLabel(L10n.f("Towards %@", StopGrouping.directions(departures, limit: 3).joined(separator: ", ")))
                }
                WalkThereRow(name: name, coordinate: coordinate)
                // #443: platforms, lifts, escalators and stairs by floor, and the way between two platforms.
                if !exact, !OwnTimetables.isOwn(stopId: stopId) {
                    NavigationLink {
                        StationPlanView(name: name, coordinate: coordinate)
                    } label: {
                        Label(L10n.t("Station plan"), systemImage: "building.columns")
                    }
                    .accessibilityIdentifier("stationPlanLink")
                }
                // Both open the Plan tab: "here" as destination or as start.
                HStack(spacing: 16) {
                    Button { app.route(to: saved) } label: {
                        Label("Route here", systemImage: "arrow.triangle.turn.up.right.diamond")
                    }
                    .accessibilityIdentifier("routeHere")
                    Spacer(minLength: 0)
                    Button { app.route(from: saved) } label: {
                        Label("Route from here", systemImage: "arrow.up.forward.circle")
                    }
                    .accessibilityIdentifier("routeFromHere")
                }
                .buttonStyle(.borderless)
                // The departure board as a link anyone can open (live on their phone, or on the map).
                // Not for a stop only the user's own timetable knows: others cannot open it.
                if !OwnTimetables.isOwn(stopId: stopId) {
                    ShareLink(item: ShareLinks.web(.stop(id: stopId, name: name, lat: coordinate.lat, lon: coordinate.lon)),
                              subject: Text(verbatim: name), message: Text(verbatim: name)) {
                        Label("Share departures", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("shareDepartures")
                }
                // The design's segment (a raised key in a soft well), as Plan's Depart / Arrive.
                BevelSegmented(selection: $mode, options: modeOptions)
                    // The segment and the mode chips are one control group: no hairline between them
                    // (design polish Dec 2026, it cut the card in two above the chips).
                    .listRowSeparator(.hidden, edges: .bottom)
                    .accessibilityIdentifier("stopViewMode")
                if available.count > 1 || filter.isActive {
                    ModeFilterBar(available: available, filter: $filter)
                        .listRowSeparator(.hidden, edges: .top)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }
            }
            // Where the platforms are: only for a station with more than one, not for a single street stop.
            let groups = platforms
            // Not over the line summary: there it only pushes the lines down. With the map at the top
            // the platforms are pins on it; only their keys stay here. The keys also narrow the board
            // to one platform (wish #57), with the platform map switched off too.
            if !exact, mode != .lines, groups.count > 1 {
                if hero || !platformMap {
                    PlatformChipsSection(groups: groups, selected: $selectedPlatform)
                } else {
                    PlatformMapSection(name: name, coordinate: coordinate, groups: groups, selected: $selectedPlatform)
                }
            }
            Section {
                OfflineNote()
                if let errorMessage, departures.isEmpty {
                    Text(errorMessage).foregroundStyle(.secondary)
                } else if errorMessage != nil, let lastUpdated {
                    Label("Couldn't refresh. Showing times from \(Fmt.time(lastUpdated)).", systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.secondary)
                } else if !loaded {
                    LogoLoader()
                } else if shown.isEmpty {
                    if filter.isActive {
                        Text("No departures for these modes").foregroundStyle(.secondary)
                        Button("Show all modes") { filter = .all }
                    } else {
                        Text("No upcoming departures.").foregroundStyle(.secondary)
                    }
                }
                switch mode {
                case .departures:
                    ForEach(onPlatform) { st in
                        if st.ownTimetable != nil {
                            // Own timetable (#171): no trip page, the server does not know the trip.
                            DepartureRow(stopTime: st)
                        } else {
                            NavigationLink {
                                TripView(stopTime: st, stationId: stopId, stationName: name, stationCoordinate: coordinate)
                            } label: { DepartureRow(stopTime: st) }
                            .linkIndicatorHidden()
                        }
                    }
                case .platforms:
                    let chosen = exact ? nil : groups.first { $0.id == selectedPlatform }
                    ForEach(chosen.map { [$0] } ?? groups) { g in
                        PlatformHeaderRow(group: g)
                        ForEach(g.departures) { st in
                            if st.ownTimetable != nil {
                                DepartureRow(stopTime: st)
                            } else {
                                NavigationLink {
                                    TripView(stopTime: st, stationId: stopId, stationName: name, stationCoordinate: coordinate)
                                } label: { DepartureRow(stopTime: st) }
                            }
                        }
                    }
                case .lines:
                    ForEach(LineGrouping.lines(shown.filter { $0.ownTimetable == nil })) { line in
                        let savedLine = SavedLine(stopTime: line.first, stopId: stopId, stopName: name, at: coordinate, direction: false)
                        NavigationLink {
                            LineDetailView(line: LineRef(saved: savedLine), initialDepartures: shown)
                        } label: { LineAtStopRow(line: line) }
                        .swipeActions {
                            Button { favorites.toggle(savedLine) } label: {
                                Label(favorites.containsLine(savedLine.id) ? L10n.t("Saved line") : L10n.t("Save line"),
                                      systemImage: favorites.containsLine(savedLine.id) ? "star.slash" : "star")
                            }
                            .tint(Color.inkAction)
                        }
                    }
                    // Own timetables (#171): shown, but no line page (the server does not know the line).
                    ForEach(LineGrouping.lines(shown.filter { $0.ownTimetable != nil })) { line in
                        LineAtStopRow(line: line)
                    }
                }
            }
            if stopPhotos { StopPhotosSection(photos: photos) }
            // Wish #60: something wrong at this stop (platforms, stairs)? Fix it in OpenStreetMap with your own account.
            Section {
                Link(destination: OSMEdit.url(at: coordinate)) {
                    Label(L10n.t("Edit in OpenStreetMap"), systemImage: "pencil")
                        .font(.subheadline.weight(.semibold))
                }
            } footer: {
                Text(L10n.t("Wrong platforms, stairs or entrances? Fix them with your own OpenStreetMap account. It helps every map, Publit too."))
            }
        }
        .readableWidth()
        .inkList(hero: hero, onExpand: { showsMap = true }) { insets in
            StopMap(name: name, coordinate: coordinate, groups: mapPlatforms, selected: $selectedPlatform, preview: true)
                .safeAreaPadding(insets)
        }
        .fullScreenCover(isPresented: $showsMap) {
            NavigationStack {
                StopMap(name: name, coordinate: coordinate, groups: mapPlatforms, selected: $selectedPlatform)
                    .ignoresSafeArea(edges: .bottom)
                    .navigationTitle(name)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showsMap = false } }
                    }
            }
        }
        .navigationTitle(name)
        .screenTrail("Stop departures")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    favorites.toggle(saved)
                } label: {
                    Label("Save", systemImage: favorites.contains(saved) ? "star.fill" : "star")
                        .confirmPulse(favorites.contains(saved))
                }
            }
        }
        .refreshable { await load() }
        .onAppear {
            isVisible = true
            if byPlatform, !exact, !modeChosen { mode = .platforms }
            if !exact, !modeChosen { selectedPlatform = PlatformChoice.get(stopId: stopId) }
            modeChosen = true
        }
        .onChange(of: byPlatform) { _, on in if !on, mode == .platforms { mode = .departures } }
        // The chosen platform opens again next time at this stop (a tap on "All" forgets it).
        .onChange(of: selectedPlatform) { _, id in if !exact { PlatformChoice.set(id, stopId: stopId) } }
        .onDisappear { isVisible = false }
        .task(id: stopPhotos) {
            photos = await StopPhotosSection.load(name: name, coordinate: coordinate, exact: exact, enabled: stopPhotos)
        }
        .task(id: "\(filter)|\(scenePhase)|\(app.tab)|\(isVisible)") {
            guard isVisible, scenePhase == .active else { return }
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: Energy.duration(30))
            }
        }
    }

    /// Own timetables (#171): only this street stop, or the station's platforms close by.
    static let ownStopRadius = 30.0

    private func load() async {
        let generation = refreshes.begin()
        let filter = filter
        // Departures from the user's own timetables at this stop, scheduled times only.
        let mine = OwnTimetables.atStation(
            await OwnTimetableStore.shared.departures(near: coordinate, radius: exact ? Self.ownStopRadius : Double(Self.stationRadius)),
            stopId: stopId, name: name).filter { filter.allows($0.mode) }
        guard refreshes.accepts(generation) else { return }
        // A stop that only an own timetable knows: nothing to ask the server.
        guard !OwnTimetables.isOwn(stopId: stopId) else {
            departures = StopTime.upcoming(mine)
            if !filter.isActive { available = ModeGroup.present(in: mine.map(\.mode)) }
            errorMessage = nil
            lastUpdated = Date()
            loaded = true
            return
        }
        do {
            // More departures for the lines view: every line of a big station should appear.
            let raw = try await TransitousClient.shared.departures(stopId: stopId, count: 60, radius: exact ? nil : Self.stationRadius,
                                                                  modes: filter.apiValue, overlay: false)
            guard refreshes.accepts(generation) else { return }
            // Shown at once, then once more when slow extra live sources answered (`LiveOverlay.applyInStages`).
            await LiveOverlay.applyInStages(raw) { res in
                guard refreshes.accepts(generation) else { return }
                // The radius catches the station's other platforms, but also a different stop next door:
                // only platforms of this station (same name or parent) count, so two nearby stops are not fused.
                let own = exact ? res.stopTimes : Self.sameStation(res.stopTimes, stopId: stopId, name: name)
                let all = (own + mine).sorted { $0.departureTime < $1.departureTime }
                let next = StopTime.upcoming(all)
                // Only move existing rows on a live re-sort, never animate a fresh board into view.
                let reorder = !reduceBoardMotion && mode == .departures && !departures.isEmpty &&
                    departures.map(\.id) != next.map(\.id) && !Set(departures.map(\.id)).isDisjoint(with: next.map(\.id))
                withAnimation(reorder ? .snappy(duration: 0.24) : nil) { departures = next }
                if !filter.isActive { available = ModeGroup.present(in: all.map(\.mode)) }
                alerts = Alert.relevant((res.place?.alertsList ?? []) + res.stopTimes.flatMap { $0.place.alertsList })
                errorMessage = nil
                lastUpdated = Date()
                loaded = true
            }
        } catch {
            guard refreshes.accepts(generation) else { return }
            if !(error is CancellationError) && (error as? URLError)?.code != .cancelled {
                errorMessage = error.localizedDescription
                // Offline: the own timetable still has its times.
                if departures.isEmpty, !mine.isEmpty { departures = StopTime.upcoming(mine) }
            }
        }
        guard refreshes.accepts(generation) else { return }
        loaded = true
    }
}

/// One line at a station: badge, and the next departures per direction.
struct LineAtStopRow: View {
    let line: LineAtStop

    var body: some View {
        let now = Ticker.minute.now
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                LineBadge(line.first)
                if let detail = line.first.serviceDetail {
                    Text(verbatim: detail).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            ForEach(Array(line.byDirection(perDirection: 3).prefix(3).enumerated()), id: \.offset) { _, dir in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: dir.direction ?? L10n.t("Direction unavailable"))
                            .font(.subheadline).lineLimit(1)
                        // Which way it goes: the next stop (and platform) under a destination you may not know.
                        if let next = dir.departures.lazy.compactMap(\.nextStopName).first {
                            Text(verbatim: [L10n.f("Next: %@", next),
                                            dir.departures.first.flatMap { st in TransitLabels.clean(st.place.track)
                                                .map { PlatformWord.long($0, mode: st.mode) } }]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    Text(verbatim: Self.times(dir.departures, now: now))
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        .lineLimit(1).fixedSize()
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("lineAtStop")
    }

    /// "now · 8 min · 14:35": minutes for the next hour, then clock times. Cancelled ones are left out.
    static func times(_ departures: [StopTime], now: Date) -> String {
        departures.filter { !$0.isCancelled }.map { st in
            let m = Int(ceil(st.departureTime.timeIntervalSince(now) / 60))
            if m <= 0 { return L10n.t("now") }
            if m < 60 { return L10n.f("%lld min", m) }
            return Fmt.time(st.departureTime, tz: st.place.tz)
        }.joined(separator: " · ")
    }
}

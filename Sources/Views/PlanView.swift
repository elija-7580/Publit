import SwiftUI

struct PlanView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(SmartRouting.enabledKey) private var smartRouting = true
    @Environment(AppState.self) private var app
    @Environment(FavoritesStore.self) private var favorites
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false
    @Environment(LocationManager.self) private var location
    @State private var picking: PickTarget?
    @State private var opened: OpenedRoute?
    /// The route row a page grows out of (expand the same element, docs/design §5).
    @Namespace private var routeRows
    /// Route rows on screen, to offer a jump to the recommended one while it is out of sight.
    @State private var visibleRows: Set<String> = []
    /// iPhone: all routes on one map (iPad has them on the big map next to the list).
    @State private var comparing = false
    /// "Plan in sections" opened from its tile.
    @State private var planningSections = false
    /// "All countries" on the card that offers a timetable for offline use.
    @State private var choosingOffline = false
    /// Every connection of the day (`DayOverviewView`).
    @State private var showingDay = false
    /// "Save as commute" from a route (#444): the connection with the route's time and first line.
    @State private var commuteDraft: CommuteDraft?
    /// "To my flight" (#381): the airport whose flight sheet is open.
    @State private var flightAirport: Airport?

    private struct CommuteDraft: Identifiable {
        let connection: SavedConnection
        let proposed: Commute
        var id: String { connection.id }
    }
    @Environment(WideMapState.self) private var wideMap: WideMapState?

    /// Live refresh interval while planning for "now".
    static var refreshInterval: Duration { Energy.duration(60) }

    enum PickTarget: Identifiable, Hashable {
        case from, to
        /// A stop in between: its position, or nil for a new one ("Add stop").
        case via(Int?)
        var id: String {
            switch self {
            case .from: return "from"
            case .to: return "to"
            case .via(let index): return "via-" + (index.map(String.init) ?? "new")
            }
        }
        var isVia: Bool { if case .via = self { return true } else { return false } }
    }
    /// A stop in between is being looked up (a place that is not a stop goes via the nearest one).
    @State private var resolvingVia = false
    /// Said under "Add stop" when no stop was found near the picked place.
    @State private var viaMissing: String?

    var body: some View {
        @Bindable var plan = app.plan
        let pick = smartPick(plan)
        ScrollViewReader { proxy in
        List {
            Section {
                // From, the stops in between and To in one card on one stroke (the logo's line: ring, small
                // rings, dot), like "Add stop" in Apple Maps or Citymapper; the round swap key on the right.
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        VStack(spacing: 0) {
                            endpointButton(label: "From", endpoint: plan.from, target: .from)
                                .journeyRail(.start)
                                .accessibilityIdentifier("endpoint-from")
                            railHairline()
                            ForEach(Array(plan.vias.enumerated()), id: \.element.stopId) { index, via in
                                viaStopRow(plan, index: index, via: via)
                                    .journeyRail(.via)
                                railHairline()
                            }
                            endpointButton(label: "To", endpoint: plan.to, target: .to)
                                .journeyRail(.end)
                                .accessibilityIdentifier("endpoint-to")
                        }
                        Button { withAnimation(.snappy(duration: 0.25)) { app.plan.swap() } } label: {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.ink)
                                .frame(width: 40, height: 40)
                                .background(Color.inkFill, in: Circle())
                        }
                        .disabled(plan.to == nil)
                        .accessibilityLabel(Text("Swap"))
                        .accessibilityIdentifier("swapEndpoints")
                    }
                    .buttonStyle(.borderless)
                    .tourTarget(.planEndpoints)
                    // Another stop on the way (wish #35 "Via", up to what the server takes), and the journey
                    // as sections of their own ways to travel (#144), both from the card. In the same row as the
                    // places: as a row of its own it stood under a wide empty gap (tap test 11 Dec 2026).
                    addStopRow(plan)
                }
                #if DEBUG
                .background { if LayoutAudit.enabled { LayoutMarker(name: "journey") } }
                #endif
                // The card is held together by spacing: list separators drew stray lines under "To" and "Now".
                .listRowSeparator(.hidden)
                // Plan is for later (tonight, next week). "From here, now" lives in Nearby.
                VStack(alignment: .leading, spacing: 12) {
                    BevelSegmented(selection: $plan.timeMode,
                                   options: [(TimeMode.departAt, L10n.t("Depart")), (TimeMode.arriveBy, L10n.t("Arrive")),
                                             (TimeMode.lastConnection, L10n.t("Last"))],
                                   large: false, label: L10n.t("When"))
                    HStack(spacing: 10) {
                        // Last connection: only the day counts, the time is the end of its service.
                        DatePicker(plan.timeMode == .arriveBy ? L10n.t("Arrive by") : plan.timeMode == .lastConnection ? L10n.t("Day")
                                    : L10n.t("Depart at"), selection: $plan.date,
                                   displayedComponents: plan.timeMode == .lastConnection ? [.date] : [.date, .hourAndMinute])
                            .labelsHidden()
                            .datePickerStyle(.compact)
                            .controlSize(.large)
                        Spacer(minLength: 0)
                        // Back to the current time in one tap, without scrolling the wheels.
                        Button {
                            // Always back to "leave now", whatever was chosen: Arrive and Last too
                            // (Elijá 10 Dec 2026: the reset must reset everything).
                            plan.date = .now
                            if plan.timeMode != .departAt { plan.timeMode = .departAt }
                        } label: {
                            // Never wrapped ("N / o / w" next to the long English date and time): the word on
                            // one line when it fits, otherwise just the clock (narrow phones, large text).
                            ViewThatFits(in: .horizontal) {
                                Label("Now", systemImage: "clock.arrow.circlepath")
                                    .lineLimit(1)
                                    .fixedSize()
                                Image(systemName: "clock.arrow.circlepath")
                            }
                            .font(.subheadline.weight(.semibold))
                        }
                        .accessibilityLabel(Text("Now"))
                        // A capsule like the date and time next to it (design polish Dec 2026: a square key
                        // beside two pills looked out of place).
                        .buttonStyle(.chip)
                        .disabled(plan.timeMode == .departAt && abs(plan.date.timeIntervalSinceNow) < 90)
                        .accessibilityIdentifier("planTimeNow")
                    }
                }
                .listRowSeparator(.hidden)
                if plan.timeMode == .lastConnection {
                    Text("The latest you can leave and still get there tonight.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowSeparator(.hidden)
                        .accessibilityIdentifier("lastConnectionHint")
                }
                // Route options, "Anywhere nearby" (#223) and the one-tap filters as one row of chips
                // (Dec 2026: the three tiles and the filter row above the routes were too much).
                PlanOptionsRow(plan: plan)
                    .listRowSeparator(.hidden)
                // One wide search key under the whole form (as in the ÖBB app), instead of a small
                // round icon squeezed next to the destination.
                Button { startSearch() } label: {
                    Label("Search routes", systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.ink)
                .disabled(plan.to == nil)
                .accessibilityIdentifier("searchRoutes")
                .listRowSeparator(.hidden)
            }

            // Data missing at the start or the destination: said before any route is trusted.
            let coverage = CoverageGuide.notices(start: plan.from.coordinate(current: location.coordinate),
                                                 destination: plan.to?.coordinate(current: location.coordinate))
            if !coverage.isEmpty {
                CoverageBanner(notices: coverage).coverageRow()
            }

            // Recent searches live in the place search (tap From or To), not under the form
            // (feedback 2026-11-17): the plan shows only results once a search has started.
            if plan.to != nil && plan.searchStarted {
                // Routes to an airport: "To my flight" (#381), arriving early enough for check-in and security.
                // With a flight entered it sits above the routes (when to leave); the invitation to enter one goes
                // under them, so the first route stays in view after a search.
                if plan.flight != nil { flightSection(plan, pick: pick) }
                // Routes to a calendar event: what it is and when to leave, above the routes.
                if let appointment = plan.appointment {
                    Section {
                        AppointmentBanner(appointment: appointment, itineraries: pick.list)
                    }
                    .inkCard()
                }
                resultsSection(plan, pick: pick)
                if plan.flight == nil { flightSection(plan, pick: pick) }
                // Public transport next to walking, cycling and driving the whole way, each with its time:
                // under the routes, so the first route stays in view after a search.
                if !plan.comparisons.isEmpty {
                    Section {
                        PlanModeTiles(bestTransit: plan.itineraries.filter { !$0.isDirect }.map(\.duration).min(),
                                      comparisons: plan.comparisons) { opened = OpenedRoute(itinerary: $0) }
                            .moreRoutesRow()
                    }
                }
            } else {
                // The timetable of the country you are in, until it is on the phone or the card is closed.
                OfflineCardSection { choosingOffline = true }
                // Home, Work, shortcuts and saved connections, one tap from their routes.
                PlanStartSections()
                // Upcoming events with a place, one tap to routes that arrive on time (when turned on).
                CalendarPlanSection()
            }
        }
        .readableWidth()
        .inkList()
        // Dec 2026, "smoother, less jerky": new routes, the loader and the results fade and slide in with a
        // short spring instead of appearing in one frame (off with Reduce Motion).
        .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: pick.list.map(\.routeKey))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: plan.isLoading)
        .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: plan.searchStarted)
        // The suggested route out of sight (later in the list): a capsule jumps to it, the list stays put otherwise.
        // An inset, not an overlay: the list scrolls clear of it, so it never covers the last rows or notes.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Only once the routes are scrolled to (another route on screen): over the form it covered the
            // first route under it and sat on the tab bar (Dec 2026), and the form already leads to the list.
            if plan.searchStarted, plan.to != nil, let key = pick.key, !visibleRows.contains(key), !visibleRows.isEmpty,
               !plan.isLoading,
               let it = pick.list.first(where: { $0.routeKey == key }) {
                Button {
                    withAnimation(.snappy) { proxy.scrollTo(key, anchor: .center) }
                } label: {
                    let times = "\(Fmt.time(it.startTime, tz: it.legs.first?.from.tz)) – \(Fmt.time(it.endTime, tz: it.legs.last?.to.tz))"
                    Label(pick.isLast ? L10n.f("Last connection: %@", times) : L10n.f("Recommended: %@", times),
                          systemImage: pick.isLast ? SmartRouting.Badge.lastConnection.symbol : "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.ink)
                        .floatingCapsule()
                }
                .buttonStyle(.pressable)
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityIdentifier("jumpToRecommended")
                .clearOfLiveBar(fill: .ground)
            }
        }
        }
        // The last footer ("Updated …") stays clear of the tab bar and the live bar.
        .contentMargins(.bottom, 32, for: .scrollContent)
        // Pull down: fetch the routes again (delays, a train just gone).
        .refreshable {
            guard app.plan.searchStarted, app.plan.to != nil else { return }
            // The pull ends as soon as the routes are new. Awaiting the whole search also waited for
            // the live sources and the cycling/driving comparison (up to ten seconds), and the list kept
            // jumping under the held-down spinner while those arrived.
            let plan = app.plan
            let before = plan.updatedAt
            let done = RefreshFlag()
            let here = location.coordinate, denied = location.isDenied
            Task { @MainActor in
                await plan.search(current: here, locationDenied: denied, silent: true)
                done.value = true
            }
            var waited = 0
            while !done.value, plan.updatedAt == before, waited < 150, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                waited += 1
            }
        }
        .navigationDestination(item: $opened) { route in
            if route.fromRow { detail(route.itinerary).expands(from: route.id, in: routeRows) } else { detail(route.itinerary) }
        }
        // Stops in between, each section its own way to travel (#144).
        .navigationDestination(isPresented: $choosingOffline) { OfflineTimetablesView() }
        .navigationDestination(isPresented: $planningSections) {
            // "Arrive by" carries over as "Be there by" at the destination.
            SectionPlanView(model: SectionPlanModel.fromPlan(from: plan.from, vias: plan.vias, to: plan.to,
                                                             date: plan.timeMode == .arriveBy ? .now : plan.date,
                                                             arriveBy: plan.timeMode == .arriveBy ? plan.date : nil))
        }
        .toolbar {
            // Save this connection (#28): both ends are places, not "here".
            if case .place(let from) = plan.from, case .place(let to)? = plan.to, from.id != to.id {
                let saved = favorites.containsConnection(from: from, to: to)
                ToolbarItem(placement: .topBarTrailing) {
                    Button { favorites.toggleConnection(from: from, to: to) } label: {
                        Image(systemName: saved ? "star.fill" : "star")
                            .confirmPulse(saved)
                    }
                    .accessibilityLabel(Text(saved ? "Saved connection" : "Save connection"))
                    .accessibilityIdentifier("saveConnection")
                }
            }
            // The whole day's connections (not for "Last" or an area search: they ask other questions).
            if plan.searchStarted, plan.to != nil, !pick.list.isEmpty, plan.timeMode != .lastConnection, !plan.isAreaSearch {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingDay = true } label: { Image(systemName: "calendar.day.timeline.left") }
                        .accessibilityLabel(Text("Whole day"))
                        .accessibilityIdentifier("dayOverview")
                }
            }
            if wideMap == nil, plan.searchStarted, plan.to != nil, !pick.list.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { comparing = true } label: { Image(systemName: "map") }
                        .accessibilityLabel(Text("Map"))
                        .accessibilityIdentifier("compareRoutesMap")
                }
            }
        }
        .fullScreenCover(isPresented: $comparing) {
            CompareRoutesMapView(itineraries: pick.list, selected: pick.key, title: plan.to?.title ?? L10n.t("Routes")) { it in
                // After the map has slid away: a push while it is still going is dropped.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    opened = OpenedRoute(itinerary: it)
                }
            }
        }
        .sheet(item: $flightAirport) { airport in
            FlightSheet(airport: airport, current: app.plan.flight) { app.plan.apply($0) }
        }
        .sheet(item: $commuteDraft) { d in
            CommuteSheet(connection: d.connection, current: CommuteStore.shared.commute(for: d.connection.id), proposed: d.proposed) {
                if !favorites.containsConnection(from: d.connection.from, to: d.connection.to) {
                    favorites.toggleConnection(from: d.connection.from, to: d.connection.to)
                }
            }
        }
        .sheet(isPresented: $showingDay) {
            DayOverviewView { it in
                // After the sheet has slid away: a push while it is still going is dropped.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    opened = OpenedRoute(itinerary: it)
                }
            }
        }
        #if DEBUG
        .task {
            guard LayoutAudit.enabled, LayoutAudit.screen == "route" else { return }
            // Let the tab finish choosing its wide/compact stack before pushing a real destination.
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            opened = OpenedRoute(itinerary: DesignSamples.carinthia)
        }
        #endif
        .navigationTitle("Plan")
        // iPad: every route found on the big map, the recommended one strong.
        .wideMapScene(plan.searchStarted && plan.to != nil && !pick.list.isEmpty ? .routes(pick.list, selected: pick.key) : .explore)
        .screenTrail("Plan")
        .withSettingsButton()
        .onAppear {
            isVisible = true
            if plan.timeMode == .now { plan.timeMode = .departAt }
            if plan.date < .now.addingTimeInterval(-60) { plan.date = .now }
            CalendarSuggestions.shared.refresh(here: location.coordinate)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, isVisible { CalendarSuggestions.shared.refresh(here: location.coordinate) }
        }
        .sheet(item: $picking) { target in
            PlaceSearchView(title: target == .from ? "From" : target == .to ? "To" : "Via",
                            allowCurrentLocation: !target.isVia, chooseOnMap: true,
                            onAppointment: target == .to ? openAppointment : nil,
                            // Wish #67: a recent search brings back start and destination and runs again.
                            onRecent: target.isVia ? nil : { search in
                                search.apply(to: app.plan)
                                app.plan.searchStarted = true
                            }) { endpoint in
                switch target {
                case .from: app.plan.from = endpoint
                case .to: app.plan.to = endpoint; app.plan.source = .search
                case .via(let index): if case .place(let p) = endpoint { setVia(p, at: index) }
                }
            }
        }
        .onChange(of: app.dismissToken) { picking = nil }
        .onDisappear { isVisible = false }
        .task(id: "\(app.plan.queryKey)|\(scenePhase)|\(app.tab)|\(isVisible)|\(app.plan.searchStarted)") {
            guard isVisible, scenePhase == .active, app.tab == .plan, app.plan.searchStarted else { return }
            // Back after a while: a time that has passed becomes now (the routes from then are gone).
            if app.plan.date < .now.addingTimeInterval(-60) { app.plan.date = .now }
            // From here: a fresh fix, not the one from when the app was last open (another town, maybe).
            var here = location.coordinate
            if app.plan.from == .currentLocation { here = await location.freshCoordinate() }
            guard !Task.isCancelled else { return }
            await app.plan.search(current: here, locationDenied: location.isDenied)
            // Keep "now" results live: delays, cancellations and departed trips change by the minute.
            while app.plan.isLive, app.plan.to != nil, !Task.isCancelled {
                try? await Task.sleep(for: Self.refreshInterval)
                guard !Task.isCancelled else { break }
                // The minute's refresh is an extra (`PlanBudget`): a search the person starts goes first;
                // a dropped refresh keeps the routes on screen and comes again next minute.
                let here = location.coordinate, denied = location.isDenied
                await PlanBudget.$extra.withValue(true) {
                    await app.plan.search(current: here, locationDenied: denied, silent: true)
                }
            }
        }
        .onChange(of: location.hasFix) { _, hasFix in
            // Retry once the first location fix arrives.
            if hasFix, app.plan.searchStarted, app.plan.itineraries.isEmpty, app.plan.to != nil {
                Task { await app.plan.search(current: location.coordinate) }
            }
        }
    }

    /// A hairline between two places of the card, the stroke running on through it.
    private func railHairline() -> some View {
        Rectangle().fill(Color.inkFill).frame(height: 1).journeyRail(.line)
    }

    /// A stop in between as a row of its own on the stroke: "Via", the station (tap: another one), how long to
    /// stay there (a compact menu, also to move it up or down), and the key to remove it.
    private func viaStopRow(_ plan: PlanModel, index: Int, via: PlanVia) -> some View {
        // Two lines (Dec 2026): the name in full on the first, the stay under it. On one line the stay and
        // the remove key squeezed the station to "S…" and "Linz/D…".
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button { picking = .via(index) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Via").font(.subheadline).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                            .frame(minWidth: 44, alignment: .leading)
                        Text(verbatim: via.place.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                            .lineLimit(2).minimumScaleFactor(0.85)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.top, 10)
                    .contentShape(Rectangle())
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue(Text(verbatim: via.place.name))
                .accessibilityIdentifier("viaStation")
                CloseKey(label: L10n.t("Remove via")) {
                    withAnimation(.snappy(duration: 0.25)) { app.plan.removeVia(at: index) }
                }
                .frame(width: 36, height: 40)
                .accessibilityIdentifier("viaRemove")
            }
            Menu {
                Picker("Stay", selection: Binding(get: { via.stayMinutes }, set: { app.plan.setViaStay($0, at: index) })) {
                    ForEach(PlanVia.stayChoices, id: \.self) { m in
                        Text(verbatim: PlanVia.stayTitle(m)).tag(m)
                    }
                }
                if plan.vias.count > 1 {
                    Divider()
                    if index > 0 {
                        Button { withAnimation(.snappy(duration: 0.25)) { app.plan.moveVia(at: index, by: -1) } } label: {
                            Label("Move up", systemImage: "arrow.up")
                        }
                    }
                    if index < plan.vias.count - 1 {
                        Button { withAnimation(.snappy(duration: 0.25)) { app.plan.moveVia(at: index, by: 1) } } label: {
                            Label("Move down", systemImage: "arrow.down")
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "hourglass").font(.caption2.weight(.bold)).accessibilityHidden(true)
                    Text(verbatim: PlanVia.stayTitle(via.stayMinutes)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold)).accessibilityHidden(true)
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 9)
                .frame(minHeight: 28)
                .background(Color.inkFill, in: Capsule())
                .fixedSize()
                .frame(minHeight: 40)
                .contentShape(Rectangle())
            }
            .padding(.leading, 52)
            .accessibilityLabel(Text(verbatim: PlanVia.stayTitle(via.stayMinutes)))
            .accessibilityIdentifier("viaStay")
        }
        .buttonStyle(.borderless)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func addStopKey(_ title: String) -> some View {
        Button { picking = .via(nil) } label: {
            HStack(spacing: 6) {
                if resolvingVia { ProgressView().controlSize(.small) } else {
                    Image(systemName: "plus").font(.footnote.weight(.bold)).accessibilityHidden(true)
                }
                Text(verbatim: title).fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline.weight(.semibold))
            .cardChipLook()
        }
        .accessibilityLabel(Text(verbatim: app.plan.vias.isEmpty ? title : L10n.t("Add stop") + ", " + title))
        .accessibilityIdentifier("viaAdd")
    }

    private func sectionsKey(_ plan: PlanModel) -> some View {
        Button { planningSections = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                    .font(.footnote.weight(.semibold)).accessibilityHidden(true)
                Text(verbatim: plan.vias.isEmpty ? L10n.t("Plan in sections") : L10n.t("Plan each part separately"))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline.weight(.semibold))
            .cardChipLook()
        }
        .accessibilityIdentifier("planInSections")
    }

    /// Keep the plus visible at the direct limit and name the editor where the next stop goes.
    private func continueInSections(_ title: String) -> some View {
        Button { planningSections = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus").accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title).font(.subheadline.weight(.semibold))
                    Text("Plan in sections").font(.footnote).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .font(.footnote.weight(.bold))
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color.inkFill, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("planInSections")
    }

    private func addStopRow(_ plan: PlanModel) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                let entry = plan.nextStopEntry
                if entry.inSections {
                    continueInSections(entry.title)
                } else if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) { addStopKey(entry.title); sectionsKey(plan) }
                } else {
                    // Side by side where both fit on one line each; otherwise one under the other. Squeezed into
                    // one row, "In Abschnitten planen" was cut to "In Abschnitt…" (UI audit Dec 2026, German).
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { addStopKey(entry.title); sectionsKey(plan) }
                            .fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 8) { addStopKey(entry.title); sectionsKey(plan) }
                    }
                }
            }
            .buttonStyle(.borderless)
            .disabled(resolvingVia)
            if let viaMissing {
                Text(verbatim: viaMissing).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 24)
    }

    /// A station is used as it is; another place goes via the nearest stop. `index` nil: a new stop after the others.
    private func setVia(_ place: SavedPlace, at index: Int?) {
        let stay = index.flatMap { app.plan.vias.indices.contains($0) ? app.plan.vias[$0].stayMinutes : nil } ?? 0
        resolvingVia = true
        Task {
            let via = await PlanVia.resolve(place, stay: stay)
            resolvingVia = false
            viaMissing = via == nil ? L10n.f("No station found near “%@”.", place.name) : nil
            guard let via else { return }
            withAnimation(.snappy(duration: 0.25)) {
                if let index { app.plan.replaceVia(at: index, with: via) } else { app.plan.addVia(via) }
            }
        }
    }

    /// A calendar event picked in the destination search: routes that get there on time.
    private func openAppointment(_ a: CalendarAppointment) {
        CalendarRouting.open(a, app: app, near: location.coordinate)
    }

    /// Starts the search, or runs it again when the routes are already shown.
    /// "Train to <city>" next to a short flight: the same trip by public transport, from where the plan starts,
    /// leaving when you would leave for the airport.
    private func trainInstead(to airport: Airport) {
        let leave = app.plan.flight.map { $0.arriveBy.addingTimeInterval(-3600) } ?? .now
        Task {
            let hit = try? await TransitousClient.shared.geocode(airport.city, near: airport.coordinate, type: "STOP").first
            let match = hit ?? .picked(name: airport.city, at: airport.coordinate)
            let plan = app.plan
            plan.to = .place(SavedPlace(match: match))
            plan.timeMode = .departAt
            plan.date = max(leave, Date().addingTimeInterval(60))
            plan.searchStarted = true
        }
    }

    private func startSearch() {
        if !app.plan.searchStarted { app.plan.searchStarted = true; return }
        Task { await app.plan.search(current: location.coordinate, locationDenied: location.isDenied, silent: true) }
    }

    struct Pick {
        var list: [Itinerary] = []
        var badges: [String: [SmartRouting.Badge]] = [:]
        var key: String?
        var reason: String?
        /// The picked route is the last connection, not the recommended one.
        var isLast = false
    }

    /// Smart routing: the suggested route and the best in each respect, with the reason in a few words.
    private func smartPick(_ plan: PlanModel) -> Pick {
        guard plan.searchStarted, plan.to != nil else { return Pick() }
        let its = plan.sortedItineraries.uniqueRoutes
        // The earlier departures that only wait longer are there to know a tram goes, not to be picked.
        let ranked = its.filter { plan.waitMark(for: $0) == nil }
        var badges = smartRouting ? SmartRouting.badges(ranked, arriveBy: plan.timeMode.searchesBackwards) : [:]
        // Last connection: the route that leaves last carries it, with or without smart routing.
        // It is also the one picked out (map, jump to it): late at night that is the route that matters.
        if plan.timeMode == .lastConnection, let last = LastConnection.last(its) {
            badges[last.routeKey, default: []].insert(.lastConnection, at: 0)
            return Pick(list: its, badges: badges, key: last.routeKey, reason: nil, isLast: true)
        }
        let key = badges.first { $0.value.contains(.recommended) }?.key
        let reason = its.first { $0.routeKey == key }.flatMap { SmartRouting.reason(for: $0, in: its) }
        return Pick(list: its, badges: badges, key: key, reason: reason)
    }

    /// The day of each route when the list spans more than one day, or when its routes are on another day than
    /// the one searched for: the date itself ("Sun 29 Nov", never "Yesterday"/"Tomorrow") and the day's colour.
    /// `label` is set on the first route of each day only, so the list reads like a timetable with day breaks;
    /// the colour is on every route of the list, so the days stay apart while scrolling (feedback on build 116).
    nonisolated static func dayMarks(_ list: [Itinerary], reference: Date) -> [String: RouteDayMark] {
        let offsets = list.map { Fmt.dayOffset(from: reference, to: $0.startTime, tz: $0.legs.first?.from.tz) }
        guard Set(offsets).count > 1 || offsets.contains(where: { $0 != 0 }) else { return [:] }
        var marks: [String: RouteDayMark] = [:]
        var previous: Int?
        for (it, offset) in zip(list, offsets) {
            let tz = it.legs.first?.from.tz
            marks[it.routeKey] = RouteDayMark(label: offset != previous ? Fmt.dayLabel(it.startTime, tz: tz) : nil,
                                         weekday: Fmt.weekday(it.startTime, tz: tz))
            previous = offset
        }
        return marks
    }

    /// Same weekday and time, next time it comes round.
    static func nextOccurrence(of date: Date, after now: Date = .now) -> Date {
        var d = date
        while d < now { d = Calendar.current.date(byAdding: .day, value: 7, to: d) ?? now }
        return d
    }

    private func endpointButton(label: LocalizedStringKey, endpoint: Endpoint?, target: PickTarget) -> some View {
        Button { picking = target } label: {
            HStack(spacing: 8) {
                Text(label).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    .frame(minWidth: 44, alignment: .leading)
                if let endpoint {
                    if case .currentLocation = endpoint {
                        SignatureDot(size: 9)
                    }
                    Text(endpoint.title).font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                } else {
                    Text("Where to?").foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(endpoint?.title ?? L10n.t("not set"))
    }

    private func detail(_ it: Itinerary) -> some View {
        // Area routes start or end at a stop near the place, named after the stop (#223).
        let meeting = app.plan.meeting(for: it)
        return ItineraryDetailView(itinerary: it,
                                   fromName: meeting?.side == .start ? meeting?.stopName ?? "" : app.plan.from.title,
                                   toName: meeting?.side == .destination ? meeting?.stopName ?? "" : app.plan.to?.title ?? "",
                                   vias: app.plan.vias,
                                   onReturnTrip: { returnTrip(after: it) },
                                   onCommute: commuteAction(for: it))
    }

    /// "Save as commute" (#444) when both ends are places: "Arrive by" when the search asked for an arrival time,
    /// else "Depart at" the route's leaving time; the route's first line; Mon–Fri (or the commute already set).
    private func commuteAction(for it: Itinerary) -> (() -> Void)? {
        guard case .place(let from) = app.plan.from, case .place(let to)? = app.plan.to, from.id != to.id,
              it.firstTransitLeg != nil else { return nil }
        return {
            let arrive = app.plan.timeMode == .arriveBy
            let cal = Calendar.current
            let at = arrive ? app.plan.date : it.startTime
            let c = cal.dateComponents([.hour, .minute], from: at)
            let proposed = Commute(weekdays: Commute.workdays, arriveBy: (c.hour ?? 8) * 60 + (c.minute ?? 0),
                                   departs: !arrive, line: it.firstTransitLeg?.lineName)
            commuteDraft = CommuteDraft(connection: SavedConnection(from: from, to: to), proposed: proposed)
        }
    }

    /// Back to the list with the way back: destination and start swapped, leaving when this route arrives.
    private func returnTrip(after it: Itinerary) {
        opened = nil
        app.plan.planReturn(after: it)
    }

    /// "To my flight" (#381) for routes to an airport, unless a calendar event already sets the arrival.
    @ViewBuilder
    private func flightSection(_ plan: PlanModel, pick: Pick) -> some View {
        if plan.appointment == nil, let airport = plan.destinationAirport {
            Section {
                FlightBanner(airport: airport, flight: plan.flight, itineraries: pick.list,
                             edit: { flightAirport = airport }, compareTrain: { trainInstead(to: $0) })
            }
            .inkCard()
        }
    }

    @ViewBuilder
    private func resultsSection(_ plan: PlanModel, pick: Pick) -> some View {
        let its = pick.list
        // Every bar starts at the left; the longest route fills the width, so lengths still compare.
        let span = TimeInterval(its.map(\.duration).max() ?? 0)
        let zoneNote = its.first.flatMap { Fmt.foreignZoneNote(tz: $0.legs.first?.from.tz, at: $0.startTime) }
        let badges = pick.badges
        let recommendedKey = pick.key
        let reason = pick.reason
        // Routes on another day than the one searched for are marked ("Tomorrow"), so a night
        // search does not mix up tonight's and tomorrow morning's trains.
        let reference = plan.isLive ? Date() : plan.date
        // The date said once where the day changes, the day's colour on every row.
        let dayMarks = Self.dayMarks(its, reference: reference)

        // Earlier connections: their own key above the card, apart from the routes (feedback on build 116),
        // on one line with the list's status (network, "Updated …") instead of a lone status line over a
        // centred key (feedback on build 118).
        if plan.canLoadEarlier, !its.isEmpty {
            Section {
                // Centred like "Later connections", with the list's status centred in one line under it
                // (feedback on build 119: the key must sit in the middle).
                // The network and "Updated …" moved to the end of the list (feedback on build 145: they
                // got in the way under this key).
                MoreRoutesButton(direction: .earlier, title: L10n.t("Earlier connections"),
                                 detail: its.first.map { L10n.f("Before %@", Fmt.time($0.startTime, tz: $0.legs.first?.from.tz)) },
                                 loading: plan.isLoadingMore, fill: false) { Task { await plan.loadEarlier() } }
                    .accessibilityIdentifier("earlierConnections")
                    .frame(maxWidth: .infinity)
                .moreRoutesRow()
            }
        }

        Section {
            OfflineNote()
            if plan.isLoading && its.isEmpty {
                LogoLoader()
            } else if plan.lineNotFound, let msg = plan.errorMessage, its.isEmpty {
                // Only routes with a line (#323), and none rides it: one tap back to every route.
                EmptyState(title: msg, systemImage: PlanQuickFilterChips.lineSymbol,
                           message: L10n.t("Later connections were searched too. Try another time, or show all routes.")) {
                    Button(L10n.t("Show all routes")) { plan.line = nil }
                        .buttonStyle(.soft)
                        .accessibilityIdentifier("lineFilterClear")
                }
            } else if let msg = plan.errorMessage, its.isEmpty {
                Text(msg).foregroundStyle(.secondary)
                if plan.failedOffline { OfflineTimetablesHint() }
            }
            if let note = plan.walkNote, !its.isEmpty {
                // Found only with a longer walk: say so, the walk is part of the decision.
                InlineNotice(text: note, systemImage: "figure.walk")
                    .accessibilityIdentifier("longWalkNote")
            }

            ForEach(its, id: \.routeKey) { it in
                Button { opened = OpenedRoute(itinerary: it, fromRow: true) } label: {
                    HStack(spacing: 8) {
                        ItineraryRow(itinerary: it, windowStart: it.startTime, windowEnd: it.startTime.addingTimeInterval(span),
                                     badges: badges[it.routeKey] ?? [], reason: it.routeKey == recommendedKey ? reason : nil,
                                     dayMark: dayMarks[it.routeKey], waitMark: plan.waitMark(for: it),
                                     viaLine: plan.vias.isEmpty ? nil : PlanVia.timedLine(plan.vias, on: it))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressableRow)
                .accessibilityAddTraits(.isLink)
                .accessibilityIdentifier("routeRow")
                .expandSource(id: it.routeKey, in: routeRows)
                .id(it.routeKey)
                .onAppear { visibleRows.insert(it.routeKey) }
                .onDisappear { visibleRows.remove(it.routeKey) }
                // Area search (#223): the stop to be picked up at, shared in one tap.
                if let meeting = plan.meeting(for: it) {
                    AreaMeetingRow(meeting: meeting,
                                   placeName: (meeting.side == .start ? plan.from.title : plan.to?.title) ?? "")
                        .listRowSeparator(.hidden, edges: .top)
                }
            }

        } footer: {
            if !its.isEmpty, let zoneNote {
                Label(zoneNote, systemImage: "clock").padding(.top, 8)
            }
        }

        // Later connections: always under the card, for "Arrive by" too; earlier ones are always above it
        // (feedback 1 Dec 2026: top earlier, bottom later).
        if plan.canLoadMore, !its.isEmpty {
            Section {
                MoreRoutesButton(direction: .later, title: L10n.t("Later connections"),
                                 detail: its.last.map { L10n.f("After %@", Fmt.time($0.startTime, tz: $0.legs.first?.from.tz)) },
                                 loading: plan.isLoadingMore) { Task { await plan.loadMore() } }
                    .moreRoutesRow()
                    .accessibilityIdentifier("laterConnections")
            }
        }

        // Where the routes come from and when they were fetched: quietly at the very end, out of the way
        // of the routes and the keys (feedback on build 145).
        if !its.isEmpty {
            Section {
                EmptyView()
            } footer: {
                routesStatus(plan, its: its)
                    .padding(.top, 4)
            }
        }
    }

    /// Under the last route, centred in one line: "Venice · ACTV · Updated 9:12".
    @ViewBuilder
    private func routesStatus(_ plan: PlanModel, its: [Itinerary]) -> some View {
        let region = Self.commonRegion(its)
        if region != nil || (!its.isEmpty && plan.updatedAt != nil) {
            HStack(spacing: 6) {
                if let region {
                    Text(verbatim: region.title)
                        .font(.footnote).foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("resultsRegion")
                    if !its.isEmpty, plan.updatedAt != nil {
                        Text(verbatim: "·").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                }
                updatedLabel(plan, its: its)
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func updatedLabel(_ plan: PlanModel, its: [Itinerary]) -> some View {
        if !its.isEmpty, let updated = plan.updatedAt {
            Label(L10n.f("Updated %@", Fmt.time(updated)),
                  systemImage: plan.isLive ? "dot.radiowaves.left.and.right" : "arrow.clockwise")
                .labelStyle(.titleAndIcon)
                .font(.caption)
                .foregroundStyle(plan.isLive ? AnyShapeStyle(Color.live) : AnyShapeStyle(.secondary))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .textCase(nil)
                .accessibilityIdentifier("routesUpdated")
        }
    }

    /// "Venice · ACTV" when all routes start in one network.
    private static func commonRegion(_ its: [Itinerary]) -> TransitRegion? {
        its.first.flatMap({ TransitRegion.along($0).first })
            .flatMap { r in its.allSatisfy({ TransitRegion.along($0).first == r }) ? r : nil }
    }
}

/// A route's day in a list that spans days (`PlanView.dayMarks`): the date on the first route of each day,
/// the weekday for its colour on every route.
struct RouteDayMark: Equatable, Sendable {
    var label: String?
    let weekday: Int
}

/// One colour per weekday, the same in every list: Monday blue … Sunday red-pink, so "Fri" and "Sat" are told
/// apart at a glance (feedback on build 116).
enum DayTint {
    static func color(weekday: Int) -> Color {
        switch weekday {
        case 2: return .blue
        case 3: return .teal
        case 4: return .green
        case 5: return .orange
        case 6: return .purple
        case 7: return .pink
        default: return .red
        }
    }
}

/// The date above the first route of a day: "Sun 29 Nov" in the day's colour.
struct DayChip: View {
    let label: String
    let tint: Color

    var body: some View {
        Label(label, systemImage: "calendar")
            .font(.footnote.weight(.bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(tint.opacity(0.18), in: Capsule())
            .accessibilityIdentifier("dayChip")
    }
}

/// Set when a pulled refresh has finished its search.
@MainActor private final class RefreshFlag { var value = false }

/// One piece of the Plan card's stroke, drawn behind a row so it is exactly as tall as the row: the
/// start's open ring, a small ring for a stop in between, the destination's dot, or just the line
/// (under a hairline between two rows). The line leaves a little air around each mark.
struct JourneyRail: View {
    enum Mark { case start, via, end, line }
    let mark: Mark

    var body: some View {
        let stroke = Color.ink.opacity(0.25)
        let gap: CGFloat = mark == .line ? 0 : 9
        VStack(spacing: 0) {
            Rectangle().fill(mark == .start ? Color.clear : stroke).frame(width: 2.5).padding(.bottom, gap)
            Rectangle().fill(mark == .end ? Color.clear : stroke).frame(width: 2.5).padding(.top, gap)
        }
        .frame(width: 12)
        .overlay {
            switch mark {
            case .start: Circle().strokeBorder(Color.ink, lineWidth: 2.5).frame(width: 11, height: 11)
            case .via: Circle().strokeBorder(Color.ink, lineWidth: 2).frame(width: 9, height: 9)
            case .end: Circle().fill(Color.ink).frame(width: 11, height: 11)
            case .line: EmptyView()
            }
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// The row with its piece of the stroke on the left (`JourneyRail`), 24 pt in from the card's edge.
    func journeyRail(_ mark: JourneyRail.Mark) -> some View {
        padding(.leading, 24).background(alignment: .leading) { JourneyRail(mark: mark) }
    }
}

/// One route in the comparison list: when to leave, the times, the rides as chips, where to get on, at most one note.
struct ItineraryRow: View {
    @AppStorage(TicketPrompts.key) private var showTicketPrompts = true
    @AppStorage("routeTimelines") private var showTimeline = true
    let itinerary: Itinerary
    let windowStart: Date
    let windowEnd: Date
    /// Smart routing labels ("Recommended", "Fastest", …) and why the route is suggested.
    var badges: [SmartRouting.Badge] = []
    var reason: String? = nil
    /// The route's day ("Sun 29 Nov" on the first route of each day, its colour on all) when the list spans days.
    var dayMark: RouteDayMark? = nil
    /// "Leave in 6 min" at the top of the card.
    var showLeave = true
    /// Also for routes more than an hour ahead ("Leave at 18:02"), and "Walk all the way" for a walk
    /// (Go now, where when to set off is the point of the list). Otherwise only within the hour.
    var leaveAlways = false
    /// An earlier departure that only waits longer at a change (`LongerWait`): said, and the card steps back a little.
    var waitMark: LongerWait.Mark? = nil
    /// "Via Linz Hbf": the stops in between the route was asked to pass (Plan's "Add stop").
    var viaLine: String? = nil

    private var tz: String? { itinerary.legs.first?.from.tz }

    /// "Leave in 6 min" / "Departs in 4 min" for routes that leave within the hour.
    static func leave(_ it: Itinerary, now: Date, always: Bool = false) -> String? {
        if always, it.isDirect { return L10n.t("Walk all the way") }
        let minutes = Int(ceil(it.startTime.timeIntervalSince(now) / 60))
        // Beyond the countdown the card's own times line already says when ("4:38 AM – 5:30 AM"):
        // "Leave at 4:38 AM" above it said the same twice (feedback on build 118).
        guard minutes <= Reach.countdownMinutes, always || minutes >= 0 else { return nil }
        return Reach.leaveText(it, minutes: max(0, minutes))
    }

    var body: some View {
        let warnings = TransferRisk.warnings(for: itinerary)
        // The weakest change, when it is not sure to work (the warnings above already cover broken ones).
        // With smart routing off too: how likely a change works is part of the route (feedback on build 98).
        let shaky = warnings.isEmpty
            ? SmartRouting.changes(itinerary).filter { $0.chance < 0.8 }.min { $0.chance < $1.chance } : nil
        let overnight = Fmt.dayOffset(from: itinerary.startTime, to: itinerary.endTime, tz: itinerary.legs.last?.to.tz)
        // One calm card per route: label line, times, the bar, one line of facts, at most one note.
        // (It used to stack chips, two text lines and a note per warning: too much to compare routes.)
        let note: (text: String, tint: Color)? = {
            if let w = warnings.first { return (w.message, w.level == .missed ? Color.danger : Color.delay) }
            if itinerary.isCancelled { return (L10n.t("Cancelled"), Color.danger) }
            if let shaky {
                return (shaky.isEstimate ? L10n.f("Change at %@ may be tight", shaky.stopName)
                            : L10n.f("Change at %@: %lld %% chance", shaky.stopName, shaky.percent),
                        // Orange: a change that may not work is a warning. Red stays for what is
                        // broken (missed, cancelled), docs/design §1.4 (tester feedback Dec 2026).
                        Color.delay)
            }
            if itinerary.transitLegs.contains(where: { !$0.serviceAlerts.isEmpty || $0.isReplacementBus }) {
                return (L10n.t("Service changes on this route"), Color.delay)
            }
            return nil
        }()
        let leaveText = showLeave && !itinerary.isCancelled ? Self.leave(itinerary, now: Ticker.minute.now, always: leaveAlways) : nil
        // Already gone (loaded with "Earlier connections"): said, and the card steps back.
        let departed = itinerary.startTime < Ticker.minute.now.addingTimeInterval(-60)
        VStack(alignment: .leading, spacing: 10) {
            if departed {
                Label(L10n.t("Departed"), systemImage: "clock.arrow.circlepath")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("departedLine")
            }
            // When to set off: the first thing to read, above the times.
            if let leaveText {
                Text(verbatim: leaveText)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(itinerary.startTime < Ticker.minute.now.addingTimeInterval(120) && !itinerary.isDirect ? Color.delay : .secondary)
                    .accessibilityIdentifier("leaveLine")
            }
            if let mark = dayMark, let label = mark.label {
                DayChip(label: label, tint: DayTint.color(weekday: mark.weekday))
            }
            if !badges.isEmpty {
                RouteTagLine(badges: badges, reason: reason)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                // The day's colour before the times, so routes of different days stay apart while scrolling.
                if let mark = dayMark {
                    Circle().fill(DayTint.color(weekday: mark.weekday))
                        .frame(width: 8, height: 8)
                        .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + 1 }
                        .accessibilityHidden(true)
                }
                Text("\(Fmt.time(itinerary.startTime, tz: tz)) – \(Fmt.time(itinerary.endTime, tz: itinerary.legs.last?.to.tz))")
                    .font(.headline.monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.8)
                // Arrives after midnight: "+1" after the arrival time.
                if overnight > 0 {
                    Text(verbatim: "+\(overnight)")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(dayNoteA11y(overnight))
                }
                if itinerary.hasRealtime {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.caption).foregroundStyle(Color.live)
                        .accessibilityLabel("Live data")
                }
                Spacer(minLength: 8)
                // The fare where the operators' data gives one for the whole route ("≈ €4.20"); gives way first.
                if showTicketPrompts, let fare = itinerary.fareEstimate {
                    Text(verbatim: "≈ " + fare.formattedAmount)
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .layoutPriority(-1)
                        .accessibilityLabel(Text(verbatim: L10n.f("Fare estimate: %@", fare.formattedAmount)))
                        .accessibilityIdentifier("routeFare")
                }
                DurationFigure(seconds: itinerary.duration, size: 22)
            }
            // The rides as chips with their full names, and a thin strip of how the time is split.
            RouteStrip(itinerary: itinerary, showsTime: showTimeline)
            // Where to get on (and how long the walk there is) on the left, the changes on the right:
            // two facts with their own symbol instead of one run of text joined by dots.
            RouteFacts(itinerary: itinerary)
            if let viaLine {
                // Each stop on the way with its time (Dec 2026: "Via Linz" alone did not show the stops).
                Label(viaLine, systemImage: "smallcircle.filled.circle")
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.ink)
                    .lineLimit(2)
                    .accessibilityIdentifier("routeVia")
            }
            if let waitMark, warnings.isEmpty, !itinerary.isCancelled {
                RouteNoteLine(text: waitMark.text, tint: .secondary, symbol: "hourglass")
                    .accessibilityIdentifier("longerWait")
            } else if let note {
                RouteNoteLine(text: note.text, tint: note.tint)
            }
        }
        .padding(.vertical, 8)
        .opacity(departed ? 0.55 : waitMark != nil ? 0.8 : 1)
    }
}

extension ItineraryRow {
    /// Spoken form of "+1": the arrival day in words ("tomorrow").
    fileprivate func dayNoteA11y(_ days: Int) -> String {
        Fmt.dayNote(itinerary.endTime, reference: itinerary.startTime, tz: itinerary.legs.last?.to.tz) ?? "+\(days)"
    }
}

struct TimelineBar: View {
    let itinerary: Itinerary
    let windowStart: Date
    let windowEnd: Date

    var body: some View {
        GeometryReader { geo in
            let span = max(windowEnd.timeIntervalSince(windowStart), 60)
            let width = geo.size.width
            let height: CGFloat = 22
            ZStack(alignment: .topLeading) {
                ForEach(Array(itinerary.legs.enumerated()), id: \.offset) { index, leg in
                    if index > 0, itinerary.legs[index - 1].endTime < leg.startTime {
                        let previous = itinerary.legs[index - 1].endTime
                        let gapStart = max(0, min(width, previous.timeIntervalSince(windowStart) / span * width))
                        let gapEnd = max(gapStart, min(width, leg.startTime.timeIntervalSince(windowStart) / span * width))
                        Path { path in path.move(to: CGPoint(x: gapStart, y: height / 2)); path.addLine(to: CGPoint(x: gapEnd, y: height / 2)) }
                            .stroke(Color.secondary, style: StrokeStyle(lineWidth: 2, lineCap: .butt, dash: [4, 4]))
                    }
                    let x = max(0, min(width, leg.startTime.timeIntervalSince(windowStart) / span * width))
                    let end = max(x, min(width, leg.endTime.timeIntervalSince(windowStart) / span * width))
                    // A short ride keeps room for its symbol, so no block stays a blank sliver.
                    let w = max(0, min(width - x, max(end - x, leg.isTransit ? 16 : 2)))
                    if leg.isTransit {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(leg.lineStroke)
                            .overlay {
                                if w > 36, !leg.lineName.isEmpty {
                                    Text(leg.lineName)
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(leg.lineTextColor)
                                        .lineLimit(1)
                                        .padding(.horizontal, 2)
                                } else if w >= 16 {
                                    // Too short for the name (or none given): the mode, so no block stays blank.
                                    Image(systemName: ModeStyle.symbol(leg.mode))
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(leg.lineTextColor)
                                }
                            }
                            .frame(width: w, height: height)
                            .offset(x: x)
                    } else {
                        // A walk: a row of dots, like the walk in the route detail; waiting stays dashed.
                        Path { p in p.move(to: CGPoint(x: x + 2, y: height / 2)); p.addLine(to: CGPoint(x: x + max(w - 2, 2), y: height / 2)) }
                            .stroke(Color.secondary.opacity(0.7), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, dash: [0.1, 6]))
                    }
                    // Minutes under a piece only where they fit and say something: rides, and walks of 3 min or more.
                    let minutes = max(1, Int((Double(leg.duration) / 60).rounded()))
                    if leg.isTransit ? w >= 28 : (w >= 40 && minutes >= 3) {
                        HStack(spacing: 2) {
                            if !leg.isTransit { Image(systemName: ModeStyle.symbol(leg.mode)).font(.system(size: 9, weight: .semibold)) }
                            Text(verbatim: "\(minutes)′")
                        }
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary).lineLimit(1)
                        .frame(width: w, height: 16).offset(x: x, y: height + 3)
                    }
                }
            }
            .frame(width: width, height: geo.size.height, alignment: .topLeading).clipped()
        }
        .accessibilityHidden(true)
    }
}

private extension View {
    /// "Add stop" and "Plan in sections" as the same kind of key (tap test 11 Dec 2026: one was a capsule,
    /// the other bare text). The chip look by hand: a custom button style in a list row with two keys lets
    /// a tap anywhere in the row fire both.
    func cardChipLook() -> some View {
        foregroundStyle(Color.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(Color.inkFill, in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

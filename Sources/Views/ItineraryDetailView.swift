import SwiftUI
import MapKit

struct CompareMapView: View, Equatable {
    let itineraries: [Itinerary]
    let selectedId: String?
    /// The picture at the top of the route list (`MapHero`): the part of the map that is covered
    /// (under the bar, faded at the bottom). Nothing to steer; the routes fill the part that shows.
    var previewInsets: EdgeInsets? = nil

    static func == (a: CompareMapView, b: CompareMapView) -> Bool {
        a.selectedId == b.selectedId && a.itineraries.map(\.routeKey) == b.itineraries.map(\.routeKey)
            && a.previewInsets == b.previewInsets
    }

    /// Selected route is drawn last so it sits on top.
    private var ordered: [Itinerary] {
        itineraries.filter { $0.routeKey != selectedId } + itineraries.filter { $0.routeKey == selectedId }
    }

    @AppStorage(MapProvider.defaultsKey) private var mapProvider = MapProvider.apple.rawValue
    @Environment(LocationManager.self) private var location
    @State private var mapHeading = 0.0

    var body: some View {
        #if canImport(GoogleMaps)
        if MapProvider.usesGoogle(mapProvider) {
            GoogleMapView(content: googleContent, camera: .fit(ordered.flatMap { $0.legs.flatMap(\.legGeometry.mapPoints) }))
        } else {
            appleMap
        }
        #else
        appleMap
        #endif
    }

    private var googleContent: GoogleMapContent {
        GoogleMapContent(lines: ordered.flatMap { it in
            let isSelected = it.routeKey == selectedId
            return it.legs.map { leg in
                GoogleMapContent.Line(points: leg.overviewPath,
                                      color: isSelected ? (leg.isTransit ? leg.lineStroke : Color.routeAhead) : Color.gray.opacity(0.45),
                                      width: isSelected ? (leg.isTransit ? 5 : 4) : 3)
            }
        })
    }

    @ViewBuilder
    private var appleMap: some View {
        if let previewInsets {
            GeometryReader { geo in
                let points = itineraries.flatMap(RouteMap.framePoints)
                let start: MapCameraPosition = RouteMap.fit(points, size: geo.size, insets: previewInsets)
                    .map { MapCameraPosition.rect($0) } ?? .userLocation(fallback: .automatic)
                routesMap(start: start, interactive: false)
                    // New routes, new framing (the start position is only read once).
                    .id(itineraries.map(\.routeKey).joined(separator: ","))
            }
        } else {
            routesMap(start: .automatic, interactive: true)
        }
    }

    private func routesMap(start: MapCameraPosition, interactive: Bool) -> some View {
        // The small map moves and zooms too; it only hides its controls.
        Map(initialPosition: start, interactionModes: .all) {
            ForEach(ordered, id: \.routeKey) { it in
                let isSelected = it.routeKey == selectedId
                ForEach(Array(it.legs.enumerated()), id: \.offset) { _, leg in
                    MapPolyline(coordinates: leg.overviewPath.map(\.clCoordinate))
                        .stroke(isSelected ? (leg.isTransit ? leg.lineStroke : Color.routeAhead) : Color.gray.opacity(0.45),
                                style: .leg(leg.isTransit, width: isSelected ? 5 : 3))
                }
            }
            // You, on top; not in the picture at the top (it would redraw with every step you take).
            if interactive {
                YouAreHere(here: location.coordinate, heading: location.heading, mapHeading: mapHeading)
            }
        }
        .publitMapStyle()
        .mapControls { MapUserLocationButton(); MapCompass() }
        .mapControlVisibility(interactive ? .automatic : .hidden)
        .onMapCameraChange(frequency: .onEnd) { mapHeading = $0.camera.heading }
    }
}

/// A leg of the route, by its place in it, as a sheet item.
private struct LegIndex: Identifiable { let id: Int }

struct ItineraryDetailView: View {
    @Environment(TripStore.self) private var trips
    /// False once this screen is popped or dismissed (still true while a child screen is pushed).
    @Environment(\.isPresented) private var isPresented
    let itinerary: Itinerary
    var fromName: String = ""
    var toName: String = ""
    /// Live state of a saved trip ("On time", "Leave in 6 min", …), evaluated every 30 s.
    /// Only the banner redraws on that timer, not the map and the steps.
    var statusAt: ((Date) -> TripStatus)? = nil
    var refreshedAt: Date? = nil
    /// False for a journey planned section by section: going on another way from a ride would
    /// plan through to the destination and drop the places in between.
    var allowsLegChange = true
    /// Plan: the stops in between the route was asked to pass, each said under the lines with its times there.
    var vias: [PlanVia] = []
    /// Plan only: plan the way back from where this route arrives (start and destination swapped).
    var onReturnTrip: (() -> Void)? = nil
    /// Plan only, both ends places: make this connection a commute (#444), with its time and first line.
    var onCommute: (() -> Void)? = nil
    @State private var showsMap = false
    /// The step the map shows (#221): the full-screen map opens on it (iPhone), the big map frames it (iPad).
    @State private var mapFocus: Int?
    @State private var mapReady = false
    /// Ride whose vehicle trip is open (all stops, map, line), by its index in the trip.
    @State private var openedLeg: Int?
    /// Build your own connection (#142): the leg whose ways to go on are listed, and the route built from the choice.
    @State private var changedLeg: LegIndex?
    @State private var built: BuiltRoute?
    /// The ride whose change is moved to another stop or place (#143).
    @State private var changePoint: LegIndex?
    /// The screen opens with the top (time, lines) at once; changes, actions and steps follow a
    /// moment later, so a long trip never leaves the tap without an answer.
    @State private var showsAll = false
    /// Counts exit numbers arriving and exits picked: the advice under the rides is worked out again.
    @State private var exitsChanged = 0
    /// Bumped when road traffic for a bus on this route arrives (`RoadTrafficProvider`), so warnings are computed again.
    @State private var trafficReadings = 0
    @State private var addingTicket = false
    /// A change no longer works: leaving earlier still catches the same connection (`CatchEarlier`).
    @State private var earlier: CatchEarlier.Rescue?
    /// The ride being skipped (#324) and what to say when no next one was found.
    @State private var skipping: Int?
    @State private var skipNote: String?
    @Environment(WideMapState.self) private var wideMap: WideMapState?

    private var isBikeOrCar: Bool {
        let m = StreetComparison.streetMode(itinerary)
        return m == "BIKE" || m == "CAR"
    }

    /// A ride of a route you are still choosing can be swapped for another way to go on. A saved
    /// or running trip keeps its legs (its reminders and Live Activity follow them).
    private func canChange(_ leg: Leg) -> Bool {
        allowsLegChange && leg.isTransit && statusAt == nil && !isBikeOrCar && trips.saved(itinerary) == nil
    }

    /// The rides and their live times: a new delay looks for an earlier way again.
    private var liveTimesKey: String {
        itinerary.legs.map { leg -> String in
            "\(leg.mode)~\(leg.tripId ?? "")~\(Int(leg.startTime.timeIntervalSince1970))~\(Int(leg.endTime.timeIntervalSince1970))"
        }.joined(separator: "|")
    }

    private var resolvedFrom: String { fromName.isEmpty ? Self.placeName(itinerary.legs.first?.from) : fromName }
    private var resolvedTo: String { toName.isEmpty ? Self.placeName(itinerary.legs.last?.to) : toName }

    /// MOTIS names coordinate endpoints "START"/"END".
    static func placeName(_ p: Place?) -> String {
        guard let p, p.name != "START", p.name != "END" else { return L10n.t("Destination") }
        return p.name
    }

    var body: some View {
        let warnings = trafficReadings >= 0 ? TransferRisk.warnings(for: itinerary) : []
        List {
            // 1. What matters first: the way at a glance, when, how long, which lines, live state and warnings.
            // The route as the picture at the top (iPad: it is on the big map next to this panel already).
            if wideMap == nil {
                MapHeroSpace()
            }

            // Data missing along the way: the trip below may not be what really runs. A section of its own,
            // so the route card under it keeps its gap and its round corners (tap test 11 Dec 2026: the two
            // cards touched and the route card started square).
            let coverage = isBikeOrCar ? [] : CoverageGuide.notices(for: itinerary)
            if !coverage.isEmpty {
                Section { CoverageBanner(notices: coverage).coverageRow() }
            }

            Section {
                if let statusAt {
                    Clocked(every: 30) { now in
                        StatusBanner(status: statusAt(now), refreshedAt: refreshedAt)
                    }
                }
                // When to leave and the chain of lines in one row: as two list rows they stood far apart
                // (tap test 11 Dec 2026). Where to get on and off is in the steps below (each opens for its
                // stops). Not for cycling or driving the whole way: one mode, no changes, the time says it all.
                VStack(alignment: .leading, spacing: 12) {
                    Clocked(every: 30) { now in LeaveHero(itinerary: itinerary, now: now, framed: false) }
                    if !isBikeOrCar {
                        RouteSummary(itinerary: itinerary, showsTimes: false)
                    }
                }
                .listRowSeparator(.hidden)
                // The stops in between asked for ("Add stop"): where the route passes them, and when.
                ForEach(vias, id: \.stopId) { via in
                    if let window = via.window(in: itinerary) {
                        ViaPassageRow(via: via, times: PlanVia.times(window))
                            .listRowSeparator(.hidden, edges: .top)
                    }
                }
                if let note = Fmt.foreignZoneNote(tz: itinerary.legs.first?.from.tz, at: itinerary.startTime) {
                    Label(note, systemImage: "clock").font(.footnote).foregroundStyle(.secondary)
                }
                if StreetComparison.streetMode(itinerary) == "CAR" {
                    Label("Driving times are without traffic and parking.", systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let mode = StreetComparison.streetMode(itinerary), let start = itinerary.legs.first?.from,
                   let end = itinerary.legs.last?.to {
                    let app = DirectionsApp.current
                    Button {
                        app.open(end.coordinate, name: resolvedTo, mode: DirectionsApp.mode(street: mode),
                                 from: (start.coordinate, resolvedFrom))
                    } label: {
                        Label(app.openLabel, systemImage: "arrow.up.forward.app").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.soft)
                    .accessibilityIdentifier("openStreetRouteInMaps")
                }
            }

            if !showsAll {
                Section {
                    LogoLoader().frame(maxWidth: .infinity)
                }
            } else {
            // Warnings in one calm form: a coloured edge, the words in ink.
            if !warnings.isEmpty {
                Section {
                    ForEach(warnings, id: \.self) { w in
                        Notice(level: w.level == .missed ? .critical : .change, title: w.message)
                    }
                }
            }

            // Leave earlier and still catch the same train: the way there, then the route as it was.
            if let earlier {
                Section {
                    CatchEarlierRow(rescue: earlier) { built = BuiltRoute(itinerary: earlier.route) }
                }
            }

            // How sure each change is and what takes over if it breaks (smart routing).
            SmartChangesSection(itinerary: itinerary)

            // 2. What you can do with it (start, save, calendar, share, reminder) is the bar pinned to the
            // bottom, so it never sits between the overview and the steps, however long the trip.

            // 3. The way, step by step, as a timeline: times on the left, the line in its colour.
            // A saved or running trip shows it as one line like the live trip (Scotty style, feedback on
            // build 145: saved trips still had the old timeline). A tap on a ride opens its vehicle trip,
            // on a walk the map there.
            if statusAt != nil, !isBikeOrCar {
                Section("Steps") {
                    let steps = TripGuide.steps(itinerary)
                    let now = Date()
                    let live = now < itinerary.startTime ? -1 : TripGuide.timeIndex(steps, itinerary, at: now)
                    let rideIndex = steps.indices.contains(live) && steps[live].kind == .ride ? steps[live].legIndex : nil
                    TripLineDiagram(itinerary: itinerary, steps: steps, live: live, shown: nil, destination: resolvedTo,
                                    rideProgress: rideIndex.map { TripProgress.at(now, stops: itinerary.legs[$0].allStops) }) { i in
                        let step = steps[i]
                        if step.kind == .ride || step.kind == .wait, itinerary.legs[step.legIndex].tripId != nil {
                            openedLeg = step.legIndex
                        } else {
                            showOnMap(step.legIndex)
                        }
                    }
                }
            } else {
            Section("Steps") {
                // Where to ride and which way out of each station (`exitsChanged` redraws it).
                let advice: [Int: ExitAdvice] = exitsChanged >= 0 && !isBikeOrCar ? ExitAdvice.all(itinerary.legs) : [:]
                let city = CityPrefix.common(in: itinerary)
                ForEach(Array(itinerary.legs.enumerated()), id: \.offset) { index, leg in
                    if let transfer = TransferInfo(before: index, in: itinerary) {
                        TransferCard(info: transfer)
                    }
                    // Cycling or driving the whole way: the start is named, like the destination below.
                    TimelineLegRow(leg: leg, startName: index == 0 && isBikeOrCar ? resolvedFrom : nil,
                                   onOpenTrip: leg.tripId == nil ? nil : { openedLeg = index },
                                   onChange: canChange(leg) ? { changedLeg = LegIndex(id: index) } : nil,
                                   onChangeAt: canChange(leg) ? { changePoint = LegIndex(id: index) } : nil,
                                   exitAdvice: advice[index], exitWalk: exitWalk(after: index),
                                   onCorrectPart: { ExitAdvice.correctAndReport(index, in: itinerary.legs, to: $0) },
                                   cityPrefix: city,
                                   isOnMap: wideMap != nil && mapFocus == index,
                                   onShowOnMap: { showOnMap(index) },
                                   onSkip: canChange(leg) ? { skipRide(index) } : nil,
                                   isSkipping: skipping == index)
                    // Wish #47 (#324): a ride you won't catch, swiped aside; the next one replaces it.
                    .swipeActions(edge: .trailing) {
                        if canChange(leg) {
                            Button { skipRide(index) } label: { Label(L10n.t("Next one"), systemImage: "forward.end") }
                                .tint(Color.inkAction)
                        }
                    }
                    // Wish 70 (#426): swiped the other way, the ways on from this ride replace it.
                    .swipeActions(edge: .leading) {
                        if canChange(leg) {
                            Button { changedLeg = LegIndex(id: index) } label: {
                                Label(L10n.t("Go on another way"), systemImage: "arrow.triangle.branch")
                            }
                            .tint(Color.ink)
                        }
                    }
                }
                TimelineEndRow(time: itinerary.endTime, tz: itinerary.legs.last?.to.tz, name: resolvedTo)
            }
            }

            // Wish #45: a route built leg by leg (or saved) moves to another departure, its lines kept.
            if RouteShift.canShift(itinerary), itinerary.builtFrom != nil || trips.saved(itinerary) != nil {
                ShiftRouteSection(route: itinerary) { built = BuiltRoute(itinerary: $0) }
            }

            // The way back in one tap (Plan): the list with start and destination swapped, from the arrival on.
            if let onReturnTrip, !isBikeOrCar {
                Section {
                    Button(action: onReturnTrip) {
                        Label("Return trip", systemImage: "arrow.uturn.backward")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.soft)
                    .accessibilityIdentifier("returnTrip")
                    if let onCommute {
                        Button(action: onCommute) {
                            Label(L10n.t("Save as commute"), systemImage: "calendar.badge.clock")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.soft)
                        .accessibilityIdentifier("saveAsCommute")
                    }
                }
            }

            // 4. Tickets and fares for every network along the way, after the steps.
            // Cycling and driving are shown for comparison only: no trip, reminder or fares.
            if !isBikeOrCar {
                TripTicketSections(itinerary: itinerary, fromName: resolvedFrom, toName: resolvedTo) { addingTicket = true }
            }

            Section {
            } footer: {
                Text("All information without guarantee. Times, platforms and prices come from the operators' open data and can change at short notice.")
                    .accessibilityIdentifier("noGuaranteeNote")
            }
            }
        }
        .readableWidth()
        .sheet(isPresented: $addingTicket) { AddTicketView(tripId: trips.saved(itinerary)?.id) }
        .inkList(hero: wideMap == nil, onExpand: { mapFocus = nil; showsMap = true }) { insets in
            ZStack {
                Color.surface
                // Drawn a moment after the screen opens: building a map with a long route made the push wait.
                if mapReady { RouteMap(itinerary: itinerary, isPreview: true, previewInsets: insets).transition(.opacity) }
            }
        }
        // Start (or end) and the other actions stay one tap away while scrolling through long trips.
        // Outside the map hero: its overlay spans the whole list and would cover the bar.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !isBikeOrCar && showsAll {
                TripActionBar(itinerary: itinerary, fromName: resolvedFrom, toName: resolvedTo)
                    .clearOfLiveBar()
            }
        }
        // A broken or unlikely change before the trip has started: look for an earlier way to the same connection.
        .task(id: liveTimesKey) {
            guard allowsLegChange, !isBikeOrCar else { earlier = nil; return }
            earlier = await CatchEarlier.search(itinerary, options: RouteOptions.load())
        }
        // Exit numbers of the stations the trip leaves on foot ("Take exit B2"), from OpenStreetMap.
        .task(id: itinerary.id) {
            guard !isBikeOrCar else { return }
            if await StationExits.shared.load(itinerary) { exitsChanged += 1 }
            // Platforms for "Board at the front"; after the exits, which may be what the hint aims at.
            await StationPlatforms.shared.load(itinerary)
        }
        .onReceive(NotificationCenter.default.publisher(for: StationPlatforms.changed)) { _ in exitsChanged += 1 }
        .onReceive(NotificationCenter.default.publisher(for: StationExits.preferenceChanged)) { _ in exitsChanged += 1 }
        // Road traffic on bus legs without live times (Settings → Smart routing, off by default).
        .task(id: itinerary.id) {
            guard !isBikeOrCar else { return }
            await RoadTrafficProvider.load(itinerary)
        }
        .onReceive(NotificationCenter.default.publisher(for: RoadTrafficStore.changed)) { _ in trafficReadings += 1 }
        .task {
            guard !mapReady || !showsAll else { return }
            try? await Task.sleep(for: .milliseconds(60))
            showsAll = true
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation(.easeOut(duration: 0.2)) { mapReady = true }
        }
        .fullScreenCover(isPresented: $showsMap) {
            RouteMapScreen(itinerary: itinerary, focusedLeg: mapFocus) { showsMap = false }
        }
        .navigationDestination(item: $openedLeg) { i in
            if let leg = itinerary.legs[safe: i], let trip = TripView(leg: leg) { trip }
        }
        .sheet(item: $changedLeg) { i in
            NavigationStack {
                LegChangeView(route: itinerary, index: i.id) { built = BuiltRoute(itinerary: $0) }
            }
        }
        .sheet(item: $changePoint) { i in
            NavigationStack {
                ChangePointView(route: itinerary, index: i.id) { built = BuiltRoute(itinerary: $0) }
            }
        }
        .alert(Text(verbatim: skipNote ?? ""), isPresented: Binding(get: { skipNote != nil }, set: { if !$0 { skipNote = nil } })) {
            Button("OK", role: .cancel) { skipNote = nil }
        }
        // The built route is a route like any other: start it, save it, change it again.
        .navigationDestination(item: $built) { route in
            ItineraryDetailView(itinerary: route.itinerary, fromName: fromName, toName: toName)
        }
        .navigationTitle("Route")
        .wideMapScene(.route(itinerary, focus: mapFocus))
        .screenTrail("Route")
        .navigationBarTitleDisplayMode(.inline)
        // Tickets only for a saved trip: looking at a route shows none.
        .showPassToolbar(tripId: trips.saved(itinerary)?.id, at: itinerary.startTime,
                         enabled: Features.passes && trips.saved(itinerary) != nil)
        // A trip unsaved here is only deleted when the screen closes, not when a detail is pushed.
        .onDisappear { if !isPresented { trips.discardPendingRemovalsLater() } }
        .onChange(of: isPresented) { _, presented in if !presented { trips.discardPendingRemovalsLater() } }
    }
}

extension ItineraryDetailView {
    /// Skip the ride at `index` and take the next one (#324): the legs before it stay, the rest is planned
    /// again from its stop after it leaves, and the new route opens like a route built leg by leg.
    func skipRide(_ index: Int) {
        guard skipping == nil, let restart = SkipRide.restart(itinerary, at: index) else { return }
        skipping = index
        Task {
            defer { skipping = nil }
            var page: String?
            for _ in 0..<2 {
                guard let res = try? await TransitousClient.shared.plan(
                    from: restart.from.coordinate, to: restart.to.coordinate, time: restart.earliest, arriveBy: false,
                    pageCursor: page, options: RouteOptions.load(), stops: PlanStops(from: restart.from.stopId, to: restart.to.stopId))
                else {
                    skipNote = L10n.t("The connection could not be loaded. Check your connection and try again.")
                    return
                }
                if let next = SkipRide.next(itinerary, at: index, from: res.itineraries) {
                    built = BuiltRoute(itinerary: next)
                    return
                }
                guard let more = res.nextPageCursor else { break }
                page = more
            }
            skipNote = L10n.t("No later departure found.")
        }
    }

    /// A step tapped in the list: on iPhone the full map opens framed on it; on iPad the big map
    /// next to the panel frames it, and a second tap shows the whole route again.
    func showOnMap(_ index: Int) {
        if wideMap != nil {
            mapFocus = mapFocus == index ? nil : index
        } else {
            mapFocus = index
            showsMap = true
        }
    }

    /// The walk out of a station after the ride at `index`, where its exit can be picked.
    func exitWalk(after index: Int) -> Leg? {
        StationExits.leavesStation(itinerary.legs, at: index + 1) ? itinerary.legs[index + 1] : nil
    }
}

/// Time, duration and the chain of lines, e.g. 🚶 › S8 › U6 › 🚶.
struct RouteSummary: View {
    let itinerary: Itinerary
    /// Off under the leave card, which already shows them.
    var showsTimes = true
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Chosen by text size, not ViewThatFits: measuring both layouts in a self-sizing row
            // can make the row's height flip between passes.
            if showsTimes {
                if typeSize.isAccessibilitySize {
                    stackedTimes
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(Fmt.time(itinerary.startTime, tz: itinerary.legs.first?.from.tz)) – \(Fmt.time(itinerary.endTime, tz: itinerary.legs.last?.to.tz))")
                            .font(.title2.weight(.bold).monospacedDigit())
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 8)
                        DurationFigure(seconds: itinerary.duration)
                            .lineLimit(1).fixedSize()
                    }
                }
            }
            legChain
            HStack(spacing: 6) {
                Text(Fmt.changes(itinerary.transfers))
                if itinerary.hasRealtime && !Connectivity.shared.isOffline {
                    Text(verbatim: "·")
                    Label("Live", systemImage: "dot.radiowaves.left.and.right")
                        .foregroundStyle(Color.live)
                }
                if itinerary.isCancelled {
                    Text(verbatim: "·")
                    Text("Cancelled").foregroundStyle(Color.danger)
                }
            }
            .font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var stackedTimes: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(Fmt.time(itinerary.startTime, tz: itinerary.legs.first?.from.tz)) – \(Fmt.time(itinerary.endTime, tz: itinerary.legs.last?.to.tz))")
                .font(.title2.bold().monospacedDigit())
            DurationFigure(seconds: itinerary.duration)
        }
    }

    private var legChain: some View {
        // Short walks between platforms are noise in the overview; the steps list keeps them.
        // A long trip with many rides shows only the rides, so the chain stays one or two lines.
        let rides = itinerary.legs.filter(\.isTransit).count
        let legs = itinerary.legs.filter { $0.isTransit || (rides <= 4 && $0.duration >= 120) }
        return FlowRow(spacing: 6) {
            ForEach(Array(legs.enumerated()), id: \.offset) { _, leg in
                // No arrows between them: once the chain wraps, a line starting with "›" read as noise.
                if leg.isTransit {
                    LineBadge(leg)
                } else {
                    HStack(spacing: 2) {
                        Image(systemName: ModeStyle.symbol(leg.mode))
                        Text(verbatim: "\(max(1, leg.duration / 60))")
                    }
                    .font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).frame(minHeight: 24)
                    .background(Color.inkFill, in: Capsule())
                }
            }
        }
    }
}

/// Wraps its children onto new lines when they do not fit (long routes with many changes).
struct FlowRow: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let frames = arrange(subviews, maxWidth: maxWidth)
        let width = frames.map(\.maxX).max() ?? 0
        let height = frames.map(\.maxY).max() ?? 0
        return CGSize(width: min(width, maxWidth), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        // The same arrangement as when measuring, so rows never differ between the two.
        let frames = arrange(subviews, maxWidth: proposal.width ?? bounds.width)
        for (v, f) in zip(subviews, frames) {
            v.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(f.size))
        }
    }

    private func arrange(_ subviews: Subviews, maxWidth: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        var rows: [Range<Int>] = []
        var rowStart = 0
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > maxWidth {
                rows.append(rowStart..<frames.count); rowStart = frames.count
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: s))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
        rows.append(rowStart..<frames.count)
        // Small pieces (a walk's minutes) sit centred next to taller line badges, not at the top.
        for r in rows where !r.isEmpty {
            let h = frames[r].map(\.height).max() ?? 0
            for i in r { frames[i].origin.y += (h - frames[i].height) / 2 }
        }
        return frames
    }
}

extension StrokeStyle {
    /// Route lines on maps: always solid. Walks are told apart by colour (`Color.routeAhead`) and a
    /// slightly thinner line; the dotted walks of earlier builds broke up or vanished on the map.
    static func leg(_ isTransit: Bool, width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: isTransit ? width : max(3, width - 1), lineCap: .round, lineJoin: .round)
    }
}

/// The whole route on a map, with start and destination.
struct RouteMap: View {
    let itinerary: Itinerary
    /// The small map at the top of a route: no location dot, no controls (it still moves and zooms).
    var isPreview = false
    /// As the picture at the top of the route (`MapHero`): the covered edges of the map, so the
    /// route fills the part that shows.
    var previewInsets: EdgeInsets? = nil
    /// The step tapped in the list (#221): framed, drawn on top, the other legs faded.
    var focusedLeg: Int? = nil
    @AppStorage(MapProvider.defaultsKey) private var mapProvider = MapProvider.apple.rawValue
    @Environment(LocationManager.self) private var location
    @State private var mapHeading = 0.0
    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        #if canImport(GoogleMaps)
        if MapProvider.usesGoogle(mapProvider) {
            GoogleMapView(content: googleContent, camera: .fit(Self.framePoints(itinerary)))
        } else {
            appleMap
        }
        #else
        appleMap
        #endif
    }

    /// The route alone frames the map: not where you are now (which zoomed out to the whole country).
    static func framePoints(_ it: Itinerary) -> [LatLon] {
        it.legs.flatMap { $0.overviewPath + [$0.from.coordinate, $0.to.coordinate] }
    }

    /// The route's bounding box with a margin, so the ends never sit under the map's edge or buttons.
    /// `aspect` (width / height of the map view) widens the short side, so the whole route fits
    /// instead of being cropped: a north–south drive in the wide preview lost both ends.
    static func frame(_ it: Itinerary, margin: Double = 0.18, aspect: Double? = nil) -> MKMapRect? {
        frame(framePoints(it), margin: margin, aspect: aspect)
    }

    /// `frame` for any points: a whole route or one step of it.
    static func frame(_ latLons: [LatLon], margin: Double = 0.18, aspect: Double? = nil) -> MKMapRect? {
        let points = latLons.filter(\.isValidCoordinate).map { MKMapPoint($0.clCoordinate) }
        guard let first = points.first else { return nil }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) }
        // At least ~400 m across, so a short walk is not zoomed in to the pavement.
        let minSide = 400 * MKMapPointsPerMeterAtLatitude(first.coordinate.latitude)
        let w = max(maxX - minX, minSide), h = max(maxY - minY, minSide)
        let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
        var pw = w * (1 + 2 * margin), ph = h * (1 + 2 * margin)
        if let aspect, aspect.isFinite, aspect > 0 {
            if pw / ph < aspect { pw = ph * aspect } else { ph = pw / aspect }
        }
        return MKMapRect(x: cx - pw / 2, y: cy - ph / 2, width: pw, height: ph)
    }

    /// The rectangle to show so that `points` (with a margin) fill the part of a map of `size`
    /// that `insets` leave visible.
    static func fit(_ points: [LatLon], size: CGSize, insets: EdgeInsets, margin: Double = 0.15) -> MKMapRect? {
        let mapPoints = points.filter(\.isValidCoordinate).map { MKMapPoint($0.clCoordinate) }
        guard let first = mapPoints.first else { return nil }
        let vw = Double(size.width - insets.leading - insets.trailing)
        let vh = Double(size.height - insets.top - insets.bottom)
        guard vw > 20, vh > 20 else { return nil }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in mapPoints { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) }
        let minSide = 400 * MKMapPointsPerMeterAtLatitude(first.coordinate.latitude)
        var pw = max(maxX - minX, minSide) * (1 + 2 * margin)
        var ph = max(maxY - minY, minSide) * (1 + 2 * margin)
        // The visible part's shape: widen the short side so nothing is cut off.
        if pw / ph < vw / vh { pw = ph * vw / vh } else { ph = pw * vh / vw }
        let perPoint = pw / vw
        let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
        return MKMapRect(x: cx - pw / 2 - Double(insets.leading) * perPoint,
                         y: cy - ph / 2 - Double(insets.top) * perPoint,
                         width: Double(size.width) * perPoint,
                         height: Double(size.height) * perPoint)
    }

    private var googleContent: GoogleMapContent {
        var content = GoogleMapContent(lines: itinerary.legs.map {
            GoogleMapContent.Line(points: $0.overviewPath, color: $0.isTransit ? $0.lineStroke : Color.routeAhead,
                                  width: $0.isTransit ? 5 : 4)
        })
        content.add(DisruptionMap.of(itinerary))
        for p in RouteChangePoints.of(itinerary) {
            let border = p.role == .board ? itinerary.legs[p.legIndex].lineStroke : Color.inkAction
            content.pins.append(.init(coordinate: p.coordinate, kind: .dot(color: .white, border: border, size: 16, borderWidth: 4)))
        }
        if let first = itinerary.legs.first {
            content.pins.append(.init(coordinate: first.from.coordinate,
                                      kind: .dot(color: .white, border: Color.inkAction, size: 16, borderWidth: 4)))
        }
        if let last = itinerary.legs.last {
            content.pins.append(.init(coordinate: last.to.coordinate,
                                      kind: .dot(color: Color.inkAction, border: .white, size: 18, borderWidth: 3)))
        }
        return content
    }

    /// What the camera shows: the whole route, or the focused step with room around it.
    private func camera(size: CGSize) -> MapCameraPosition {
        let points = focusedLeg.map { RouteChangePoints.framePoints(itinerary, leg: $0) } ?? Self.framePoints(itinerary)
        let rect: MKMapRect?
        if let previewInsets {
            rect = Self.fit(points, size: size, insets: previewInsets)
        } else {
            rect = Self.frame(points, aspect: size.height > 0 ? Double(size.width / size.height) : nil)
        }
        return rect.map { MapCameraPosition.rect($0) } ?? .automatic
    }

    /// The legs in drawing order: the focused one last, on top of the others.
    private var drawnLegs: [(offset: Int, element: Leg)] {
        let all = Array(itinerary.legs.enumerated()).map { (offset: $0.offset, element: $0.element) }
        guard let focusedLeg else { return all }
        return all.filter { $0.offset != focusedLeg } + all.filter { $0.offset == focusedLeg }
    }

    private var appleMap: some View {
        GeometryReader { geo in
            appleMapContent
                .onAppear { position = camera(size: geo.size) }
                .onChange(of: focusedLeg) { _, _ in
                    withAnimation(.easeInOut(duration: 0.45)) { position = camera(size: geo.size) }
                }
        }
    }

    private var appleMapContent: some View {
        // The preview moves and zooms too; it only hides its controls and labels.
        Map(position: $position, interactionModes: .all) {
            ForEach(drawnLegs, id: \.offset) { index, leg in
                let faded = focusedLeg != nil && focusedLeg != index
                let width: CGFloat = (isPreview ? 4 : 5) + (focusedLeg == index ? 2 : 0)
                MapPolyline(coordinates: leg.overviewPath.map(\.clCoordinate))
                    .stroke((leg.isTransit ? leg.lineStroke : Color.routeAhead).opacity(faded ? 0.3 : 1),
                            style: .leg(leg.isTransit, width: width))
            }
            // Closed stretches and alerts (Dec 2026): red dashes on the line, a sign at the stop.
            DisruptionMarks(disruption: DisruptionMap.of(itinerary))
            RouteChangeMarks(itinerary: itinerary, focusedLeg: focusedLeg, showsNames: !isPreview)
            if let first = itinerary.legs.first {
                Annotation("", coordinate: first.from.coordinate.clCoordinate, anchor: .center) { RouteMark(kind: .start) }
            }
            if let last = itinerary.legs.last {
                Annotation(isPreview ? "" : ItineraryDetailView.placeName(last.to),
                           coordinate: last.to.coordinate.clCoordinate, anchor: .center) { RouteMark(kind: .destination) }
            }
            // You, on top; not in the small picture at the top.
            if !isPreview {
                YouAreHere(here: location.coordinate, heading: location.heading, mapHeading: mapHeading)
            }
        }
        .publitMapStyle()
        .mapControlVisibility(isPreview ? .hidden : .automatic)
        .mapControls { MapUserLocationButton(); MapCompass(); MapScaleView() }
        .onMapCameraChange(frequency: .onEnd) { mapHeading = $0.camera.heading }
    }
}

/// The logo's marks on a map: a ring where the trip starts, the ink dot where it ends,
/// small rings where you change (route maps use `ChangePointMark` for changes, #221).
struct RouteMark: View {
    enum Kind { case start, change, destination }
    let kind: Kind

    var body: some View {
        switch kind {
        case .start:
            Circle().fill(.white).frame(width: 16, height: 16)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.85), lineWidth: 4))
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
        case .change:
            Circle().fill(.white).frame(width: 10, height: 10)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.75), lineWidth: 2))
        case .destination:
            Circle().fill(Color.black.opacity(0.9)).frame(width: 18, height: 18)
                .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
        }
    }
}

/// The kind of train (Railjet, regional train …) and whether the vehicle takes a wheelchair.
struct VehicleKindLine: View {
    let leg: Leg

    var body: some View {
        let kind = VehicleKind.of(leg)
        HStack(spacing: 6) {
            Text(verbatim: kind.summary)
            if let access = kind.accessText {
                Text(verbatim: "·").accessibilityHidden(true)
                Label {
                    Text(verbatim: access)
                } icon: {
                    Image(systemName: "figure.roll")
                }
                .labelStyle(.titleAndIcon)
                .foregroundStyle(kind.access == .accessible ? Color.secondary : Color.delay)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("vehicleKind")
    }
}

struct LegRow: View {
    let leg: Leg
    /// Its own coloured bar on the left; off inside the timeline, which draws the line itself.
    var bar = true

    var body: some View {
        if leg.isTransit {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    LineBadge(leg)
                    if let detail = leg.serviceDetail {
                        Text(verbatim: detail).font(.footnote.weight(.semibold))
                    }
                    Spacer(minLength: 4)
                    DurationFigure(seconds: leg.duration, size: 22)
                }
                DirectionLabel(direction: leg.shownDirection, circular: leg.isCircular)
                VehicleKindLine(leg: leg)
                if leg.isReplacementBus { Label("Rail replacement bus", systemImage: "bus.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Color.delay) }
                stopLine(label: "Board here", time: leg.startTime, delay: leg.delayMinutes,
                         name: leg.from.name, track: leg.from.track, tz: leg.from.tz, mode: leg.mode)
                HStack(spacing: 6) {
                    if let stops = leg.intermediateStops { Text(Fmt.stops(stops.count)); Text(verbatim: "·") }
                    Text(leg.realTime && !Connectivity.shared.isOffline ? [L10n.t("Live"), leg.liveSource].compactMap { $0 }.joined(separator: " · ") : L10n.t("Timetable"))
                }
                .font(.footnote).foregroundStyle(.secondary)
                stopLine(label: "Get off here", time: leg.endTime,
                         delay: Int((leg.endTime.timeIntervalSince(leg.scheduledEndTime) / 60).rounded()),
                         name: leg.to.name, track: leg.to.track, tz: leg.to.tz, mode: leg.mode)
                if leg.cancelled == true {
                    Text("This trip is cancelled.").font(.footnote.weight(.semibold)).foregroundStyle(Color.danger)
                }
                ServiceAlertsView(alerts: leg.serviceAlerts)
                GetOffButton(leg: leg)
            }
            .padding(.vertical, 6)
            .padding(.leading, bar ? 12 : 0)
            .overlay(alignment: .leading) {
                if bar {
                    RoundedRectangle(cornerRadius: 2).fill(leg.lineStroke).frame(width: 4).padding(.vertical, 6)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityIdentifier("transitLeg")
        } else {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: leg.rental.map { $0.kind.symbol } ?? ModeStyle.symbol(leg.mode))
                    .foregroundStyle(leg.rental == nil ? Color.secondary : Color.ink).frame(width: 24)
                VStack(alignment: .leading, spacing: 4) {
                    if let r = leg.rental {
                        // Shared bike or scooter: whose, from where, and a link to rent it.
                        Text(verbatim: "\(r.kind.title) · \(r.systemName ?? ModeStyle.label(leg.mode))")
                        if let from = r.fromStationName, !from.isEmpty {
                            Text(L10n.f("Pick up at %@", from)).foregroundStyle(.secondary)
                        }
                        if let to = r.toStationName, !to.isEmpty {
                            Text(L10n.f("Return at %@", to)).foregroundStyle(.secondary)
                        }
                        if let d = leg.distance, d > 0 { Text(Fmt.distance(meters: d)).foregroundStyle(.secondary) }
                        if let url = r.bookingURL {
                            Link(destination: url) { Label("Rent in the provider's app", systemImage: "arrow.up.forward.app") }
                                .font(.subheadline.weight(.semibold))
                        }
                    } else {
                        Text(verbatim: ModeStyle.label(leg.mode))
                        if let d = leg.distance, d > 0 { Text(Fmt.distance(meters: d)).foregroundStyle(.secondary) }
                    }
                }
                Spacer(minLength: 4)
                DurationFigure(seconds: leg.duration, size: 22)
            }
            .font(.subheadline)
        }
    }

    private func stopLine(label: LocalizedStringKey, time: Date, delay: Int, name: String,
                          track: String?, tz: String?, mode: String? = nil) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Fmt.time(time, tz: tz)).font(.subheadline.weight(.semibold).monospacedDigit())
                    .lineLimit(1).fixedSize()
                if delay > 0 { Text(L10n.f("+%lld min", delay)).font(.footnote).foregroundStyle(Color.delay) }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(.footnote).foregroundStyle(.secondary)
                Text(verbatim: name).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                if let track = TransitLabels.clean(track) {
                    Text(PlatformWord.long(track, mode: mode)).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// "Remind me to get off" for one transit leg.
struct GetOffButton: View {
    let leg: Leg
    @State private var scheduled = false
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                Task { await toggle() }
            } label: {
                Label(scheduled ? L10n.t("Reminder set") : L10n.t("Remind me to get off"),
                      systemImage: scheduled ? "bell.fill" : "bell")
                    .labelStyle(.cardRow)
            }
            .buttonStyle(.borderless)
            if let note {
                Text(note).font(.footnote).foregroundStyle(.secondary)
                    .padding(.leading, CardRowLabelStyle.textLeading)
            }
        }
        .alignmentGuide(.listRowSeparatorLeading) { _ in CardRowLabelStyle.textLeading }
        .task { scheduled = await GetOffReminder.isScheduled(leg) }
    }

    private func toggle() async {
        if scheduled {
            GetOffReminder.cancel(for: leg)
            scheduled = false
            note = nil
            return
        }
        switch await GetOffReminder.schedule(for: leg) {
        case .scheduled(let date):
            scheduled = true
            note = L10n.f("We'll notify you at %@.", Fmt.time(date, tz: leg.to.tz))
        case .tooLate:
            note = L10n.t("This stop is less than two minutes away.")
        case .denied:
            note = L10n.t("Allow notifications for Publit in Settings.")
        }
    }
}

/// Live state of a saved trip.
struct StatusBanner: View {
    let status: TripStatus
    let refreshedAt: Date?

    private var color: Color {
        switch status.phase {
        case .cancelled: return .danger
        default: return status.delayMinutes > 0 ? .delay : .live
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(status.headline).font(.headline)
                Spacer()
                if status.phase != .arrived && status.phase != .cancelled {
                    Text(status.delayMinutes > 0 ? L10n.f("+%lld min", status.delayMinutes) : L10n.t("On time"))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(color)
                }
            }
            Text(status.detail).font(.subheadline).foregroundStyle(status.phase == .cancelled ? Color.danger : .secondary)
            if let refreshedAt {
                Text("Updated \(refreshedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One leg in the route timeline: when it starts, a stop on the line (solid in the line's colour,
/// dotted blue on foot) and the leg itself.
struct TimelineLegRow: View {
    let leg: Leg
    /// Named above the leg where the steps would otherwise not say where they start.
    var startName: String? = nil
    /// Opens the vehicle's whole trip (every stop, map, line); nil where there is none.
    var onOpenTrip: (() -> Void)? = nil
    /// Lists other ways to go on from where this ride starts (#142); nil where the legs are fixed.
    var onChange: (() -> Void)? = nil
    /// Moves the change after this ride to another stop or place (#143); nil where the legs are fixed.
    var onChangeAt: (() -> Void)? = nil
    /// Where to ride and which way out of the station (see `ExitAdvice`).
    var exitAdvice: ExitAdvice? = nil
    /// The walk out of the station after this ride: its exit can be picked here.
    var exitWalk: Leg? = nil
    /// "Not right?" under the part of the train to board.
    var onCorrectPart: ((ExitAdvice.Part?) -> Void)? = nil
    /// The town every stop of the trip starts with, left out of the names (`CityPrefix`).
    var cityPrefix: String? = nil
    /// This step is the one the map shows (iPad, where the map is beside the list).
    var isOnMap = false
    /// Shows this step on the map, framed and highlighted (#221); nil where there is no map.
    var onShowOnMap: (() -> Void)? = nil
    /// Skips this ride and takes the next one (#324); nil where the legs are fixed.
    var onSkip: (() -> Void)? = nil
    /// The next one is being looked up.
    var isSkipping = false
    /// Rides open to their stops, notes and the get-off alarm; closed they say where to get on and off.
    @State private var expanded = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .trailing, spacing: 4) {
                Text(Fmt.time(leg.startTime, tz: leg.from.tz))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if let onShowOnMap { mapButton(onShowOnMap) }
            }
            .frame(width: TimelineTime.width, alignment: .trailing)
            .padding(.top, 10)
            TimelineRail(color: leg.isTransit ? leg.lineStroke : Color.secondary, dotted: !leg.isTransit)
            VStack(alignment: .leading, spacing: 6) {
                if let startName {
                    Text(verbatim: startName).font(.headline).padding(.top, 6)
                }
                if leg.isTransit {
                    ride
                } else if let onShowOnMap, leg.rental == nil {
                    // A walk has nothing to open: the whole step shows it on the map, both its ends.
                    Button(action: onShowOnMap) { LegRow(leg: leg, bar: false).contentShape(Rectangle()) }
                        .buttonStyle(.pressableRow)
                        .accessibilityHint(Text("Show on map"))
                        .accessibilityIdentifier("walkLegOnMap")
                } else {
                    LegRow(leg: leg, bar: false)
                }
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 16))
        .listRowSeparator(.hidden)
    }

    private var ride: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    // The line itself opens the vehicle's whole trip, like a departure on a board.
                    if let onOpenTrip {
                        Button(action: onOpenTrip) {
                            HStack(spacing: 3) {
                                LineBadge(leg)
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.pressableRow)
                        .accessibilityLabel(Text(L10n.f("Line %@: all stops and map", leg.lineName)))
                        .accessibilityIdentifier("openLegTrip")
                    } else {
                        LineBadge(leg)
                    }
                    Button(action: toggle) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            if let detail = leg.serviceDetail {
                                Text(verbatim: detail).font(.footnote.weight(.semibold)).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            DurationFigure(seconds: leg.duration, size: 22)
                            Image(systemName: "chevron.down")
                                .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressableRow)
                    .accessibilityHint(Text(expanded ? "Hide stops" : "Show stops"))
                }
                Button(action: toggle) {
                    VStack(alignment: .leading, spacing: 8) {
                        DirectionLabel(direction: leg.shownDirection, circular: leg.isCircular)
                        VehicleKindLine(leg: leg)
                        stop(L10n.f("Board at %@", CityPrefix.short(leg.from.name, prefix: cityPrefix)), track: leg.from.track, time: nil, delay: leg.delayMinutes)
                        stop(L10n.f("Get off at %@", CityPrefix.short(leg.to.name, prefix: cityPrefix)), track: leg.to.track, time: leg.endTime,
                             delay: Int((leg.endTime.timeIntervalSince(leg.scheduledEndTime) / 60).rounded()))
                        if !expanded, !leg.serviceAlerts.isEmpty || leg.isReplacementBus {
                            Label("Service changes on this route", systemImage: "exclamationmark.triangle")
                                .font(.footnote.weight(.semibold)).foregroundStyle(Color.delay)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressableRow)
                .accessibilityHint(Text(expanded ? "Hide stops" : "Show stops"))
                .accessibilityIdentifier("transitLeg")
            }
            if leg.cancelled == true {
                Text("This trip is cancelled.").font(.footnote.weight(.semibold)).foregroundStyle(Color.danger)
            }
            if let exitAdvice {
                let choices = exitWalk.map { StationExits.shared.choices(for: $0) } ?? []
                let walk = exitWalk
                ExitAdviceRow(advice: exitAdvice, choices: choices, onCorrect: onCorrectPart,
                              onPick: walk == nil ? nil : { (e: StationEntrance?) in
                                  if let walk { StationExits.shared.setPreferred(e, for: walk) }
                              })
            }
            TrainDivisionNotice(leg: leg)
            CrowdingRow(leg: leg)
            if expanded {
                if leg.isReplacementBus {
                    Label("Rail replacement bus", systemImage: "bus.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Color.delay)
                }
                if let stops = leg.intermediateStops, !stops.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(stops.enumerated()), id: \.offset) { _, p in
                            HStack(spacing: 8) {
                                Text(verbatim: (p.departure ?? p.arrival).map { Fmt.time($0, tz: p.tz ?? leg.from.tz) } ?? "")
                                    .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                                    .frame(minWidth: 40, alignment: .leading)
                                Text(verbatim: CityPrefix.short(p.name, prefix: cityPrefix)).font(.footnote).lineLimit(1)
                                    .strikethrough(p.cancelled == true)
                            }
                        }
                    }
                    .padding(.leading, 2)
                }
                Text(leg.realTime && !Connectivity.shared.isOffline ? [L10n.t("Live"), leg.liveSource].compactMap { $0 }.joined(separator: " · ") : L10n.t("Timetable"))
                    .font(.footnote).foregroundStyle(.secondary)
                ServiceAlertsView(alerts: leg.serviceAlerts)
                if let onOpenTrip {
                    Button(action: onOpenTrip) {
                        Label(L10n.f("Line %@: all stops and map", leg.lineName), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                            .labelStyle(.cardRow)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("openLegTripRow")
                }
                if let onChange {
                    Button(action: onChange) {
                        Label(L10n.t("Go on another way"), systemImage: "arrow.triangle.branch")
                            .labelStyle(.cardRow)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("changeLeg")
                }
                if let onSkip {
                    Button(action: onSkip) {
                        HStack(spacing: 8) {
                            Label(L10n.t("Take the next one"), systemImage: "forward.end")
                                .labelStyle(.cardRow)
                            if isSkipping { ProgressView() }
                        }
                    }
                    .buttonStyle(.borderless)
                    .disabled(isSkipping)
                    .accessibilityIdentifier("skipRide")
                }
                if let onChangeAt {
                    Button(action: onChangeAt) {
                        Label(L10n.t("Change somewhere else"), systemImage: "mappin.and.ellipse")
                            .labelStyle(.cardRow)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("changeLegAt")
                }
                RideTicketButton(leg: leg)
                GetOffButton(leg: leg)
            }
        }
        .padding(.vertical, 6)
    }

    private func toggle() {
        withAnimation(.snappy(duration: 0.25)) { expanded.toggle() }
    }

    /// Under the time: this step on the map (filled while the map beside the list shows it).
    private func mapButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: isOnMap ? "map.fill" : "map")
                .font(.footnote.weight(.semibold))
                .frame(width: 34, height: 28)
                .background(Color.inkAction.opacity(isOnMap ? 0.16 : 0.08), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.pressable)
        .foregroundStyle(Color.inkAction)
        .accessibilityLabel(Text("Show on map"))
        .accessibilityAddTraits(isOnMap ? .isSelected : [])
        .accessibilityIdentifier("showLegOnMap")
    }

    /// "Board at …" / "Get off at …" over the full width, platform, time and delay in one line under it
    /// (UI audit on build 157: beside the name as columns they broke "Get off at Flughafen München" into three lines).
    private func stop(_ title: String, track: String?, time: Date?, delay: Int) -> some View {
        let platform = TransitLabels.clean(track)
        return VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            if platform != nil || time != nil || delay > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let time {
                        Text(Fmt.time(time, tz: leg.to.tz)).font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary)
                    }
                    if delay > 0 { Text(L10n.f("+%lld min", delay)).font(.footnote).foregroundStyle(Color.delay) }
                    if let platform {
                        Text(PlatformWord.long(platform, mode: leg.mode)).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// The end of the timeline: arrival time and the destination.
struct TimelineEndRow: View {
    let time: Date
    let tz: String?
    let name: String

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(Fmt.time(time, tz: tz))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(width: TimelineTime.width, alignment: .trailing)
            Image(systemName: "flag.checkered.circle.fill")
                .font(.title3).foregroundStyle(Color.ink)
                .frame(width: 18)
            Text(name).font(.headline)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 16))
        .listRowSeparator(.hidden)
        .accessibilityElement(children: .combine)
    }
}

private struct TimelineRail: View {
    let color: Color
    let dotted: Bool

    var body: some View {
        VStack(spacing: 0) {
            Circle()
                .strokeBorder(color, lineWidth: 3)
                .background(Circle().fill(Color.surface))
                .frame(width: 14, height: 14)
                .padding(.top, 12)
            RailLine()
                .stroke(color, style: StrokeStyle(lineWidth: dotted ? 3 : 5, lineCap: .round, dash: dotted ? [0.1, 7] : []))
                .frame(width: 18)
        }
        .frame(width: 18)
        .frame(maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

private struct RailLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return p
    }
}

/// The one number that decides: when to leave, and when you arrive. A soft card in the list's own
/// surface (not a bright slab in dark mode); each time is shown once.
struct LeaveHero: View {
    let itinerary: Itinerary
    let now: Date
    /// Its own card; off inside a list section, which already is one.
    var framed = true

    var body: some View {
        let tz = itinerary.legs.first?.from.tz
        let endTz = itinerary.legs.last?.to.tz
        let minutes = Int((itinerary.startTime.timeIntervalSince(now) / 60).rounded(.up))
        let soon = minutes <= 90 && minutes >= -1
        let big: String = soon
            ? Reach.leaveText(itinerary, minutes: minutes)
            : "\(Fmt.time(itinerary.startTime, tz: tz)) – \(Fmt.time(itinerary.endTime, tz: endTz))"
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if soon { SignatureDot(size: 8) }
                    Group {
                        if soon { Text(Fmt.time(itinerary.startTime, tz: tz)) }
                        else { Text(itinerary.startTime, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
                    }
                    .font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary)
                }
                Text(verbatim: big)
                    .font(.title2.weight(.bold).monospacedDigit())
                    .foregroundStyle(Color.ink)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if soon {
                    Text("Arrive").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    Text(Fmt.time(itinerary.endTime, tz: endTz))
                        .font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(Color.ink)
                } else {
                    DurationFigure(seconds: itinerary.duration, size: 24).fixedSize()
                }
            }
        }
        .padding(.horizontal, framed ? 16 : 0).padding(.vertical, framed ? 14 : 4)
        .background(framed ? Color.surface : .clear, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The time column of the route timeline: wide enough for "12:59 PM" on one line.
enum TimelineTime {
    static let width: CGFloat = {
        let pattern = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? ""
        return pattern.contains("a") ? 70 : 52
    }()
}

/// A stop in between in the route detail: a small ring like in the Plan card, "Via Linz Hbf", and the
/// times there ("10:13 – 10:45", or the time riding through) with the stay asked for.
struct ViaPassageRow: View {
    let via: PlanVia
    /// "11:15 – 11:47": arriving and leaving again (`PlanVia.times`).
    let times: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().strokeBorder(Color.ink, lineWidth: 2).frame(width: 9, height: 9)
                .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 1 }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: L10n.f("Via %@", via.place.name)).font(.subheadline.weight(.semibold))
                Text(verbatim: [times, PlanVia.stayTitle(via.stayMinutes)].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("detailVia")
    }
}

import SwiftUI
import MapKit

/// A departure to open as a trip, for value-based navigation.
struct TripTarget: Hashable {
    let stopTime: StopTime
    let stationId: String
    let stationName: String
    let coordinate: LatLon

    static func == (a: TripTarget, b: TripTarget) -> Bool { a.stopTime.id == b.stopTime.id && a.stationId == b.stationId }
    func hash(into h: inout Hasher) { h.combine(stopTime.id); h.combine(stationId) }
}

/// One vehicle's whole trip: every stop with live times, an estimated position, and "save this line".
struct TripView: View {
    let stopTime: StopTime
    /// Station the user came from (used to save the line there).
    let stationId: String
    let stationName: String
    let stationCoordinate: LatLon
    /// Where the user gets off, when opened from a ride of a planned trip: shown in bold too.
    var exitName: String? = nil

    @Environment(FavoritesStore.self) private var favorites
    @Environment(AppState.self) private var app
    @Environment(TripStore.self) private var trips
    @Environment(\.scenePhase) private var scenePhase
    @State private var isVisible = false
    @State private var trip: Itinerary?
    @State private var errorMessage: String?
    /// Stops at the station the user came from, worked out once per load instead of on every 15 s redraw.
    @State private var focusStops: Set<Int> = []
    /// Worked out once per load, not on every redraw: stops, alerts and the map's shape.
    @State private var stops: [Place] = []
    @State private var alerts: [Alert] = []
    @State private var shape: [LatLon] = []
    @State private var generation = 0
    @State private var now = Date()
    @State private var showsMap = false
    /// A stop of the trip whose departures were opened from its menu (#130).
    @State private var departuresStop: Place?
    /// "Plan from this vehicle": you are on board and go on from a stop still ahead.
    @State private var showsOnBoard = false
    /// The stop a get-off reminder is set for from this trip (wish #43), and what was said about it.
    @State private var getOffStop: String?
    @State private var getOffNote: String?
    @State private var getOffArrival: Date?
    /// What was said after following this departure on the lock screen (wish #76), or ending that.
    @State private var followNote: String?
    /// The saved ride made by "Follow on lock screen" on this screen. Only that one is removed again when
    /// following stops; a ride saved before (e.g. from "Plan from this vehicle") stays saved.
    @State private var createdFollowId: String?

    private var leg: Leg? { trip?.legs.first(where: \.isTransit) }
    private var savedLine: SavedLine {
        SavedLine(stopTime: stopTime, stopId: stationId, stopName: stationName, at: stationCoordinate)
    }

    var body: some View {
        List {
            // The trip as the map at the top, like Nearby and a route: movable right there.
            if leg != nil { MapHeroSpace() }
            Section {
                DepartureRow(stopTime: stopTime)
                ServiceAlertsView(alerts: trip == nil ? stopTime.serviceAlerts : alerts)
            }
            if let leg {
                let progress = TripProgress.at(now, stops: stops)
                Section {
                    OfflineNote()
                    statusLine(progress: progress, stops: stops, leg: leg)
                    NavigationLink {
                        VehicleTrackingView(stopTime: stopTime, stationName: stationName)
                    } label: {
                        Label("Track vehicle", systemImage: "scope")
                    }
                    .accessibilityIdentifier("trackVehicle")
                    // Wish #76 (as in the app Catch): the departure's countdown on the lock screen and in the
                    // Dynamic Island, without planning a route first.
                    if followedTrip != nil || canFollow(leg) {
                        Button { Task { await toggleFollow(leg) } } label: {
                            Label(followedTrip != nil ? L10n.t("Stop following") : L10n.t("Follow on lock screen"),
                                  systemImage: followedTrip != nil ? "lock.slash" : "lock.iphone")
                        }
                        .accessibilityIdentifier("followDeparture")
                    }
                    if let followNote {
                        Text(followNote).font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("followNote")
                    }
                    // On board: plan from this vehicle, the ride so far counts (idea: BudapestGO, BKK).
                    if progress != .finished {
                        Button { showsOnBoard = true } label: {
                            Label("Plan from this vehicle", systemImage: "arrow.triangle.branch")
                        }
                        .accessibilityIdentifier("planFromVehicle")
                    }
                }
                if let getOffNote {
                    Section {
                        Label(getOffNote, systemImage: getOffStop == nil ? "bell.slash" : "bell.fill")
                            .font(.subheadline)
                            .accessibilityIdentifier("getOffNote")
                    }
                }
                if !leg.trainDivisionAlerts.isEmpty {
                    Section { TrainDivisionNotice(leg: leg) }
                }
                Section("Stops") {
                    ForEach(Array(stops.enumerated()), id: \.offset) { i, stop in
                        // Tap a stop of the line: plan a route there (from this station or from here).
                        Menu {
                            if !focusStops.contains(i) {
                                Button { app.route(from: stationPlace, to: Self.place(stop)) } label: {
                                    Label(L10n.f("From %@ to here", stationName), systemImage: "tram")
                                }
                            }
                            Button { app.route(to: Self.place(stop), source: .line) } label: {
                                Label("Route here", systemImage: "arrow.triangle.turn.up.right.diamond")
                            }
                            Button { app.route(from: Self.place(stop), source: .line) } label: {
                                Label("Route from here", systemImage: "arrow.uturn.right")
                            }
                            // Wish #43: on the bus without a planned trip, an alert before your stop.
                            if canGetOff(at: i, progress: progress) {
                                Button { Task { await remindToGetOff(leg, at: stop) } } label: {
                                    Label(getOffStop == stop.name ? L10n.t("Reminder set") : L10n.t("Remind me to get off here"),
                                          systemImage: getOffStop == stop.name ? "bell.fill" : "bell")
                                }
                            }
                            // The stop's own departure board; back returns to this trip.
                            if (stop.parentId ?? stop.stopId) != nil {
                                Button { departuresStop = stop } label: {
                                    Label("Departures", systemImage: "clock")
                                }
                            }
                        } label: {
                            StopTimeRow(stop: stop, index: i, count: stops.count, isFocus: focusStops.contains(i),
                                        progress: progress, realTime: leg.realTime, color: leg.lineStroke)
                        }
                        .tint(.primary)
                        // The rail runs through the rows: no separators, the diagram's insets on the row itself.
                        .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 16))
                        .listRowSeparator(.hidden)
                        .accessibilityIdentifier("tripStop")
                    }
                }
                if let anchor = stops.indices.first(where: { focusStops.contains($0) }).map({ stops[$0] }) ?? stops.first {
                    Section {
                        NavigationLink { LineDetailView(line: LineRef(leg: leg, at: anchor)) } label: {
                            Label(L10n.f("Line %@: route and timetable", stopTime.lineName),
                                  systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        }
                    }
                }
            } else if let errorMessage {
                Text(errorMessage).foregroundStyle(.secondary)
            } else {
                LogoLoader()
            }
        }
        .readableWidth()
        .inkList(hero: leg != nil, onExpand: { showsMap = true }) { insets in
            tripMap(controls: false).safeAreaPadding(insets)
        }
        .fullScreenCover(isPresented: $showsMap) {
            NavigationStack {
                tripMap(controls: true)
                    .ignoresSafeArea(edges: .bottom)
                    .navigationTitle(stopTime.lineName)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showsMap = false } }
                    }
            }
        }
        .navigationDestination(item: $departuresStop) { stop in
            StopDeparturesView(stopId: stop.parentId ?? stop.stopId ?? "", name: stop.name, coordinate: stop.coordinate)
        }
        .sheet(isPresented: $showsOnBoard) {
            if let leg { OnBoardPlanView(trip: leg, lineName: stopTime.lineName) }
        }
        .ticking(every: 15, now: $now)
        .navigationTitle(stopTime.lineName)
        .screenTrail("Trip")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { favorites.toggle(savedLine) } label: {
                    Label(favorites.containsLine(savedLine.id) ? L10n.t("Saved line") : L10n.t("Save line"),
                          systemImage: favorites.containsLine(savedLine.id) ? "star.fill" : "star")
                        .confirmPulse(favorites.containsLine(savedLine.id))
                }
            }
        }
        .refreshable { await load() }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .task(id: isVisible && scenePhase == .active) {
            guard isVisible, scenePhase == .active else { return }
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: Energy.duration(30))
            }
        }
    }

    /// Where the departure was opened: the stop of this board on the vehicle's trip, else its first stop.
    private var boardIndex: Int { focusStops.min() ?? 0 }

    /// This departure, followed on the lock screen from here (a saved ride of this vehicle that wants a Live Activity).
    private var followedTrip: SavedTrip? {
        trips.trips.first {
            $0.followLive == true && OnBoardPlan.isRide($0.itinerary.id, of: stopTime.tripId)
                && $0.endTime.addingTimeInterval(LiveTripActivity.afterArrival) > now
        }
    }

    private func canFollow(_ leg: Leg) -> Bool {
        OnBoardPlan.follow(leg, board: boardIndex, now: now) != nil
    }

    /// Follows the departure like a planned trip (Live Activity with countdown, platform, delay and the ride),
    /// up to the stop of a get-off reminder set here, else to the end of the line. Tapped again, it ends.
    private func toggleFollow(_ leg: Leg) async {
        if let followed = followedTrip {
            trips.setFollowLive(followed.id, false)
            await LiveTripActivity.end(followed.id)
            if followed.id == createdFollowId, trips.activeTripId != followed.id { trips.remove(followed.id) }
            createdFollowId = nil
            followNote = L10n.t("No longer on the lock screen.")
        } else {
            let getOff = getOffStop.flatMap { name in stops.indices.first { $0 > boardIndex && stops[$0].name == name } }
            guard let ride = OnBoardPlan.follow(leg, board: boardIndex, getOff: getOff, now: .now), let first = ride.legs.first else {
                followNote = L10n.t("This departure has already left.")
                return
            }
            let existed = trips.saved(ride) != nil
            let saved = trips.ensureSaved(ride, from: first.from.name, to: first.to.name)
            createdFollowId = existed ? nil : saved.id
            trips.setFollowLive(saved.id, true)
            switch LiveTripActivity.start(saved, hasTicket: false) {
            case .started: followNote = L10n.t("Follow it on the lock screen and in the Dynamic Island.")
            case .tooEarly: followNote = L10n.t("Live updates on the lock screen start 8 hours before.")
            case .unavailable: followNote = L10n.t("Turn on Live Activities for Publit in Settings to follow it on the lock screen.")
            case .failed(let message): followNote = message
            }
        }
        AccessibilityNotification.Announcement(followNote ?? "").post()
    }

    /// A stop still ahead, after the one you board at.
    private func canGetOff(at i: Int, progress: TripProgress) -> Bool {
        guard i > 0, !isPast(i, progress: progress), stops[i].cancelled != true else { return false }
        if let board = focusStops.min() { return i > board }
        return true
    }

    /// Sets (or, tapped again, clears) the reminder for getting off at `stop`; one per trip.
    private func remindToGetOff(_ leg: Leg, at stop: Place) async {
        if let current = getOffStop, let old = stops.first(where: { $0.name == current }) {
            GetOffReminder.cancel(for: GetOffReminder.ride(leg, endingAt: old))
            getOffStop = nil
            if current == stop.name {
                getOffNote = L10n.t("Reminder removed")
                AccessibilityNotification.Announcement(getOffNote ?? "").post()
                return
            }
        }
        let ride = GetOffReminder.ride(leg, endingAt: stop)
        switch await GetOffReminder.schedule(for: ride) {
        case .scheduled(let date):
            getOffStop = stop.name
            getOffArrival = ride.endTime
            getOffNote = L10n.f("We'll remind you at %@ to get off at %@.", Fmt.time(date, tz: stop.tz ?? leg.to.tz), stop.name)
        case .tooLate:
            getOffNote = L10n.t("This stop is less than two minutes away.")
        case .denied:
            getOffNote = L10n.t("Allow notifications for Publit in Settings.")
        }
        // VoiceOver users hear the result right away (the wish came from someone riding with VoiceOver).
        AccessibilityNotification.Announcement(getOffNote ?? "").post()
    }

    private func isPast(_ i: Int, progress: TripProgress) -> Bool {
        switch progress {
        case .finished: return true
        case .notStarted: return false
        case .atStop(let k): return i < k
        case .between(let k, _): return i <= k
        }
    }

    @ViewBuilder
    private func statusLine(progress: TripProgress, stops: [Place], leg: Leg) -> some View {
        let text: String = {
            switch progress {
            case .notStarted: return L10n.t("Not departed yet")
            case .finished: return L10n.f("Arrived at %@", stops.last?.name ?? "")
            case .atStop(let i): return L10n.f("At %@", stops[i].name)
            case .between(let i, _): return L10n.f("Between %@ and %@", stops[i].name, stops[i + 1].name)
            }
        }()
        Label(text, systemImage: leg.realTime ? "dot.radiowaves.left.and.right" : "calendar")
            .font(.subheadline)
            .foregroundStyle(leg.realTime ? Color.live : Color.secondary)
        if !leg.realTime {
            Text("No live data for this trip. Position estimated from the timetable.")
                .font(.footnote).foregroundStyle(.secondary)
        } else {
            Text("Position estimated from live stop times.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func load() async {
        do {
            var fresh = try await TransitousClient.shared.trip(id: stopTime.tripId)
            let station = StopGrouping.normalizedName(stationName)
            // The departure it was opened from (board or route, extra live sources included) and
            // the live times of every stop, not only the trip's ends (wish #58).
            if let i = fresh.legs.firstIndex(where: \.isTransit) {
                fresh.legs[i] = TripLive.merge(fresh.legs[i], opened: stopTime)
            }
            let freshLeg = fresh.legs.first(where: \.isTransit)
            let all = freshLeg?.allStops ?? []
            let exit = exitName.map(StopGrouping.normalizedName)
            focusStops = Set(all.indices.filter {
                let name = StopGrouping.normalizedName(all[$0].name)
                return name == station || name == exit
            })
            alerts = Alert.relevant(stopTime.serviceAlerts + (freshLeg?.serviceAlerts ?? []))
            let freshShape = freshLeg?.legGeometry.mapPoints ?? []
            // The map is rebuilt only when the route or its stops moved, not for new times.
            if freshShape != shape || all.map(\.coordinate) != stops.map(\.coordinate) {
                shape = freshShape
                generation += 1
                HangLog.shared.note("trip loaded: \(all.count) stops, \(freshShape.count) map points, \(alerts.count) alerts")
            }
            stops = all
            trip = fresh
            errorMessage = nil
            // A get-off reminder set here moves with the live arrival while the trip is open.
            if let name = getOffStop, let freshLeg, let stop = all.first(where: { $0.name == name }),
               let at = stop.arrival ?? stop.departure, let set = getOffArrival, abs(at.timeIntervalSince(set)) >= 60 {
                getOffArrival = at
                _ = await GetOffReminder.schedule(for: GetOffReminder.ride(freshLeg, endingAt: stop))
            }
        } catch {
            if !(error is CancellationError) && (error as? URLError)?.code != .cancelled {
                errorMessage = error.localizedDescription
            }
        }
    }
}

extension TripView {
    @ViewBuilder
    fileprivate func tripMap(controls: Bool) -> some View {
        if let leg {
            TripMap(generation: generation, shape: shape, stops: stops.map(\.coordinate),
                    stopNames: stops.map(\.name),
                    color: leg.lineStroke, textColor: leg.lineTextColor, mode: leg.mode,
                    vehicle: TripProgress.position(TripProgress.at(now, stops: stops), stops: stops, path: shape),
                    disruption: DisruptionMap.of(stops: stops, path: shape, cancelled: leg.cancelled == true,
                                                 from: leg.startTime, to: leg.endTime),
                    controls: controls)
                .equatable()
        }
    }
}

/// The trip on a map, like the Nearby map: the line with its stops (named where there is room),
/// the vehicle, you with the arrow the way you face, the location button and the compass.
/// Redrawn only for a new load or a moved vehicle, not on every list update.
private struct TripMap: View, Equatable {
    let generation: Int
    let shape: [LatLon]
    let stops: [LatLon]
    let stopNames: [String]
    let color: Color
    let textColor: Color
    let mode: String
    let vehicle: LatLon?
    /// Stretches of this ride that do not run and stops with alerts.
    var disruption = DisruptionMap()
    /// Location button and compass: in the full map; the small one at the top keeps it clean like Nearby.
    var controls = true
    @Environment(LocationManager.self) private var location
    /// The map's own turn, so the arrow on your position keeps pointing the real way.
    @State private var mapHeading = 0.0

    static func == (a: TripMap, b: TripMap) -> Bool {
        a.generation == b.generation && a.controls == b.controls && a.vehicle?.lat == b.vehicle?.lat && a.vehicle?.lon == b.vehicle?.lon
    }

    var body: some View {
        Map(initialPosition: .automatic) {
            MapPolyline(coordinates: shape.map(\.clCoordinate))
                .stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            DisruptionMarks(disruption: disruption)
            ForEach(Array(stops.enumerated()), id: \.offset) { i, s in
                Annotation(i < stopNames.count ? stopNames[i] : "", coordinate: s.clCoordinate, anchor: .center) {
                    Circle().fill(.white).stroke(color, lineWidth: 2).frame(width: 9, height: 9)
                }
            }
            if let vehicle {
                Annotation("", coordinate: vehicle.clCoordinate, anchor: .center) {
                    Image(systemName: ModeStyle.symbol(mode))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(textColor)
                        .padding(6)
                        .background(color, in: Circle())
                        .accessibilityLabel("Estimated vehicle position")
                }
                .annotationTitles(.hidden)
            }
            YouAreHere(here: location.coordinate, heading: location.heading, mapHeading: mapHeading)
        }
        .publitMapStyle()
        .mapControls { MapUserLocationButton(); MapCompass() }
        .mapControlVisibility(controls ? .automatic : .hidden)
        .onMapCameraChange(frequency: .onEnd) { mapHeading = $0.camera.heading }
        .compassWhileShown("tripMap")
    }
}

/// One stop of the vehicle's trip on the same line as the live trip's overview (`DiagramRow`, like ÖBB
/// Scotty): the time on the left, the line in its colour through every row, the travelled part faded,
/// the stop where you board or get off as a ringed station, the stop the vehicle is at or heading to
/// with the yellow dot. One look for stops wherever a ride's stops are listed (feedback 2026-12-06).
private struct StopTimeRow: View {
    let stop: Place
    let index: Int
    let count: Int
    let isFocus: Bool
    let progress: TripProgress
    let realTime: Bool
    let color: Color

    var body: some View {
        let mark = Self.mark(index, progress: progress)
        let reached = { (i: Int) in Self.mark(i, progress: progress) == .past || Self.mark(i, progress: progress) == .here }
        DiagramRow(time: stop.departure ?? stop.arrival,
                   scheduled: realTime ? (stop.scheduledDeparture ?? stop.scheduledArrival) : nil, tz: stop.tz,
                   top: index == 0 ? .none : .line(done: reached(index)),
                   bottom: index == count - 1 ? .none : .line(done: reached(index + 1)),
                   node: mark == .here || mark == .next ? .you : (isFocus ? .station : .stop),
                   color: color, done: mark == .past, small: !isFocus) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: stop.name)
                        .font((isFocus ? Font.subheadline : .footnote).weight(isFocus || mark == .here || mark == .next ? .semibold : .regular))
                        .strikethrough(stop.cancelled == true)
                        .lineLimit(1)
                    // Wish #69: where the vehicle waits, arrival and departure apart.
                    if let dwell = StopDwell.line(stop) {
                        Text(verbatim: dwell).font(.footnote).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if let track = TransitLabels.clean(stop.track) {
                    Text(verbatim: L10n.f("Pl. %@", track))
                        .font(.footnote).foregroundStyle(.secondary)
                        .lineLimit(1).fixedSize()
                }
            }
        }
    }

    /// Where the vehicle is, as on the live trip's stops; before it leaves and after it arrives no stop has the dot.
    static func mark(_ i: Int, progress: TripProgress) -> GuideStopRow.Mark {
        switch progress {
        case .notStarted: return .ahead
        case .finished: return .past
        case .atStop(let s): return i < s ? .past : i == s ? .here : .ahead
        case .between(let s, _): return i <= s ? .past : i == s + 1 ? .next : .ahead
        }
    }
}

extension TripView {
    /// The whole trip of the vehicle behind one ride of a planned trip: every stop, also those before
    /// boarding, with the boarding and exit stops in bold.
    init?(leg: Leg) {
        guard let st = StopTime(leg: leg) else { return nil }
        self.init(stopTime: st, stationId: leg.from.stationId, stationName: leg.from.name,
                  stationCoordinate: leg.from.coordinate, exitName: leg.to.name)
    }

    /// The station this trip was opened from, as a start for "From … to here".
    var stationPlace: SavedPlace {
        SavedPlace(id: "stop|\(stationId)", name: stationName, subtitle: nil,
                   lat: stationCoordinate.lat, lon: stationCoordinate.lon, stopId: stationId)
    }

    static func place(_ stop: Place) -> SavedPlace {
        let id = stop.parentId ?? stop.stopId
        return SavedPlace(id: "stop|\(id ?? "\(stop.lat),\(stop.lon)")", name: stop.name, subtitle: nil,
                          lat: stop.lat, lon: stop.lon, stopId: id)
    }
}

/// Next departures of one saved line at its saved stop.
struct LineDeparturesView: View {
    let line: SavedLine
    @Environment(\.scenePhase) private var scenePhase
    @State private var isVisible = false
    @State private var departures: [StopTime] = []
    @State private var errorMessage: String?
    @State private var loaded = false

    var body: some View {
        List {
            Section {
                if let errorMessage, departures.isEmpty {
                    Text(errorMessage).foregroundStyle(.secondary)
                } else if !loaded {
                    LogoLoader()
                } else if departures.isEmpty {
                    Text("No departures of \(line.lineName) in the next hours.").foregroundStyle(.secondary)
                }
                ForEach(departures) { st in
                    NavigationLink {
                        TripView(stopTime: st, stationId: line.stopId, stationName: line.stopName,
                                 stationCoordinate: line.coordinate)
                    } label: { DepartureRow(stopTime: st) }
                    .linkIndicatorHidden()
                }
            } header: {
                HStack { LineBadge(line); Text(SavedLineRow.subtitle(line)).textCase(nil) }
            }
        }
        .readableWidth()
        .inkList()
        .navigationTitle(line.lineName)
        .screenTrail("Line trip")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .task(id: isVisible && scenePhase == .active) {
            guard isVisible, scenePhase == .active else { return }
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: Energy.duration(30))
            }
        }
    }

    private func load() async {
        do {
            let res = try await TransitousClient.shared.departures(stopId: line.stopId, count: 100,
                                                                  radius: StopDeparturesView.stationRadius)
            departures = StopTime.upcoming(res.stopTimes).filter(line.matches)
            errorMessage = nil
        } catch {
            if !(error is CancellationError) && (error as? URLError)?.code != .cancelled {
                errorMessage = error.localizedDescription
            }
        }
        loaded = true
    }
}

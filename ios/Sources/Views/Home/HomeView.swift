import SwiftUI

/// The Home tab: the alerts of saved stops, the saved stops (one card each, paged), and the stops nearby, in the order
/// of `HomeSection`. Nothing here is a copy of another screen's data: saved stops and nearby stops read the same sources as
/// the Nearby board and the stop page. The tab's bar is hidden; Settings is reached from Profile.
struct HomeView: View {
    @Environment(AppState.self) private var app
    @Environment(FavoritesStore.self) private var favorites
    @Environment(LocationManager.self) private var location
    @State private var nearby: [NearbyStop] = []
    @State private var nearbyFailed = false
    @State private var stopAlerts: [StopAgencyNotices] = []

    var body: some View {
        let input = HomeInput(savedStopCount: favorites.stops.count, nearbyCount: nearby.count,
                              stopAlertCount: stopAlerts.count)
        let sections = HomeRules.visible(input)

        List {
            ForEach(sections, id: \.self) { section in
                switch section {
                case .stopAlerts:
                    stopAlertsSection
                case .savedStops:
                    savedStopsSection
                case .nearby:
                    nearbySection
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
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: Bindable(app).showGoNow) { GoNowView() }
        .task {
            // Nearby stops and the notices of saved stops; the board refreshes every 30 seconds while Home is on screen.
            while !Task.isCancelled {
                await refreshNearby()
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
            Text("Alerts")
        }
    }

    /// Saved stops: one card per stop with its next departures, swiped sideways; the dots show which one.
    private var savedStopsSection: some View {
        Section {
            TabView {
                ForEach(favorites.stops) { stop in
                    HomeStopBoard(place: stop, isFirst: stop.id == favorites.stops.first?.id)
                        .padding(16)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(Color.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .padding(.horizontal, 4)
                        .padding(.bottom, 26)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .frame(height: 300)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.ground)
        } header: {
            Text("Saved stops")
        }
    }

    /// Stops within 500 m. Without location the section says how to see them; the Nearby screen keeps the rest.
    private var nearbySection: some View {
        Section {
            if nearby.isEmpty, !location.hasFix {
                Text("Turn on location to see stops near you.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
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

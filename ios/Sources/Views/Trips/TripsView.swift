import SwiftUI

/// The Trips tab: the next trip first, then the trips saved on this device and the account's dated journeys (Upcoming),
/// the trips that are over (Past), and the usual routes in their own group. Each state has its own screen.
/// The tab's bar is hidden: the title is the segment, and the add key floats bottom trailing.
struct TripsView: View {
    @Environment(AppState.self) private var app
    @Environment(TripStore.self) private var trips
    @Environment(PassStore.self) private var passes
    @State private var segment: TripsSegment = .upcoming
    @State private var query = ""
    @State private var journeys: [SherlaneJourney] = []
    @State private var usualRoutes: [SherlaneJourney] = []
    @State private var loading = false
    @State private var failed = false

    var body: some View {
        let now = Date()
        let rows = segmentRows(now: now)
        // Upcoming: the next trip first (`TripsRules.nextFirst`); Past keeps its own order.
        let ordered = segment == .upcoming ? TripsRules.nextFirst(rows, followedId: trips.activeTripId) : rows
        let shown = ordered.filter { TripsRules.matches(query, in: [$0.title]) }
        let state = TripsRules.state(total: rows.count, matching: shown.count, loading: loading, failed: failed)
        // The next trip leads in its own section while the search keeps it; the list holds the rest.
        let next = segment == .upcoming && shown.first?.id == ordered.first?.id ? shown.first : nil
        let listRows = next == nil ? shown : Array(shown.dropFirst())

        List {
            if failed, !journeys.isEmpty || !rows.isEmpty {
                Section {
                    HStack {
                        Text("Couldn't load your journeys").font(.subheadline).foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Button(L10n.t("Try again")) { Task { await load() } }
                            .buttonStyle(.borderless)
                    }
                }
            }
            if segment == .past, !shown.isEmpty || !trips.lostTime.isEmpty {
                // Lost time (#321) on top: what delays cost these trips.
                LostTimeSection()
            }
            if let next {
                nextTripSection(next)
            }
            Section {
                ForEach(listRows) { row in
                    entry(row, past: segment == .past)
                }
            }
            if segment == .upcoming, !usualRoutes.isEmpty {
                let routes = usualRoutes.filter { TripsRules.matches(query, in: [$0.name]) }
                if !routes.isEmpty {
                    Section {
                        ForEach(routes) { route in
                            NavigationLink { SherlaneUsualRouteEditor(route: route, onSaved: { Task { await load() } }) } label: {
                                Label(route.name, systemImage: "repeat")
                            }
                        }
                    } header: {
                        Text("Usual routes")
                    }
                }
            }
        }
        .readableWidth()
        .inkList()
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 8) {
                Picker(L10n.t("Trips"), selection: $segment) {
                    Text("Upcoming").tag(TripsSegment.upcoming)
                    Text("Past").tag(TripsSegment.past)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("tripsSegment")
                TabSearchField(text: $query, prompt: "Search trips")
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Color.ground)
        }
        .overlay {
            if state != .content { stateView(state) }
        }
        .overlay(alignment: .bottomTrailing) {
            Menu {
                Button { app.showPlan = true } label: { Label(L10n.t("Plan a trip"), systemImage: "map") }
                Button { app.tab = .tickets } label: { Label(L10n.t("From tickets"), systemImage: "ticket") }
            } label: {
                FloatingAddLabel("Add")
            }
            .padding(.trailing, 20)
            .padding(.bottom, 16)
            .accessibilityIdentifier("addTrip")
        }
        .navigationTitle("Trips")
        .screenTrail("Trips")
        .toolbar(.hidden, for: .navigationBar)
        // Lost time is recorded when the past trips are opened (as the Past screen did).
        .onChange(of: segment) { _, now in if now == .past { trips.recordLostTime() } }
        .task { await load() }
    }

    // MARK: Rows

    /// The rows of the segment before the search: saved trips and, when signed in, the dated journeys.
    private func segmentRows(now: Date) -> [TripsRow] {
        let device = trips.trips.map {
            TripsRow(id: $0.id, title: $0.title, start: $0.startTime, end: $0.endTime, source: .device)
        }
        let account: [TripsRow] = journeys.compactMap { journey in
            guard let start = TripsRules.date(journey.startsAt) else { return nil }
            return TripsRow(id: Self.journeyKey(journey), title: journey.name, start: start,
                            end: TripsRules.date(journey.endsAt) ?? start, source: .account)
        }
        switch segment {
        case .upcoming: return TripsRules.upcoming(device + account, now: now)
        case .past: return TripsRules.past(device, now: now)
        }
    }

    private static func journeyKey(_ journey: SherlaneJourney) -> String { "journey-\(journey.id)" }

    /// The next trip, in its own section: its row as the list shows it, and the one ticket valid for it, when there is one.
    @ViewBuilder
    private func nextTripSection(_ row: TripsRow) -> some View {
        Section {
            entry(row, past: false)
            if row.source == .device, let trip = trips.trip(row.id),
               let ticket = TripsRules.singleTicket(passes.passes(forTrip: trip.id, at: trip.startTime)) {
                Button { app.deepLink = .ticket(ticket.id) } label: { Label(L10n.t("Show ticket"), systemImage: "ticket") }
                    .accessibilityIdentifier("nextShowTicket")
            }
        } header: {
            Text("Next trip")
        }
    }

    @ViewBuilder
    private func entry(_ row: TripsRow, past: Bool) -> some View {
        switch row.source {
        case .device:
            if let trip = trips.trip(row.id) {
                NavigationLink { SavedTripView(tripId: trip.id, detailsFirst: !past) } label: {
                    SavedTripRow(trip: trip).opacity(past ? 0.7 : 1)
                }
                .linkIndicatorHidden()
                .swipeActions(edge: .leading) {
                    if past {
                        Button { app.planAgain(trip) } label: { Label(L10n.t("Plan again"), systemImage: "arrow.clockwise") }
                            .tint(Color.inkAction)
                    }
                }
                .swipeActions {
                    Button(role: .destructive) { remove(trip.id) } label: { Label(L10n.t("Remove"), systemImage: "trash") }
                }
            }
        case .account:
            if let journey = journeys.first(where: { Self.journeyKey($0) == row.id }) {
                NavigationLink { accountDestination(journey, past: past) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: row.title).font(.body.weight(.semibold)).lineLimit(1)
                        Text(row.start, format: .dateTime.weekday().day().month().hour().minute())
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    /// A dated journey opens the device's saved trip it is (the same trip, by its id); only without one, its prices.
    @ViewBuilder
    private func accountDestination(_ journey: SherlaneJourney, past: Bool) -> some View {
        if let tripId = TripsRules.deviceTripId(clientId: journey.clientId, among: trips.trips.map(\.id)) {
            SavedTripView(tripId: tripId, detailsFirst: !past)
        } else {
            SherlaneTripPricesView(legs: journey.routeLegs ?? [])
        }
    }

    @ViewBuilder
    private func stateView(_ state: TripsListState) -> some View {
        switch state {
        case .loading:
            ProgressView()
        case .failed:
            EmptyState(title: L10n.t("Couldn't load your trips"), systemImage: "exclamationmark.triangle") {
                Button { Task { await load() } } label: { Label(L10n.t("Try again"), systemImage: "arrow.clockwise") }
                    .buttonStyle(.bordered)
            }
        case .empty:
            EmptyState(title: segment == .upcoming ? L10n.t("No trips yet") : L10n.t("No past trips"),
                       systemImage: "list.bullet.rectangle",
                       message: segment == .upcoming
                           ? L10n.t("Save a route to see it here, add it to your calendar and get a reminder when to leave.")
                           : nil)
        case .noMatch:
            EmptyState(title: L10n.t("No trips match"), systemImage: "magnifyingglass")
        case .content:
            EmptyView()
        }
    }

    private func remove(_ id: String) {
        LeaveReminder.cancel(id)
        Task { await LiveTripActivity.end(id) }
        trips.remove(id)
    }

    /// The account's dated journeys and usual routes, when signed in. Signed out, the list holds the device's trips only.
    private func load() async {
        guard SherlaneAuth.shared.isSignedIn else {
            journeys = []
            usualRoutes = []
            failed = false
            return
        }
        loading = true
        defer { loading = false }
        do {
            journeys = try await SherlaneJourneyService.list(usual: false).filter { !$0.isUsual }
            usualRoutes = try await SherlaneJourneyService.list(usual: true)
            failed = false
        } catch {
            failed = true
        }
    }
}

import SwiftUI

struct FavoritesView: View {
    @Environment(FavoritesStore.self) private var favorites
    @Environment(AppState.self) private var app
    @Environment(TripStore.self) private var trips

    /// Trips (UI rework, 10.12.2026): the trip being followed, saved trips to come, a row to past trips, then saved lines and
    /// connections. Saved stops and places are on Home now.
    var body: some View {
        List {
            ActiveTripSection()

            upcomingTrips

            // Usual routes (owner, 2026-12-09): checked while on screen; kept on this iPhone, synced when signed in.
            // Usual routes are managed in Settings → Travel (owner, 2026-12-10); Home shows them when they change.

            if !favorites.connections.isEmpty {
                Section("Connections") {
                    ForEach(favorites.connections) { c in
                        Button { app.route(c) } label: { SavedConnectionRow(connection: c) }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .leading) {
                                Button { app.route(c.reversed) } label: {
                                    Label("Way back", systemImage: "arrow.uturn.backward")
                                }.tint(Color.inkAction)
                            }
                            .contextMenu {
                                Button { app.route(c.reversed) } label: {
                                    Label("Way back", systemImage: "arrow.uturn.backward")
                                }
                            }
                    }
                    .onDelete { idx in favorites.removeConnections(idx.map { favorites.connections[$0].id }) }
                    .onMove { favorites.moveConnections(fromOffsets: $0, toOffset: $1) }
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
        }
        .readableWidth()
        .inkList()
        .navigationTitle("Trips")
        .screenTrail("Saved")
        .withSettingsButton()
    }

    /// Saved trips still to come (not the one being followed, which has its own card above); past ones on their own screen.
    @ViewBuilder
    private var upcomingTrips: some View {
        let upcoming = trips.upcoming().filter { $0.id != trips.activeTrip?.id }
        Section {
            ForEach(upcoming) { t in
                NavigationLink { SavedTripView(tripId: t.id, detailsFirst: true) } label: { SavedTripRow(trip: t) }
                    .linkIndicatorHidden()
            }
            .onDelete { idx in idx.map { upcoming[$0].id }.forEach { id in
                LeaveReminder.cancel(id); Task { await LiveTripActivity.end(id) }; trips.remove(id)
            } }
            if !trips.past().isEmpty || !trips.lostTime.isEmpty {
                NavigationLink { PastTripsView() } label: {
                    Label("Past trips", systemImage: "clock.arrow.circlepath")
                }
                .accessibilityIdentifier("pastTrips")
            }
        } header: {
            Text("Upcoming trips")
        } footer: {
            if upcoming.isEmpty {
                Text("Save a route to see it here, add it to your calendar and get a reminder when to leave.")
            }
        }
    }
}

/// Trips that are over, newest first, under the "Lost time" card (#321). Swipe right to plan the same route again next week.
struct PastTripsView: View {
    @Environment(AppState.self) private var app
    @Environment(TripStore.self) private var trips

    var body: some View {
        let past = Array(trips.past().prefix(50))
        List {
            // Lost time (#321) on top: what delays cost these trips.
            if !past.isEmpty || !trips.lostTime.isEmpty { LostTimeSection() }
            Section {
                ForEach(past) { t in
                    NavigationLink { SavedTripView(tripId: t.id) } label: { SavedTripRow(trip: t).opacity(0.7) }
                        .swipeActions(edge: .leading) {
                            Button { planAgain(t) } label: { Label("Plan again", systemImage: "arrow.clockwise") }
                                .tint(Color.inkAction)
                        }
                }
                .onDelete { idx in idx.map { past[$0].id }.forEach(trips.remove) }
            }
        }
        .readableWidth()
        .inkList()
        .overlay {
            if past.isEmpty && trips.lostTime.isEmpty {
                EmptyState(title: L10n.t("Past trips"), systemImage: "clock.arrow.circlepath")
            }
        }
        .onAppear { trips.recordLostTime() }
        .navigationTitle("Past trips")
        .screenTrail("Past trips")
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
        app.openPlanner()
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

/// A saved connection: from → to, and when the next one leaves (with its first line).
struct SavedConnectionRow: View {
    let connection: SavedConnection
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

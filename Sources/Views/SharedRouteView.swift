import SwiftUI

/// A route opened from a link: fetched again from Transitous (live times), not from this device.
/// If it is one of the saved trips, that trip opens. A link without a usable ID (from the publit.eu planner, or
/// an old one) is found again by searching the same places at the shared time; only if that fails too can the
/// same places be searched again by hand.
struct SharedRouteView: View {
    let route: SharedRoute
    @Environment(TripStore.self) private var trips
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var itinerary: Itinerary?
    @State private var failed = false

    var body: some View {
        Group {
            if let saved = savedTrip {
                SavedTripView(tripId: saved.id)
            } else if let itinerary {
                ItineraryDetailView(itinerary: itinerary, fromName: route.fromName, toName: route.toName,
                                    statusAt: status(itinerary))
                    .navigationTitle(route.toName)
            } else if failed {
                ContentUnavailableView {
                    Label(L10n.t("This route could not be loaded."), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                } description: {
                    Text(verbatim: "\(route.fromName) → \(route.toName)\n")
                        + Text("It may be too old or no longer in the timetable. You can search for it again.")
                } actions: {
                    Button(L10n.t("Search this route")) { app.searchAgain(route) }
                        .buttonStyle(.ink)
                        .accessibilityIdentifier("searchSharedRoute")
                }
            } else {
                LogoLoader().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .screenTrail("Shared route")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(scenePhase)") {
            guard scenePhase == .active, savedTrip == nil else { return }
            var searched = false
            while !Task.isCancelled {
                do {
                    let fresh: Itinerary
                    if let built = itinerary, built.builtFrom != nil {
                        fresh = try await TripRefreshCoordinator.shared.refresh(route: built)
                    } else if itinerary == nil, let parts = route.parts {
                        // Built leg by leg on the sender's iPhone: put together again from its parts.
                        fresh = try await TripRefreshCoordinator.shared.load(parts: parts)
                    } else if let id = itinerary?.id ?? route.itineraryId, !id.isEmpty {
                        fresh = try await TransitousClient.shared.refresh(itineraryId: id)
                    } else {
                        searched = true
                        fresh = try await Self.search(route)
                    }
                    guard !Task.isCancelled else { return }
                    // Walks keep their path when the refresh comes without it (see `TripStore.keepingSteps`).
                    itinerary = itinerary.map { TripStore.keepingSteps(of: $0, in: fresh) } ?? fresh
                } catch is CancellationError { return } catch {
                    if itinerary == nil {
                        // The ID no longer works (new timetable): the same connection by searching once.
                        guard !searched, let found = try? await Self.search(route), !Task.isCancelled else {
                            if !Task.isCancelled { failed = true }
                            return
                        }
                        searched = true
                        itinerary = found
                    }
                }
                guard let it = itinerary, it.endTime > .now, savedTrip == nil else { return }
                try? await Task.sleep(for: Energy.duration(90))
            }
        }
    }

    /// The shared connection found by a search from the same places, shortly before the shared time.
    private static func search(_ route: SharedRoute) async throws -> Itinerary {
        let res = try await TransitousClient.shared.plan(from: route.from, to: route.to,
                                                         time: route.departure.addingTimeInterval(-300), arriveBy: false)
        guard let found = route.match(in: res.itineraries) else { throw URLError(.resourceUnavailable) }
        return found
    }

    /// Live status line ("Leave in 6 min", "On time") while the route is not over.
    private func status(_ it: Itinerary) -> ((Date) -> TripStatus)? {
        guard it.endTime > .now else { return nil }
        return { TripStatus.at($0, it) }
    }

    /// The same route among the saved trips: by ID, by vehicles and times once fetched,
    /// or by places and departure (a calendar entry whose ID is too old).
    private var savedTrip: SavedTrip? {
        if let id = route.itineraryId, !id.isEmpty, let t = trips.trips.first(where: { $0.itinerary.id == id }) { return t }
        if let itinerary, let t = trips.saved(itinerary) { return t }
        return trips.trips.first {
            $0.fromName == route.fromName && $0.toName == route.toName
                && abs(($0.itinerary.legs.first?.scheduledStartTime ?? $0.startTime).timeIntervalSince(route.departure)) < 60
        }
    }
}

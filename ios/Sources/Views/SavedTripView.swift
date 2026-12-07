import SwiftUI

/// A saved trip with its live status. Opened from Plan, from the calendar entry and from the Live Activity.
struct SavedTripView: View {
    let tripId: String
    /// From the Saved list: a trip already running opens on its route details (the live bar and
    /// "Start" lead to the guide); started here, the screen still turns into the guide.
    var detailsFirst = false
    @State private var runningWhenOpened: Bool?
    @Environment(TripStore.self) private var trips
    @Environment(\.scenePhase) private var scenePhase
    @State private var isVisible = false
    @State private var showMap = false
    @State private var makingUsual = false
    @State private var errorMessage: String?
    @Environment(\.liveBarInset) private var liveInset

    var body: some View {
        if let trip = trips.trip(tripId) {
            Group {
                // Started by hand: the trip screen becomes the step-by-step guide until it is ended.
                if showsGuide {
                    LiveTripView(trip: trip)
                } else {
                    ItineraryDetailView(itinerary: trip.itinerary, fromName: trip.fromName, toName: trip.toName,
                                        statusAt: { TripStatus.at($0, trip.itinerary) }, refreshedAt: trip.refreshedAt)
                    .navigationTitle(trip.toName)
                    .screenTrail("Saved trip")
                }
            }
            .environment(\.liveBarInset, errorMessage == nil ? liveInset : 0)
            // On the live trip the panel covers the bottom: the note sits at the top there.
            .safeAreaInset(edge: .top, spacing: 0) {
                // The guide says it itself, in its line over the stage card (`LiveFreshnessLine`).
                if let errorMessage, trips.activeTrip?.id == tripId, !showsGuide {
                    Text(errorMessage).font(.footnote).padding(8)
                        .matteSurface(in: RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal, 12).padding(.top, 4)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let errorMessage, trips.activeTrip?.id != tripId {
                    Text(errorMessage).font(.footnote).padding(8)
                        .matteSurface(in: RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal, 12).padding(.bottom, 8)
                }
            }
            .onAppear {
                isVisible = true
                if runningWhenOpened == nil { runningWhenOpened = trips.activeTrip?.id == tripId }
            }
            .onDisappear { isVisible = false }
            .toolbar {
                // "See on map" draws the saved route as saved, through the map page's `#gttrip=` fragment (no re-planning).
                ToolbarItem(placement: .secondaryAction) {
                    Button(L10n.t("See on map")) { showMap = true }
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button(L10n.t("Make this a usual route")) { makingUsual = true }
                }
            }
            .fullScreenCover(isPresented: $showMap) {
                OurMapScreen(savedTripFragment: SherlaneTripFragment.build(trip.itinerary.legs.map { SherlaneLeg($0) }))
            }
            .sheet(isPresented: $makingUsual) {
                NavigationStack { SherlaneUsualCreateView(trip: trip) }
            }
            .task(id: "\(tripId)|\(scenePhase)|\(isVisible)|\(showsGuide)") {
                // The guide loads the live times itself, every 30 s (`LiveTripRefresher`).
                if showsGuide { errorMessage = nil }
                guard isVisible, scenePhase == .active, !showsGuide else { return }
                // Live status: refresh now and every minute until the trip is over.
                while !Task.isCancelled {
                    guard let t = trips.trip(tripId), t.endTime.addingTimeInterval(15 * 60) > .now else { break }
                    await refresh(t)
                    try? await Task.sleep(for: Energy.duration(60))
                }
            }
        } else {
            EmptyState(title: L10n.t("Trip not found"), systemImage: "bookmark.slash",
                       message: L10n.t("It was removed from this device."))
        }
    }

    private var showsGuide: Bool {
        trips.activeTrip?.id == tripId && !(detailsFirst && runningWhenOpened != false)
    }

    private func refresh(_ t: SavedTrip) async {
        errorMessage = await Self.refresh(t, in: trips) ? nil : L10n.t("Live status unavailable. Showing saved times.")
    }

    /// New live times for a saved trip, also for its Live Activity and leave reminder (trip screen and
    /// live bar). False only for a real failure; a cancelled refresh counts as fine.
    @discardableResult
    static func refresh(_ t: SavedTrip, in trips: TripStore) async -> Bool {
        do {
            let fresh = try await TripRefreshCoordinator.shared.refresh(route: t.itinerary)
            try Task.checkCancellation()
            // Switched to another connection meanwhile: the answer is for the old route.
            guard trips.update(t.id, with: fresh, replacing: t.itinerary) else { return true }
            if let updated = trips.trip(t.id) {
                await LiveTripActivity.update(updated)
                await LeaveReminder.follow(t, to: updated)
                await GetOffReminder.follow(from: t.itinerary, to: updated.itinerary)
                if trips.activeTripId == t.id || LiveTripActivity.isRunning(t.id) {
                    await TripChangeAlert.follow(t.id, from: t.itinerary, to: updated.itinerary)
                }
            }
            return true
        } catch {
            return error is CancellationError || (error as? URLError)?.code == .cancelled
        }
    }
}

/// One saved trip in a list, in the look of a route in Plan: where to and when, times and length,
/// then the same coloured bar of its lines (no squeezed badges that wrapped mid-name).
struct SavedTripRow: View {
    @AppStorage("routeTimelines") private var showTimeline = true
    let trip: SavedTrip

    var body: some View {
        let it = trip.itinerary
        let tz = it.legs.first?.from.tz
        let leave = ItineraryRow.leave(it, now: Ticker.minute.now)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(trip.toName).font(.headline).lineLimit(1)
                Spacer(minLength: 8)
                if let leave {
                    Text(verbatim: leave).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink).lineLimit(1)
                } else {
                    Text(trip.startTime.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Fmt.time(trip.startTime, tz: tz)) – \(Fmt.time(trip.endTime, tz: it.legs.last?.to.tz))")
                    .font(.subheadline.weight(.semibold).monospacedDigit()).lineLimit(1)
                Spacer(minLength: 8)
                Text(verbatim: Fmt.duration(seconds: it.duration))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
            }
            // Its lines as in Plan's route cards (chips and time strip; Dec 2026: the old proportional
            // bar here looked like an earlier version of the app).
            if it.legs.contains(where: \.isTransit) {
                RouteStrip(itinerary: it, showsTime: showTimeline)
            } else {
                TimelineBar(itinerary: it, windowStart: it.startTime, windowEnd: it.endTime)
                    .frame(height: 24)
            }
            Text(verbatim: [L10n.f("from %@", trip.fromName), Fmt.changes(it.transfers)].joined(separator: " · "))
                .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

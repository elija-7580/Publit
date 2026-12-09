// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// The card for a detected ride (#239): "On the U3 to Fürstenried West?" with the likely rides, then
/// where you get off, then the Live Trip starts like any other (get-off alert, Live Activity).
struct DetectedRideView: View {
    let suggestion: AutoRideDetector.Suggestion
    @Environment(TripStore.self) private var trips
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: RideDetection.Match?
    @State private var leg: Leg?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                if let chosen {
                    exitSection(chosen)
                } else {
                    ridesSection
                }
            }
            .navigationTitle(L10n.t("Riding now?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("Not now")) {
                        AutoRideDetector.shared.dismiss()
                        dismiss()
                    }
                    .accessibilityIdentifier("detectedRideNotNow")
                }
            }
        }
        .screenTrail("DetectedRide")
    }

    private var ridesSection: some View {
        Section {
            ForEach(suggestion.matches, id: \.candidate.tripId) { m in
                Button { Task { await choose(m) } } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(RideDetection.question(m.candidate)).font(.headline)
                        Text(L10n.f("From %@ at %@", m.candidate.stopName, Fmt.time(m.candidate.departure, tz: nil)))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("detectedRide")
            }
        } footer: {
            Text(L10n.t("Publit noticed you are in a vehicle and looked at the departures where you set off. Worked out on your iPhone. Turn it off in Settings → Travel preferences."))
        }
    }

    @ViewBuilder
    private func exitSection(_ m: RideDetection.Match) -> some View {
        if let leg {
            let stops = leg.allStops
            let board = min(m.boardIndex, max(stops.count - 2, 0))
            Section(L10n.t("Where do you get off?")) {
                ForEach(Array(stops.indices.dropFirst(board + 1)), id: \.self) { i in
                    Button { Task { await start(leg, from: board, to: i) } } label: {
                        HStack {
                            Text(verbatim: stops[i].name)
                            Spacer()
                            if let t = stops[i].arrival ?? stops[i].departure {
                                Text(verbatim: Fmt.time(t, tz: stops[i].tz)).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        } else if failed {
            Text(L10n.t("Could not load this ride. Check your connection."))
        } else {
            LogoLoader()
        }
    }

    private func choose(_ m: RideDetection.Match) async {
        chosen = m
        if let known = AutoRideDetector.shared.tripLegs[m.candidate.tripId] { leg = known; return }
        do {
            leg = try await TransitousClient.shared.trip(id: m.candidate.tripId).legs.first(where: \.isTransit)
                .map { TripLive.merge($0, opened: nil) }
            failed = leg == nil
        } catch {
            failed = true
        }
    }

    private func start(_ trip: Leg, from: Int, to: Int) async {
        guard let tripId = trip.tripId, let ride = OnBoardPlan.ride(trip, from: from, to: to) else { return }
        let itinerary = Itinerary(id: OnBoardPlan.rideId(tripId: tripId, from: from, to: to), duration: ride.duration,
                                  startTime: ride.startTime, endTime: ride.endTime, transfers: 0, legs: [ride])
        let saved = trips.ensureSaved(itinerary, from: ride.from.name, to: ride.to.name)
        AutoRideDetector.shared.dismiss()
        dismiss()
        app.open(saved.deepLink)
        await TripSession.start(saved, in: trips, hasTicket: false)
    }
}

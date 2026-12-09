// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// On the live trip: "Wrong vehicle?" (#235) or "Missed your stop?" (#236), from `RideWatch`.
/// Other routes from where you are, and either "I'm on this vehicle" or "Plan from this vehicle".
struct RideCheckRow: View {
    let trip: SavedTrip
    let notice: RideWatch.Notice
    let here: LatLon?

    @State private var onBoard: OnBoardRide?
    @State private var loading = false
    @State private var failed = false

    private struct OnBoardRide: Identifiable {
        let leg: Leg
        var id: String { leg.tripId ?? leg.lineName }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(notice.title)
                .font(.headline)
                .foregroundStyle(Color.ink)
            AlternativeRow(trip: trip, from: here, message: notice.message)
            if notice.verdict.isMismatch {
                Button {
                    RideWatch.shared.confirm(trip.id)
                } label: {
                    Label("I'm on this vehicle", systemImage: "checkmark.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.soft)
                .accessibilityIdentifier("rideCheckConfirm")
            } else {
                Button {
                    Task { await planFromVehicle() }
                } label: {
                    HStack {
                        Label("Plan from this vehicle", systemImage: "tram.fill")
                        if loading { Spacer(); ProgressView() }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.soft)
                .disabled(loading)
                .accessibilityIdentifier("rideCheckPlanFromVehicle")
                if failed {
                    Text("The vehicle's trip could not be loaded.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button("Dismiss") { RideWatch.shared.dismiss(trip.id) }
                    .font(.footnote)
                    .accessibilityIdentifier("rideCheckDismiss")
            }
        }
        .sheet(item: $onBoard) { ride in
            OnBoardPlanView(trip: ride.leg, lineName: notice.lineName, preset: destination)
        }
    }

    /// The trip's destination, so the plan from the vehicle starts searching at once.
    private var destination: SavedPlace? {
        guard let end = trip.itinerary.legs.last?.to else { return nil }
        return SavedPlace(id: "ridecheck|\(trip.id)", name: trip.toName, subtitle: nil, lat: end.lat, lon: end.lon,
                          stopId: end.stopId)
    }

    private func planFromVehicle() async {
        if let leg = RideWatch.shared.vehicle(notice.rideKey) {
            onBoard = OnBoardRide(leg: leg)
            return
        }
        guard let tripId = trip.itinerary.legs[safe: notice.legIndex]?.tripId else {
            failed = true
            return
        }
        loading = true
        defer { loading = false }
        do {
            // Late without live times from Transitous (Austria): the extra sources' delay.
            let fetched = try await TransitousClient.shared.trip(id: tripId)
            let fresh = await TripLive.withExtraSources(fetched)
            guard let leg = fresh.legs.first(where: \.isTransit) else {
                failed = true
                return
            }
            failed = false
            onBoard = OnBoardRide(leg: leg)
        } catch {
            failed = true
        }
    }
}

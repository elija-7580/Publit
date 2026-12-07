// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// One departure from a stop, opened from the complication or a departure board (#222): the vehicle's whole
/// trip (`WatchVehicleTripView`), with the stop it leaves from in bold. The trip is loaded first.
struct WatchDepartureTripView: View {
    let departure: DepartureRef

    @State private var leg: Leg?
    @State private var failed = false

    var body: some View {
        Group {
            if let leg {
                WatchVehicleTripView(leg: leg)
            } else if failed {
                VStack(spacing: 8) {
                    WatchMessage(symbol: "tram", text: "Trip not found")
                    Button("Try again") { Task { await load() } }
                }
            } else {
                ProgressView()
            }
        }
        .task { await load() }
    }

    private func load() async {
        failed = false
        do {
            let trip = try await TransitousClient.shared.trip(id: departure.tripId)
            guard let ride = trip.legs.first(where: \.isTransit) else { failed = true; return }
            leg = Self.ride(ride, from: departure)
        } catch {
            if !(error is CancellationError) { failed = true }
        }
    }

    /// The vehicle's trip from the departure's stop to its last stop; the whole trip when the stop is not on it.
    static func ride(_ trip: Leg, from departure: DepartureRef) -> Leg {
        let stops = trip.allStops
        guard let board = DepartureRef.boardingIndex(stops: stops, stopId: departure.stopId, name: departure.stopName,
                                                     time: departure.time),
              let ride = OnBoardPlan.ride(trip, from: board, to: stops.count - 1) else { return trip }
        return ride
    }
}

extension DepartureRef {
    /// A departure on a board.
    init(_ stopTime: StopTime) {
        self.init(tripId: stopTime.tripId, stopId: stopTime.place.stopId, stopName: stopTime.place.name,
                  lat: stopTime.place.lat, lon: stopTime.place.lon, time: stopTime.departureTime)
    }
}

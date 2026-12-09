// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// "I'm already on board" from Nearby: the vehicles around you, nearest first. Tap yours and you are
/// straight at "Where to?" of "Plan from this vehicle", without finding its stop and departure first
/// (beta tester feedback, 02.12.2026; the vehicle list is the live map's, idea of the whole: BudapestGO).
struct AboardView: View {
    @Environment(LocationManager.self) private var location
    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [Aboard.Candidate] = []
    @State private var loaded = false
    @State private var errorMessage: String?
    @State private var opening: String?
    @State private var chosen: Chosen?

    struct Chosen: Identifiable {
        let leg: Leg
        let lineName: String
        var id: String { leg.tripId ?? lineName }
    }

    var body: some View {
        if let chosen {
            OnBoardPlanView(trip: chosen.leg, lineName: chosen.lineName)
        } else {
            NavigationStack {
                List {
                    Section {
                        if location.coordinate == nil {
                            Label("Waiting for your location…", systemImage: "location")
                                .foregroundStyle(.secondary)
                        } else if !loaded {
                            LogoLoader()
                        } else if candidates.isEmpty, errorMessage == nil {
                            Text("No vehicles near you right now.").foregroundStyle(.secondary)
                        }
                        if let errorMessage {
                            Text(errorMessage).foregroundStyle(.secondary)
                        }
                        ForEach(candidates) { c in
                            Button { Task { await open(c) } } label: { row(c) }
                                .buttonStyle(.plain)
                                .disabled(opening != nil)
                                .accessibilityIdentifier("aboardVehicle")
                        }
                    } footer: {
                        Text("Pick the one you are sitting in. Positions are estimated, so yours may not be the nearest.")
                    }
                }
                .inkList()
                .navigationTitle("I'm already on board")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                }
                .task(id: location.coordinate == nil) { await load() }
                .refreshable { await load() }
                .screenTrail("Aboard")
            }
        }
    }

    private func row(_ c: Aboard.Candidate) -> some View {
        HStack(spacing: 10) {
            LineBadge(c.vehicle)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: L10n.f("Next stop: %@", c.vehicle.nextStop))
                    .font(.subheadline.weight(.semibold))
                Text(verbatim: L10n.f("%@ away", Fmt.distance(meters: c.meters)))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if opening == c.id { ProgressView() }
            else if c.vehicle.delayMinutes >= 1 {
                Text(L10n.f("%lld min late", c.vehicle.delayMinutes)).font(.caption.weight(.semibold)).foregroundStyle(Color.delay)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        guard let here = location.coordinate else { return }
        do {
            candidates = try await Aboard.load(here: here)
            errorMessage = nil
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            errorMessage = error.localizedDescription
        }
        loaded = true
    }

    private func open(_ c: Aboard.Candidate) async {
        opening = c.id
        defer { opening = nil }
        do {
            // A live vehicle's ride is opened by its feed and vehicle ids (`vehicleTripId`), never by the track's own id.
            guard let rideId = c.vehicle.rideId else {
                errorMessage = L10n.t("This vehicle's trip is not available right now.")
                return
            }
            // Without live times from the map: the extra sources' delay (switched off with them, `LiveOverlay.enabled`).
            let fetched = try await TransitousClient.shared.trip(id: rideId)
            let trip = await TripLive.withExtraSources(fetched)
            guard let leg = trip.legs.first(where: \.isTransit),
                  OnBoardPlan.position(stops: leg.allStops, now: .now) != nil else {
                errorMessage = L10n.t("This ride has ended.")
                return
            }
            chosen = Chosen(leg: leg, lineName: c.vehicle.lineName)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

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
    /// The live vehicles could not be read: a failure, not an empty answer.
    @State private var loadFailed = false
    /// Why a chosen vehicle's ride could not be opened.
    @State private var openMessage: String?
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
                        } else if loadFailed {
                            HStack(spacing: 8) {
                                Text("Couldn't load live vehicles").foregroundStyle(.secondary)
                                Spacer(minLength: 4)
                                Button(L10n.t("Try again")) { Task { await load() } }
                                    .buttonStyle(.borderless)
                                    .accessibilityIdentifier("aboardRetry")
                            }
                        } else if candidates.isEmpty {
                            Text("No live vehicles here right now").foregroundStyle(.secondary)
                        }
                        if let openMessage {
                            Text(openMessage).foregroundStyle(.secondary)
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
            loadFailed = false
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            candidates = []
            loadFailed = true
        }
        loaded = true
    }

    private func open(_ c: Aboard.Candidate) async {
        opening = c.id
        defer { opening = nil }
        do {
            // A live vehicle's ride is opened by its feed and vehicle ids (`vehicleTripId`), never by the track's own id.
            guard let rideId = c.vehicle.rideId else {
                openMessage = L10n.t("The map did not say which vehicle this is, so its ride cannot be opened.")
                return
            }
            guard let leg = try await TransitousClient.shared.trip(id: rideId).legs.first(where: \.isTransit),
                  OnBoardPlan.position(stops: leg.allStops, now: .now) != nil else {
                openMessage = L10n.t("This ride has ended.")
                return
            }
            openMessage = nil
            chosen = Chosen(leg: leg, lineName: c.vehicle.lineName)
        } catch {
            openMessage = ApiMessages.text(for: error)
        }
    }
}

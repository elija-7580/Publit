// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// "I'm already on board" from Nearby: the runs passing where you are, likeliest first (`Aboard`). Tap yours and you are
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
                                .buttonStyle(.pressable)
                                .disabled(opening != nil)
                                .accessibilityIdentifier("aboardVehicle")
                        }
                    } footer: {
                        Text("Pick the one you are sitting in: the lines passing where you are, the likeliest first.")
                    }
                }
                .inkList()
                .navigationTitle("I'm already on board")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                }
                // GPS as precise as it gets while this is open: the runs are told apart by where on
                // the tracks you are.
                .task(id: location.hasFix) {
                    location.setPrecise(true)
                    await load()
                }
                .onDisappear { location.setPrecise(false) }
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
                Text(verbatim: L10n.f("Here at %@ by the timetable", Fmt.time(c.scheduledHere)))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if opening == c.id { ProgressView() }
            else if c.vehicle.delayMinutes >= 1 {
                Text(L10n.f("%lld min late", c.vehicle.delayMinutes)).font(.footnote.weight(.semibold)).foregroundStyle(Color.delay)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        // A fix from a few minutes ago is kilometres back in a train (the system's last one can be
        // five minutes old): wait for a fresh one.
        guard let here = await location.freshCoordinate(maxAge: 20, wait: 8) else { return }
        do {
            candidates = try await Aboard.load(here: here, accuracy: location.accuracy, course: course)
            errorMessage = nil
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            errorMessage = error.localizedDescription
        }
        loaded = true
    }

    /// Your direction of travel, when the phone is moving and knows it well: leaves out the other direction.
    private var course: Double? {
        guard let l = location.location, l.speed >= 3, l.course >= 0, l.courseAccuracy >= 0, l.courseAccuracy <= 45 else { return nil }
        return l.course
    }

    private func open(_ c: Aboard.Candidate) async {
        opening = c.id
        defer { opening = nil }
        do {
            // Late without live times from Transitous (Austria): the extra sources' delay, so the ride
            // counts from where the vehicle really is.
            // Late with no source knowing it: you sitting in it says how late it is.
            if let k = Aboard.estimated(c) { LiveTripMemory.shared.note(k, tripId: c.id) }
            let fetched = try await TransitousClient.shared.trip(id: c.vehicle.id)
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

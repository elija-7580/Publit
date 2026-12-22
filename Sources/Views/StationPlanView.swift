// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI
import MapKit

/// Station plan (#443): platforms, entrances, lifts, escalators and stairs from OpenStreetMap, one floor at a
/// time, and the way from one platform to another (step-free: lifts only). Opened from a station's board.
struct StationPlanView: View {
    let name: String
    let coordinate: LatLon

    @AppStorage(StationExits.enabledKey) private var osmLookups = true
    @AppStorage("stationPlanStepFree") private var stepFree = false
    @State private var plan: StationPlan?
    @State private var failed = false
    @State private var level: Double?
    @State private var fromId: String?
    @State private var toId: String?
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        List {
            if !osmLookups {
                EmptyState(title: L10n.t("Station plan is off"), systemImage: "building.columns",
                           message: L10n.t("Station plans come from OpenStreetMap. Turn on “Exit numbers from OpenStreetMap” in Settings to load them.")) {
                    Button(L10n.t("Turn on")) { osmLookups = true }.buttonStyle(.ink)
                }
            } else if let plan, !plan.isEmpty {
                content(plan)
            } else if plan != nil || failed {
                EmptyState(title: failed ? L10n.t("Couldn't load the station plan") : L10n.t("No station plan yet"),
                           systemImage: "building.columns",
                           message: failed ? L10n.t("OpenStreetMap's servers did not answer. Try again in a minute.")
                                           : L10n.t("Nobody has mapped this station's platforms, lifts and stairs in OpenStreetMap yet.")) {
                    if failed { Button(L10n.t("Try again")) { Task { await load() } }.buttonStyle(.ink) }
                }
            } else {
                LogoLoader().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            }
            Section {
                Link(destination: OSMEdit.url(at: coordinate)) {
                    Label(L10n.t("Edit in OpenStreetMap"), systemImage: "pencil").font(.subheadline.weight(.semibold))
                }
            } footer: {
                Text(L10n.t("Map data © OpenStreetMap contributors. Ways are straight lines through the nearest lift, escalator or stair, not a route through the corridors."))
            }
        }
        .readableWidth()
        .navigationTitle(L10n.t("Station plan"))
        .navigationBarTitleDisplayMode(.inline)
        .screenTrail("Station plan")
        .task(id: osmLookups) { if osmLookups { await load() } }
        .accessibilityIdentifier("stationPlan")
    }

    @ViewBuilder
    private func content(_ plan: StationPlan) -> some View {
        let shown = plan.items(on: level)
        Section {
            Map(position: $camera) {
                ForEach(shown) { item in
                    Annotation("", coordinate: item.coordinate.clCoordinate, anchor: .center) {
                        PlanPin(item: item, highlighted: highlighted(plan).contains(item.id))
                    }
                }
            }
            .publitMapStyle()
            .frame(height: 300)
            .listRowInsets(EdgeInsets())
            .accessibilityHidden(true)
            .onAppear { camera = framing(plan.items) }
            if plan.levels.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Button(L10n.t("All floors")) { level = nil }
                            .buttonStyle(.chip(selected: level == nil))
                            .accessibilityAddTraits(level == nil ? AccessibilityTraits.isSelected : [])
                        ForEach(plan.levels, id: \.self) { l in
                            Button(L10n.f("Floor %@", StationLevels.name(l))) { level = level == l ? nil : l }
                                .buttonStyle(.chip(selected: level == l))
                                .accessibilityAddTraits(level == l ? AccessibilityTraits.isSelected : [])
                        }
                    }
                }
                .accessibilityIdentifier("stationPlanFloors")
            }
            Text(verbatim: summary(plan)).font(.footnote).foregroundStyle(.secondary)
        }
        let platforms = plan.platforms
        if platforms.count > 1 {
            Section {
                Picker(L10n.t("From"), selection: $fromId) {
                    ForEach(platforms) { Text(verbatim: title($0)).tag(Optional($0.id)) }
                }
                Picker(L10n.t("To"), selection: $toId) {
                    ForEach(platforms) { Text(verbatim: title($0)).tag(Optional($0.id)) }
                }
                Toggle(isOn: $stepFree) { Label(L10n.t("Step-free (lifts only)"), systemImage: "figure.roll") }
                if let a = platforms.first(where: { $0.id == fromId }), let b = platforms.first(where: { $0.id == toId }), a != b {
                    WayRow(way: plan.way(from: a, to: b, stepFree: stepFree))
                }
            } header: {
                Text(L10n.t("Between platforms"))
            }
            .onAppear {
                if fromId == nil { fromId = platforms.first?.id }
                if toId == nil { toId = platforms.dropFirst().first?.id }
            }
        }
    }

    private func highlighted(_ plan: StationPlan) -> Set<String> {
        let ps = plan.platforms
        guard let a = ps.first(where: { $0.id == fromId }), let b = ps.first(where: { $0.id == toId }), a != b else { return [] }
        var ids: Set<String> = [a.id, b.id]
        if let via = plan.way(from: a, to: b, stepFree: stepFree).via { ids.insert(via.id) }
        return ids
    }

    private func title(_ p: StationPlanItem) -> String {
        let base = p.label.map { L10n.f("Platform %@", $0) } ?? L10n.t("Platform")
        guard let l = p.levels.first else { return base }
        return base + " · " + L10n.f("Floor %@", StationLevels.name(l))
    }

    private func summary(_ plan: StationPlan) -> String {
        [L10n.f("Platforms: %lld", plan.count(.platform)), L10n.f("Lifts: %lld", plan.count(.elevator)),
         L10n.f("Escalators: %lld", plan.count(.escalator)), L10n.f("Entrances: %lld", plan.count(.entrance))]
            .joined(separator: " · ")
    }

    private func framing(_ items: [StationPlanItem]) -> MapCameraPosition {
        let far = items.map { coordinate.distance(to: $0.coordinate) }.max() ?? 150
        let r = min(max(120, far * 1.2), StationPlans.radius * 1.2)
        return .region(MKCoordinateRegion(center: coordinate.clCoordinate, latitudinalMeters: r * 2, longitudinalMeters: r * 2))
    }

    private func load() async {
        failed = false
        do { plan = try await StationPlans.shared.plan(near: coordinate) } catch { failed = plan == nil }
    }
}

/// "About 3 min (210 m) · lift from floor 0 to -2".
private struct WayRow: View {
    let way: StationPlanWay

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(L10n.f("About %lld min (%@)", way.minutes, Fmt.distance(meters: way.meters)), systemImage: "figure.walk")
                .font(.subheadline.weight(.semibold))
            if let via = way.via, let a = way.fromLevel, let b = way.toLevel {
                Text(verbatim: L10n.f(Self.viaText(via.kind), StationLevels.name(a), StationLevels.name(b)))
                    .font(.subheadline)
            } else if way.missingConnection {
                Text(L10n.t("No lift between these floors is mapped. Ask staff or check the signs."))
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text(L10n.t("Same floor.")).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("stationPlanWay")
    }

    static func viaText(_ kind: StationPlanItem.Kind) -> String {
        switch kind {
        case .elevator: "Lift from floor %@ to %@"
        case .escalator: "Escalator from floor %@ to %@"
        default: "Stairs from floor %@ to %@"
        }
    }
}

/// A thing on the plan: platforms as dark keys with their tracks, the rest as small symbols.
private struct PlanPin: View {
    let item: StationPlanItem
    let highlighted: Bool

    var body: some View {
        Group {
            if item.kind == .platform {
                Text(verbatim: item.label ?? "·")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.onInk)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Color.ink, in: Capsule())
            } else {
                Image(systemName: symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.onInk)
                    .frame(width: 22, height: 22)
                    .background(Color.ink.opacity(0.85), in: Circle())
            }
        }
        .overlay {
            if highlighted { Capsule().strokeBorder(Color.yellow, lineWidth: 3).padding(-3) }
        }
        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
    }

    private var symbol: String {
        switch item.kind {
        case .elevator: "arrow.up.arrow.down"
        case .escalator: "arrow.up.right"
        case .stairs: "stairs"
        case .entrance: "door.left.hand.open"
        case .platform: "tram"
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Plan form: "Anywhere within N km" of the start or the destination (#223), a soft capsule row like
/// "Route options" (or a tile in the options row) that opens a small sheet with the radii for each end.
struct AreaRadiusButton: View {
    @Bindable var plan: PlanModel
    /// A tile (`PlanOptionTile`).
    var tile = false
    /// A chip in the Plan form's options row (`PlanOptionsRow`): the radius itself when set.
    var chip = false

    private static func title(_ km: Int?) -> String {
        km.map { L10n.f("Within %lld km", $0) } ?? L10n.t("Exact place")
    }

    private var summary: String {
        switch (plan.fromRadiusKm, plan.toRadiusKm) {
        case (nil, nil): return L10n.t("Exact place")
        case (let f?, nil): return L10n.f("Start: %lld km", f)
        case (nil, let t?): return L10n.f("Destination: %lld km", t)
        case (let f?, let t?): return L10n.f("Start: %lld km", f) + " · " + L10n.f("Destination: %lld km", t)
        }
    }

    @State private var choosing = false

    var body: some View {
        // A key and a small sheet instead of a menu with two sub-menus: in the options row the menu did not
        // open reliably, and its sub-menus were easy to miss (feedback on build 118: "Anywhere nearby does
        // not work").
        Button { choosing = true } label: {
            if chip {
                PlanOptionChip(symbol: plan.isAreaSearch ? "scope" : "circle.dashed",
                               title: plan.isAreaSearch ? summary : L10n.t("Anywhere nearby"), active: plan.isAreaSearch)
            } else if tile {
                PlanOptionTile(symbol: plan.isAreaSearch ? "scope" : "circle.dashed", title: L10n.t("Anywhere nearby"),
                               value: summary, active: plan.isAreaSearch)
            } else {
            HStack(spacing: 8) {
                Image(systemName: plan.isAreaSearch ? "scope" : "circle.dashed")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(plan.isAreaSearch ? Color.ink : Color.secondary)
                    .accessibilityHidden(true)
                Text("Anywhere nearby").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(verbatim: summary)
                    .font(.subheadline).foregroundStyle(plan.isAreaSearch ? Color.ink : Color.secondary)
                    .lineLimit(1)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(Color.inkFill, in: Capsule())
            .contentShape(Capsule())
            }
        }
        .sheet(isPresented: $choosing) {
            AreaRadiusSheet(plan: plan, title: Self.title)
                .presentationDetents([.medium, .large])
        }
        .accessibilityValue(Text(verbatim: summary))
        .accessibilityIdentifier("areaRadius")
    }
}

/// Choose how far from the destination (and the start) a stop may be: "Exact place" or 1 to 10 km.
/// Each choice is applied at once; with routes on screen the search runs again by itself.
struct AreaRadiusSheet: View {
    @Bindable var plan: PlanModel
    let title: (Int?) -> String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                section(L10n.t("Destination"), selection: $plan.toRadiusKm, id: "areaRadiusDestination")
                    .disabled(plan.to == nil)
                section(L10n.t("Start"), selection: $plan.fromRadiusKm, id: "areaRadiusStart")
            }
            .navigationTitle(Text("Anywhere nearby"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("areaRadiusDone")
                }
            }
        }
    }

    private func section(_ header: String, selection: Binding<Int?>, id: String) -> some View {
        Section {
            ForEach([Int?.none] + AreaPlan.radiusChoices.map { Int?.some($0) }, id: \.self) { km in
                Button {
                    selection.wrappedValue = km
                } label: {
                    HStack {
                        Text(verbatim: title(km)).foregroundStyle(.primary)
                        Spacer()
                        if selection.wrappedValue == km {
                            Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Color.ink)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityAddTraits(selection.wrappedValue == km ? .isSelected : [])
                .accessibilityIdentifier("\(id)-\(km ?? 0)")
            }
        } header: {
            Text(verbatim: header)
        }
    }
}

/// Under a route of an area search: where you get off (or on), how far that is from the place, and the
/// stop sent in one tap to the one who picks you up.
struct AreaMeetingRow: View {
    let meeting: AreaPlan.Meeting
    let placeName: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: meeting.side == .start ? "car.side.arrowtriangle.down" : "car.side.arrowtriangle.up")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.ink)
                .accessibilityHidden(true)
            Text(verbatim: AreaPlan.line(meeting, placeName: placeName))
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            ShareLink(item: AreaPlan.shareText(meeting, placeName: placeName)) {
                Image(systemName: "square.and.arrow.up")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(Color.inkFill, in: Circle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text(verbatim: L10n.t(meeting.side == .start ? "Share drop-off stop" : "Share pick-up stop")))
            .accessibilityIdentifier("shareMeetingStop")
        }
        .accessibilityElement(children: .contain)
    }
}

extension PlanModel {
    /// The stop of a listed area route where you are picked up (destination area) or dropped off (start area).
    func meeting(for it: Itinerary) -> AreaPlan.Meeting? {
        if let toArea, let m = AreaPlan.meeting(it, side: .destination, area: toArea) { return m }
        if let fromArea { return AreaPlan.meeting(it, side: .start, area: fromArea) }
        return nil
    }
}

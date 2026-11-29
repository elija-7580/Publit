// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Plan form: "Anywhere within N km" of the start or the destination (#223), a soft capsule row like
/// "Route options" with a menu of radii for each end.
struct AreaRadiusButton: View {
    @Bindable var plan: PlanModel
    /// A tile in the Plan form's options row (`PlanOptionsTiles`).
    var tile = false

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

    var body: some View {
        Menu {
            Picker(selection: $plan.toRadiusKm) {
                Text(Self.title(nil)).tag(Int?.none)
                ForEach(AreaPlan.radiusChoices, id: \.self) { Text(Self.title($0)).tag(Int?.some($0)) }
            } label: {
                Text("Destination")
            }
            .pickerStyle(.menu)
            .disabled(plan.to == nil)
            Picker(selection: $plan.fromRadiusKm) {
                Text(Self.title(nil)).tag(Int?.none)
                ForEach(AreaPlan.radiusChoices, id: \.self) { Text(Self.title($0)).tag(Int?.some($0)) }
            } label: {
                Text("Start")
            }
            .pickerStyle(.menu)
        } label: {
            if tile {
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
                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(Color.inkFill, in: Capsule())
            .contentShape(Capsule())
            }
        }
        .accessibilityValue(Text(verbatim: summary))
        .accessibilityIdentifier("areaRadius")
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

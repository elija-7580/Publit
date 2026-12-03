// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// Expected crowding and length of an NS train (see `NSCrowding`): one line under the ride,
/// nothing for other operators or when NS has no forecast.
struct NSCrowdingRow: View {
    let leg: Leg
    @State private var info: NSCrowding.Info?

    var body: some View {
        Group {
            if let info {
                VStack(alignment: .leading, spacing: 2) {
                    Label {
                        Text(verbatim: Self.line(info))
                    } icon: {
                        Image(systemName: Self.symbol(info.level))
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Self.color(info.level))
                    Text(verbatim: info.lengthChanges
                         ? L10n.t("NS forecast") + " · " + L10n.t("Train length changes on the way")
                         : L10n.t("NS forecast"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("nsCrowding")
            }
        }
        .task(id: "\(leg.tripId ?? "")|\(leg.from.lat),\(leg.from.lon)|\(leg.to.lat),\(leg.to.lon)") {
            guard NSCrowding.trainNumber(leg) != nil else { return }
            info = NSCrowdingStore.shared.info(for: leg)
            if let fresh = await NSCrowdingStore.shared.load(for: leg) { info = fresh }
        }
    }

    static func line(_ info: NSCrowding.Info) -> String {
        var parts = [label(info.level)]
        if info.coaches > 0 {
            parts.append([info.vehicle, L10n.f("Coaches: %lld", info.coaches)].compactMap { $0 }.joined(separator: ", "))
        }
        return parts.joined(separator: " · ")
    }

    static func label(_ level: NSCrowding.Level) -> String {
        switch level {
        case .many: return L10n.t("Many seats free")
        case .few: return L10n.t("Few seats free")
        case .standing: return L10n.t("Standing room only")
        case .full: return L10n.t("Very full")
        }
    }

    static func symbol(_ level: NSCrowding.Level) -> String {
        switch level {
        case .many: return "person.fill"
        case .few: return "person.2.fill"
        case .standing, .full: return "person.3.fill"
        }
    }

    static func color(_ level: NSCrowding.Level) -> Color {
        switch level {
        case .many: return .live
        case .few: return .delay
        case .standing, .full: return .danger
        }
    }
}

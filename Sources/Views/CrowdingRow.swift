// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// Expected or live crowding of a ride (see `Crowding`: NS with train length, Swiss trains, live in
/// Norway): one line under the ride, nothing when no source covers it or knows anything.
struct CrowdingRow: View {
    let leg: Leg
    @State private var info: Crowding.Info?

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
                    Text(verbatim: Self.caption(info))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("crowding")
            }
        }
        .task(id: "\(leg.tripId ?? "")|\(leg.from.lat),\(leg.from.lon)|\(leg.to.lat),\(leg.to.lon)") {
            guard CrowdingStore.covers(leg) else { return }
            info = CrowdingStore.shared.info(for: leg)
            if let fresh = await CrowdingStore.shared.load(for: leg) { info = fresh }
            // Live sources: ask again every two minutes while the ride is on.
            while Crowding.dayProvider(for: leg) == nil, Crowding.Entur.isLiveWindow(leg, now: .now) {
                try? await Task.sleep(nanoseconds: 120_000_000_000)
                if Task.isCancelled { return }
                if let fresh = await CrowdingStore.shared.load(for: leg) { info = fresh }
            }
        }
    }

    /// Who says it, small under the level; the source is named as its terms ask.
    static func caption(_ info: Crowding.Info) -> String {
        var parts: [String]
        switch info.source {
        case .ns: parts = [L10n.t("NS forecast")]
        case .switzerland: parts = [L10n.f("Forecast from %@", "opentransportdata.swiss"), L10n.f("Class %@", "2")]
        case .entur: parts = [L10n.f("Live from %@", "Entur")]
        }
        if info.lengthChanges { parts.append(L10n.t("Train length changes on the way")) }
        return parts.joined(separator: " · ")
    }

    static func line(_ info: Crowding.Info) -> String {
        var parts = [label(info.level)]
        if info.coaches > 0 {
            parts.append([info.vehicle, L10n.f("Coaches: %lld", info.coaches)].compactMap { $0 }.joined(separator: ", "))
        }
        return parts.joined(separator: " · ")
    }

    static func label(_ level: Crowding.Level) -> String {
        switch level {
        case .many: return L10n.t("Many seats free")
        case .few: return L10n.t("Few seats free")
        case .standing: return L10n.t("Standing room only")
        case .full: return L10n.t("Very full")
        }
    }

    static func symbol(_ level: Crowding.Level) -> String {
        switch level {
        case .many: return "person.fill"
        case .few: return "person.2.fill"
        case .standing, .full: return "person.3.fill"
        }
    }

    static func color(_ level: Crowding.Level) -> Color {
        switch level {
        case .many: return .live
        case .few: return .delay
        case .standing, .full: return .danger
        }
    }
}

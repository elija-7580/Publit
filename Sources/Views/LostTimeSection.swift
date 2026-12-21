// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// "Lost time" (#321) on top of Past trips: what delays cost the user's own trips this month, this
/// year and in all, how many trips were late, the longest delay and the lines that cost the most.
/// A list section, so `inkList()` draws it as a card like every other section.
struct LostTimeSection: View {
    @Environment(TripStore.self) private var trips
    @State private var confirmingReset = false

    var body: some View {
        let s = LostTime.summary(trips.lostTime)
        Section {
            HStack(alignment: .top, spacing: 12) {
                figure(s.month, L10n.t("This month"))
                figure(s.year, L10n.t("This year"))
                figure(s.total, L10n.t("All time"))
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("lostTimeTotals")
            if s.isEmpty {
                Text("Your delays appear here once a trip with live times has arrived.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Text(L10n.f("Late arrivals: %lld of %lld", s.delayedTrips, s.trips))
                    .font(.subheadline)
                if let worst = s.worst {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.f("Longest delay: %@", LostTime.format(worst.lostSeconds)))
                            .font(.subheadline)
                        Text(verbatim: "\(Fmt.dayLabel(worst.plannedArrival)) · \(worst.title)")
                            .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
                ForEach(s.lines.prefix(3), id: \.line) { line in
                    HStack {
                        LineBadge(line.ride, compact: true)
                        Text(L10n.f("%lld× late", line.delayedTrips))
                            .font(.footnote).foregroundStyle(.secondary)
                        Spacer()
                        Text(LostTime.format(line.lostSeconds))
                            .font(.subheadline.monospacedDigit())
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } header: {
            Text("Lost time")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Arrival with live times against the timetable. Under 1 min late counts as on time, arriving early takes nothing off. Stays on this device.")
                if !trips.lostTime.isEmpty {
                    Button(L10n.t("Reset lost time"), role: .destructive) { confirmingReset = true }
                        .font(.footnote)
                        .accessibilityIdentifier("resetLostTime")
                }
            }
        }
        .confirmationDialog(L10n.t("Reset lost time?"), isPresented: $confirmingReset, titleVisibility: .visible) {
            Button(L10n.t("Reset lost time"), role: .destructive) { trips.resetLostTime() }
            Button(L10n.t("Cancel"), role: .cancel) {}
        }
    }

    private func figure(_ seconds: TimeInterval, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(LostTime.format(seconds))
                .font(.title3.weight(.semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

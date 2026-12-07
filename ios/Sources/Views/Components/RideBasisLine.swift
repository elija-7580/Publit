// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// Under a ride's progress: "Confirmed" or "Estimated" as a small mark, then where the position comes
/// from (your location, stops counted with the motion sensors underground, live times, timetable).
/// An estimate is never shown like a confirmed position (#237).
struct RideBasisLine: View {
    let basis: RideEstimate.Basis

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Label(basis.mark, systemImage: basis.symbol)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().strokeBorder(basis.isConfirmed ? Color.secondary.opacity(0.4) : Color.delay,
                                                   style: StrokeStyle(lineWidth: 1, dash: basis.isConfirmed ? [] : [3, 2])))
                .foregroundStyle(basis.isConfirmed ? Color.secondary : Color.delay)
            Text(basis.label)
                .font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("rideBasis")
    }
}

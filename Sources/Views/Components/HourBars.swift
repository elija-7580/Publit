// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// A day by the hour as 24 bars (Android `HourBars`): `fractions` from 0 to 1, nil for an hour with no data, drawn as a flat
/// hairline so missing is not mistaken for a count. The bar of `nowHour` is ink with the yellow dot under it (the logo's dot
/// for "now"); the others are faded. Hour marks 0, 6, 12, 18 under the bars. `description` is what VoiceOver reads.
struct HourBars: View {
    let fractions: [Double?]
    let nowHour: Int?
    let description: String
    var height: CGFloat = 48

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            GeometryReader { geo in
                let count = max(fractions.count, 1)
                let slot = geo.size.width / CGFloat(count)
                let gap = min(slot * 0.22, 3)
                let width = max(slot - gap, 1)
                ZStack(alignment: .topLeading) {
                    ForEach(Array(fractions.enumerated()), id: \.offset) { hour, fraction in
                        let left = CGFloat(hour) * slot + gap / 2
                        let now = hour == nowHour
                        if let fraction {
                            let h = max(CGFloat(fraction) * height, 2)
                            RoundedRectangle(cornerRadius: min(width / 2, 2), style: .continuous)
                                .fill(now ? Color.ink : Color.ink.opacity(0.28))
                                .frame(width: width, height: h)
                                .offset(x: left, y: height - h)
                        } else {
                            Rectangle()
                                .fill(Color.secondary.opacity(0.25))
                                .frame(width: width, height: 2)
                                .offset(x: left, y: height - 2)
                        }
                        if now {
                            Circle()
                                .fill(Color.signature)
                                .frame(width: 6, height: 6)
                                .offset(x: left + width / 2 - 3, y: height + 3)
                        }
                    }
                }
            }
            .frame(height: height + 10)
            HStack(spacing: 0) {
                ForEach([0, 6, 12, 18], id: \.self) { hour in
                    Text(verbatim: "\(hour)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: description))
    }
}

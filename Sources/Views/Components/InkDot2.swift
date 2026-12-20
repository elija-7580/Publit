// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Ink & Dot 2.0 (experiment, Dec 2026): a calmer live trip and calmer change cards. One dominant fact and one
/// main action per part, the most important thing first, big tabular numbers with small units, fewer frames
/// and chips. Switched on in Settings → Travel preferences → Experiments; off by default, so the current
/// design stays the standard (docs/design §10).
enum InkDot2 {
    static let key = "inkDot2"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }
}

extension PhaseTone {
    /// The tint of a number or a warning symbol. Neutral is ink: colour only where it means something.
    var color: Color {
        switch self {
        case .neutral: return .ink
        case .onTime: return .live
        case .atRisk: return .delay
        case .broken: return .danger
        }
    }

    /// A warning always has a symbol next to its words, never colour alone.
    var symbol: String { self == .broken ? "xmark.octagon.fill" : "exclamationmark.triangle.fill" }
}

/// The one number of a phase (minutes to departure, to the stop, to spare): large, heavy and tabular, the unit
/// small and grey under it (docs/design §1.7). Grows with Dynamic Type up to a cap, so it stays in its tile.
struct PhaseFigure: View {
    let value: String
    let unit: String
    var tone: PhaseTone = .neutral
    /// The whole figure for VoiceOver ("6 min to spare").
    let spoken: String
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 34
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(verbatim: value)
                .font(.system(size: min(size, 46), weight: .heavy).monospacedDigit())
                .foregroundStyle(tone.color)
                .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                .animation(reduceMotion ? nil : .snappy, value: value)
                .lineLimit(1)
            Text(verbatim: unit)
                .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
    }
}

/// A problem in a phase: its symbol and plain words (ink, the colour only in the symbol), and the next sensible
/// step as a text key at the end with a 44-pt touch area. One per tile or card.
struct PhaseWarning: View {
    let tone: PhaseTone
    let text: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Label {
                Text(verbatim: text).foregroundStyle(Color.ink)
                    .lineLimit(2).minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: tone.symbol).foregroundStyle(tone.color)
            }
            .font(.footnote.weight(.semibold))
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 3) {
                        Text(verbatim: actionTitle)
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).accessibilityHidden(true)
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .layoutPriority(1)
                .accessibilityIdentifier("phaseWarningAction")
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain) // keeps the action's own identifier
        .accessibilityIdentifier("phaseWarning")
    }
}

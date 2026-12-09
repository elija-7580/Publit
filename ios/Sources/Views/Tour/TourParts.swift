// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// A small label in a capsule, as on the tour's cards ("Tour", the step's name).
struct StoryChip: View {
    let text: String
    let highlighted: Bool

    var body: some View {
        Text(verbatim: text)
            .font(.caption.weight(.bold))
            .foregroundStyle(highlighted ? Color(white: 0.07) : Color.ink)
            .padding(.horizontal, 11).padding(.vertical, 5)
            .background(highlighted ? Color.signature : Color.inkFill, in: Capsule())
    }
}

/// The live trip in the tour: the stops of a ride, the yellow dot moving along, and the get-off alert before the
/// last stop. `active` starts the movement; with Reduce Motion it shows its end state.
struct GetOffDemo: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0
    private let stops = ["Sendlinger Tor", "Goetheplatz", "Poccistraße", "Implerstraße"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(stops.indices, id: \.self) { i in
                    HStack(spacing: 12) {
                        ZStack {
                            Circle().stroke(Color.routeAhead, lineWidth: 3).frame(width: 12, height: 12)
                            if i == step {
                                Circle().fill(Color.signature)
                                    .overlay(Circle().stroke(Color(white: 0.07), lineWidth: 2))
                                    .frame(width: 18, height: 18)
                                    .transition(.scale)
                            }
                        }
                        .frame(width: 20)
                        Text(verbatim: stops[i])
                            .font(i == stops.count - 1 ? .subheadline.weight(.heavy) : .subheadline)
                        Spacer()
                        if i == stops.count - 2 {
                            Image(systemName: "bell.fill")
                                .foregroundStyle(step == i ? Color.signature : Color.secondary.opacity(0.4))
                                .symbolEffect(.bounce, value: step == i)
                        }
                    }
                    .frame(height: 34)
                }
            }
            .animation(.easeInOut(duration: 0.4), value: step)
            Text(L10n.f("Next stop: %@. Get ready to get off.", stops[stops.count - 1]))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.onInk)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .opacity(step == stops.count - 2 ? 1 : 0)
                .animation(.easeInOut(duration: 0.3), value: step)
        }
        .task(id: active) { await run() }
    }

    private func run() async {
        guard active, !reduceMotion else {
            step = stops.count - 2
            return
        }
        step = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(1300))
            guard !Task.isCancelled else { return }
            step = (step + 1) % stops.count
        }
    }
}

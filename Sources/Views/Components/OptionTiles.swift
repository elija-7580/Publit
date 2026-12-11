// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// A square key with a big symbol and a short name that is on or off (Route options, Dec 2026: "more to see,
/// less to read"). On: ink with the symbol in `onInk`; off: a soft fill well. A tap flips it with a short spring.
struct OptionTile: View {
    let symbol: String
    let title: String
    let isOn: Bool
    /// Off and not to be switched (the last transport mode left).
    var locked = false
    var action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Button {
            withAnimation(.snappy(duration: 0.22)) { action() }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .symbolRenderingMode(.monochrome)
                    .frame(height: 26)
                    .accessibilityHidden(true)
                Text(verbatim: title)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(2, reservesSpace: true)
                    .minimumScaleFactor(0.75)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 6).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 78)
            .foregroundStyle(isOn ? Color.onInk : Color.primary)
            .background(isOn ? Color.ink : Color.inkFill, in: shape)
            .contentShape(shape)
            // No smaller "off" tiles (they stood 3 % in from the grid and left ragged edges, UI pass
            // Dec 2026): ink against the soft well says on or off, the press gives the movement.
        }
        .buttonStyle(.pressable)
        .disabled(locked)
        .opacity(locked ? 0.6 : 1)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

/// Tiles in an even grid, as many per row as `columns`.
struct OptionTileGrid<Content: View>: View {
    var columns = 3
    @ViewBuilder var content: Content

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
            content
        }
        .padding(.vertical, 4)
        // Several keys in one list row: each answers only its own tap.
        .buttonStyle(.borderless)
    }
}

/// One choice out of a few, as soft capsules in a row; the chosen one is ink ("5 min", "10 min" …).
struct OptionChoiceRow<Value: Hashable>: View {
    let values: [Value]
    @Binding var selection: Value
    let title: (Value) -> String
    var identifier: (Value) -> String = { _ in "" }

    var body: some View {
        // Every choice in sight: the capsules wrap onto a second row instead of scrolling sideways, where
        // the last one stood cut off at the card's edge ("Max" of "Max. 2", UI pass Dec 2026).
        FlowRow(spacing: 8) {
            Group {
                ForEach(values, id: \.self) { value in
                    let on = value == selection
                    Button {
                        withAnimation(.snappy(duration: 0.2)) { selection = value }
                    } label: {
                        Text(verbatim: title(value))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .lineLimit(1)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .foregroundStyle(on ? Color.onInk : Color.primary)
                            .background(on ? Color.ink : Color.inkFill, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                    .accessibilityIdentifier(identifier(value))
                }
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .buttonStyle(.borderless)
    }
}

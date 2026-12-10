// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// One line in a card with a symbol in front: "Not right?", "8 stops · 1 h 2 min · Get off at …",
/// "Reminder set", "Change exit". The symbol sits in a fixed column as wide as the train glyph of
/// "Board in the middle" (`TrainPartGlyph.width`), the text in subheadline right after it, and the
/// separator under the row starts where the text starts. So every line of a card shares one left edge,
/// one size and one inset (feedback on build 156: these lines had four sizes, weights and insets).
struct CardRowLabelStyle: LabelStyle {
    static let iconWidth: CGFloat = TrainPartGlyph.width
    static let spacing: CGFloat = 8
    /// Where the text (and the separator under it) starts.
    static var textLeading: CGFloat { iconWidth + spacing }

    var emphasized = true

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Self.spacing) {
            configuration.icon
                .font(.subheadline.weight(.semibold))
                .frame(width: Self.iconWidth)
                .accessibilityHidden(true)
            configuration.title
                .font(.subheadline.weight(emphasized ? .semibold : .regular))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .alignmentGuide(.listRowSeparatorLeading) { _ in Self.textLeading }
    }
}

extension LabelStyle where Self == CardRowLabelStyle {
    /// A card line with its symbol in the shared column (`CardRowLabelStyle`).
    static var cardRow: CardRowLabelStyle { CardRowLabelStyle() }
    /// The same, for a plain fact rather than an action (regular weight).
    static var cardRowInfo: CardRowLabelStyle { CardRowLabelStyle(emphasized: false) }
}

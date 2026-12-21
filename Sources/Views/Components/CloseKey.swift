// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The key that closes or removes something (a card, a story, the tour, a stop in between, the live bar).
/// One building block (docs/design §3): before, nine screens drew their own x in six sizes, some with a
/// 24-pt touch area. Two looks, both with the press feel and a 44-pt touch area that takes no extra room
/// in the layout: `.round` is the x on a soft round well (30 pt), `.bare` only the x in grey for the
/// corner of a card or a bar.
struct CloseKey: View {
    enum Look {
        /// The x on a soft round well.
        case round
        /// Only the x, for the corner of a card or inside a bar.
        case bare
    }

    /// Spoken by VoiceOver: "Close", "End tour", "Remove via".
    let label: String
    var look: Look = .round
    /// The colour of a bare x (the live bar is ink, so its x is `onInk`).
    var tint: Color?
    let action: () -> Void

    /// What the key takes in the layout; the touch area is always 44 pt.
    static let roundSize: CGFloat = 30
    static let bareSize: CGFloat = 28
    static let touch: CGFloat = 44

    var body: some View {
        let size = look == .round ? Self.roundSize : Self.bareSize
        let reach = (Self.touch - size) / 2
        Button(action: action) {
            Group {
                switch look {
                case .round:
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Color.ink)
                        .frame(width: size, height: size)
                        .background(Color.inkFill, in: Circle())
                case .bare:
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(tint ?? Color.secondary)
                        .frame(width: size, height: size)
                }
            }
            // The touch area reaches past the drawn key without moving its neighbours.
            .padding(reach)
            .contentShape(Rectangle())
            .padding(-reach)
        }
        .buttonStyle(.pressable(scale: 0.92))
        .accessibilityLabel(Text(verbatim: label))
    }
}

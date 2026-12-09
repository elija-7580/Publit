// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// Where to ride, under a ride that ends in a station: "Board at the front · Closest to the way out".
/// "Not right?" corrects the part: Publit remembers it on this device.
struct ExitAdviceRow: View {
    let advice: ExitAdvice
    /// "Not right?": the part the user says is right (nil: back to Publit's suggestion).
    var onCorrect: ((ExitAdvice.Part?) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let board = advice.boardText, let part = advice.part {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    TrainPartGlyph(part: part)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(verbatim: board).font(.subheadline.weight(.semibold))
                            if advice.partSaved {
                                Text("Your choice").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.inkFill, in: Capsule())
                            }
                        }
                        if let reason = advice.reason {
                            Text(verbatim: reason).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("boardingPart")
            }
            if let onCorrect, advice.part != nil {
                Menu {
                    Section("Publit remembers this on this device.") {
                        ForEach([ExitAdvice.Part.front, .middle, .back], id: \.self) { p in
                            Button {
                                onCorrect(p)
                            } label: {
                                if p == advice.part {
                                    Label(Self.partName(p), systemImage: "checkmark")
                                } else {
                                    Text(verbatim: Self.partName(p))
                                }
                            }
                        }
                        if advice.partSaved {
                            Button("Use Publit's suggestion") { onCorrect(nil) }
                        }
                    }
                } label: {
                    Label("Not right?", systemImage: "hand.raised")
                        .font(.footnote.weight(.semibold))
                }
                .accessibilityIdentifier("correctTrainPart")
            }
        }
    }
}

extension ExitAdviceRow {
    static func partName(_ p: ExitAdvice.Part) -> String {
        ExitAdvice(part: p).partText ?? ""
    }
}

/// On board: "Front of the train", so you are at the right door when it stops.
struct ExitAdviceLine: View {
    let advice: ExitAdvice

    var body: some View {
        if let text = advice.short {
            HStack(spacing: 8) {
                if let part = advice.part {
                    TrainPartGlyph(part: part)
                } else {
                    Image(systemName: "door.left.hand.open").frame(width: TrainPartGlyph.width)
                }
                Text(verbatim: text).font(.subheadline.weight(.semibold))
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("exitAdviceOnBoard")
        }
    }
}

/// Three cars with the one to board filled in: front on the right, as the train drives to the right.
struct TrainPartGlyph: View {
    let part: ExitAdvice.Part
    static let width: CGFloat = 36

    var body: some View {
        HStack(spacing: 2) {
            ForEach([ExitAdvice.Part.back, .middle, .front], id: \.self) { p in
                RoundedRectangle(cornerRadius: 2)
                    .fill(p == part ? Color.ink : Color.inkFill)
                    .frame(width: 8, height: 9)
            }
            Image(systemName: "chevron.right").font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary)
        }
        .frame(width: Self.width, alignment: .leading)
        .accessibilityHidden(true)
    }
}

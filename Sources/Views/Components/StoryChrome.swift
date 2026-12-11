// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// The frame of a story ("What's new", "Your year in review"): a progress line of one dash per page,
/// the yellow dot with the title and the close key on top; back and next keys at the bottom. Swipe or
/// use the keys; nothing moves on by itself.
struct StoryHeader: View {
    let title: String
    let page: Int
    let count: Int
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(0..<count, id: \.self) { i in
                    Capsule()
                        .fill(i <= page ? Color.ink : Color.ink.opacity(0.15))
                        .frame(height: 3)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(L10n.f("Page %lld of %lld", page + 1, count))
            HStack {
                Circle().fill(Color.signature).frame(width: 9, height: 9).accessibilityHidden(true)
                Text(verbatim: title)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.bold))
                        .frame(width: 32, height: 32)
                        .background(Color.inkFill, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.t("Close"))
                .accessibilityIdentifier("storyClose")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }
}

/// Back (hidden on the first page), an optional key in the middle ("Try it", "Share"), and the ink key
/// that goes on, or closes the story on the last page.
struct StoryFooter<Middle: View>: View {
    @Binding var page: Int
    let count: Int
    let next: String
    let onDone: () -> Void
    @ViewBuilder var middle: Middle

    var body: some View {
        let last = page >= count - 1
        HStack(spacing: 10) {
            Button { page = max(0, page - 1) } label: {
                Image(systemName: "chevron.left").frame(width: 24)
            }
            .buttonStyle(.soft)
            .opacity(page == 0 ? 0 : 1)
            .disabled(page == 0)
            .accessibilityLabel(L10n.t("Back"))
            middle
            Button {
                if last { onDone() } else { page += 1 }
            } label: {
                Text(verbatim: next).frame(maxWidth: .infinity)
            }
            .buttonStyle(.ink)
            .accessibilityIdentifier(last ? "storyDone" : "storyNext")
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }
}

/// A number with its label on a surface tile (the intro of a story).
struct StoryStat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value).font(.title.weight(.heavy)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(verbatim: label).font(.footnote).foregroundStyle(.secondary)
                .lineLimit(2).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

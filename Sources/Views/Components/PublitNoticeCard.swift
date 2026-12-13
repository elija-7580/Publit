// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// A notice from Publit to everyone (from publit.eu/hinweise/hinweise.json, e.g. the timetable change):
/// symbol plate, title, one or two sentences, an optional link to publit.eu and a close key. A card like the
/// coverage banner (surface, no tint, no frame). Closed once, it does not come back. One block for every
/// place that shows such a notice; on Nearby it sits under the offline note.
struct PublitNoticeCard: View {
    let notice: PublitNotice
    let onDismiss: () -> Void

    private var languages: [String] { Bundle.main.preferredLocalizations }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: notice.symbol ?? "megaphone")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.ink)
                    .frame(width: 34, height: 34)
                    .background(Color.inkFill, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: notice.title(languages: languages))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
                    Text(verbatim: notice.text(languages: languages))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                // Room for the close key in the corner.
                Spacer(minLength: 28)
            }
            if let url = notice.linkURL, let title = notice.linkTitle(languages: languages) {
                Link(destination: url) {
                    HStack(spacing: 6) {
                        Text(verbatim: title)
                        Image(systemName: "arrow.up.right").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                    }
                    .font(.footnote.weight(.semibold)).foregroundStyle(Color.ink)
                    .padding(.horizontal, 12).frame(minHeight: 34)
                    .background(Color.inkFill, in: Capsule())
                }
                .buttonStyle(.pressable)
                .padding(.leading, 46)
                .accessibilityIdentifier("publitNoticeLink")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Button(action: onDismiss) {
                Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("Dismiss"))
            .accessibilityIdentifier("publitNoticeDismiss")
        }
        .accessibilityIdentifier("publitNotice")
    }
}

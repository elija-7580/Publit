// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// One notice of a saved stop on Home: its words, the AI note when the map's AI read it, and the link to the notice.
struct StopNoticeRow: View {
    let notice: StopNotice

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: notice.text ?? "")
                .font(.subheadline)
            if notice.ai == true {
                Text("Read by AI. It may be wrong.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let url = notice.noticeUrl.flatMap(URL.init(string:)), url.scheme == "https" {
                Link(L10n.t("From this notice"), destination: url)
                    .font(.caption)
            }
        }
        .padding(.vertical, 2)
    }
}

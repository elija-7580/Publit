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

/// A usual route on Home: its name, and what its check found. The card asks the map when it appears, and again only when
/// its last check is over three minutes old (`HomeRules.usualRouteNeedsCheck`). A failed check says so and offers Try again.
struct HomeUsualRouteCard: View {
    let route: SherlaneJourney
    @State private var checks = UsualRouteChecks.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            NavigationLink {
                SherlaneUsualRouteEditor(route: route) {}
            } label: {
                Label(route.name, systemImage: "repeat")
            }
            status
        }
        .task(id: route.id) { await checks.check(route) }
    }

    @ViewBuilder
    private var status: some View {
        if checks.isChecking(route.id) {
            Text("Checking this route…")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else if let entry = checks.entry(route.id) {
            switch entry.outcome {
            case .clear:
                Text("No changes on this route")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            case .changed:
                Text("Your usual route has a change. Open it to see what.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            case .failed:
                HStack(spacing: 8) {
                    Text("Couldn't check this route just now")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Button(L10n.t("Try again")) { Task { await checks.check(route, force: true) } }
                        .buttonStyle(.borderless)
                }
            case .unavailable:
                EmptyView()
            }
        }
    }
}

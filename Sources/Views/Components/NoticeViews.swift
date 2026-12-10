// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// A stop's alerts, one section (10.12.2026; Android `StopNoticesCard`): the live feed's alerts, then each agency's own notices
/// and the AI readings that name the stop (`NoticeGroupCard`), then the general events nearby (roadworks, rail works, weather,
/// airports, ports; warnings only). Alerts and notices are one list because for a rider they are the same thing (owner,
/// 10.12.2026). Nothing is drawn when there is nothing to say; a failed notice load is one short line with Try again, and the
/// departures stay.
struct StopNoticesSection: View {
    /// The live feed's alerts for the stop and its departures.
    let alerts: [Alert]
    let groups: [NoticeGroup]
    let events: [RideNote]
    /// The words of a failed load; nil when the last load worked.
    let failed: String?
    let onRetry: () -> Void

    var body: some View {
        if !alerts.isEmpty || failed != nil || !groups.isEmpty || !events.isEmpty {
            Section(L10n.t("Alerts")) {
                if !alerts.isEmpty {
                    ServiceAlertsView(alerts: alerts)
                }
                if let failed {
                    NoticeLoadFailedRow(message: failed, onRetry: onRetry)
                }
                ForEach(groups) { g in
                    NoticeGroupCard(group: g, folds: true)
                }
                if !events.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.t("Nearby")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(Array(events.enumerated()), id: \.offset) { _, e in RideNoteRow(note: e) }
                    }
                    .accessibilityElement(children: .contain)
                }
            }
        }
    }
}

/// A failed notice load: what went wrong and Try again, as one row.
struct NoticeLoadFailedRow: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            InlineNotice(text: message)
            Spacer(minLength: 8)
            Button(L10n.t("Try again"), action: onRetry)
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderless)
        }
    }
}

/// One agency's notices from one source: its name, its own notices (the agency's words, with their day and page), the AI
/// readings that name the stop (badge, "may be wrong", quotes, "From this notice"), a stale source said as such (never "no
/// notices"), how many notices are only in its own list, the source's credit, and "All notices from <agency>".
///
/// `folds` (a stop's board, as the MAUI app did it): the agency is one closed line, "⚠ ZET · 9 notices", that opens on a tap;
/// open, each notice shows its title and opens its text on a tap of the title. Without it everything shows (the agency's own list).
struct NoticeGroupCard: View {
    let group: NoticeGroup
    /// Lines of a notice's text shown at most; nil shows all (the agency's own list).
    var textLimit: Int? = nil
    /// Off on the agency's own list, which is that list already.
    var showsAgencyLink = true
    var folds = false
    @State private var open = false

    private var name: String { RideWords.operatorName(group.operatorName, unnamed: group.operatorUnnamed) }
    private var count: Int { group.notices.count + group.readings.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if group.isStale {
                InlineNotice(text: RideWords.staleGroup(hasNotices: !group.notices.isEmpty))
            }
            if !folds || open {
                content
            }
        }
        .padding(.vertical, 4)
    }

    private var headerLine: some View {
        HStack(alignment: .firstTextBaseline) {
            if folds {
                Image(systemName: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(Color.delay)
            }
            Text(verbatim: folds && count > 0 ? RideWords.noticesLine(name, count: count) : name)
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 8)
            if !group.sourceName.isEmpty {
                Text(verbatim: group.sourceName).font(.caption).foregroundStyle(.secondary)
            }
            if folds {
                Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var header: some View {
        if folds {
            Button { open.toggle() } label: { headerLine.contentShape(Rectangle()) }
                .buttonStyle(.plain)
        } else {
            headerLine
        }
    }

    @ViewBuilder private var content: some View {
            ForEach(Array(group.notices.enumerated()), id: \.offset) { _, n in
                RideNoteRow(note: n, textLimit: textLimit, showsAgencyLink: false, foldsText: folds)
            }
            ForEach(Array(group.readings.enumerated()), id: \.offset) { _, r in
                RideNoteRow(note: r, textLimit: textLimit, showsAgencyLink: false)
            }
            if group.hiddenNoticeCount > 0 {
                Text(RideWords.hiddenNotices(group.hiddenNoticeCount)).font(.caption).foregroundStyle(.secondary)
            }
            if let credit = group.credit {
                Text(verbatim: credit).font(.caption2).foregroundStyle(.secondary)
            }
            if showsAgencyLink {
                AgencyNoticesLink(operatorGlobalId: group.operatorGlobalId, name: name)
            }
    }
}

/// "All notices from <agency>": opens the agency's whole notice list as a sheet. A sheet, not a pushed page: the link sits
/// inside list rows (a ride's facts, a stop's notices), where a navigation link would take the whole row, and on screens that
/// are sheets themselves.
struct AgencyNoticesLink: View {
    let operatorGlobalId: String
    let name: String
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            Label(RideWords.allNotices(from: name), systemImage: "list.bullet.rectangle")
                .font(.footnote.weight(.semibold))
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("agencyNotices")
        .agencyNoticesSheet(isPresented: $open, operatorGlobalId: operatorGlobalId, name: name)
    }
}

/// The operator's name beside a line ("Tram 6 · ZET"): one building block for every row that shows it (owner, 2026-12-10).
/// With the operator's id (`Leg.operatorGlobalId`) a tap on the name opens that operator's notice list as a sheet; without
/// one it is plain text, never a link that goes nowhere.
struct OperatorNameLabel: View {
    let name: String
    let operatorGlobalId: String?
    @State private var open = false

    var body: some View {
        if let id = operatorGlobalId, !id.isEmpty {
            Button { open = true } label: {
                Text(verbatim: name).font(.subheadline).foregroundStyle(.secondary).underline()
            }
            .buttonStyle(.borderless)
            .accessibilityHint(L10n.t("Opens this operator's notices"))
            .accessibilityIdentifier("operatorNotices")
            .agencyNoticesSheet(isPresented: $open, operatorGlobalId: id, name: name)
        } else {
            Text(verbatim: name).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

extension View {
    /// The agency's whole notice list as a sheet with Done, shared by `AgencyNoticesLink` and `OperatorNameLabel`.
    func agencyNoticesSheet(isPresented: Binding<Bool>, operatorGlobalId: String, name: String) -> some View {
        sheet(isPresented: isPresented) {
            NavigationStack {
                AgencyNoticesView(operatorGlobalId: operatorGlobalId, name: name)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button(L10n.t("Done")) { isPresented.wrappedValue = false } }
                    }
            }
        }
    }
}

/// An agency's whole notice list (`operator-notices/{operatorGlobalId}`; Android `AgencyNoticesScreen`): what the server sends,
/// newest first, by source. An agency whose notices are not read says so (not "no notices"); a checked one with none says so;
/// a failed load says so with Try again; a cut list says only the newest are shown.
struct AgencyNoticesView: View {
    let operatorGlobalId: String
    let name: String

    @State private var list: AgencyNoticeList?
    @State private var failed: String?
    @State private var loading = false

    var body: some View {
        List {
            if let list {
                if !list.officialName.isEmpty, list.officialName != list.operatorName {
                    Section { Text(verbatim: list.officialName).font(.subheadline).foregroundStyle(.secondary) }
                }
                if !list.hasSource {
                    EmptyState(title: L10n.t("No notices read"), systemImage: "doc.text.magnifyingglass",
                               message: L10n.t("Publit doesn't read this agency's notices yet.")) { EmptyView() }
                } else if list.groups.isEmpty {
                    EmptyState(title: L10n.t("No notices"), systemImage: "checkmark.circle",
                               message: L10n.t("This agency's page was checked and has no notices from the last 60 days.")) { EmptyView() }
                } else {
                    ForEach(list.groups) { g in
                        Section { NoticeGroupCard(group: g, showsAgencyLink: false) }
                    }
                    if list.truncated {
                        Section { InlineNotice(text: L10n.t("Only the newest notices are shown."), tint: .secondary, systemImage: "info.circle") }
                    }
                }
            } else if let failed {
                EmptyState(title: L10n.t("Couldn't load the notices"), systemImage: "exclamationmark.triangle", message: failed) {
                    Button(L10n.t("Try again")) { Task { await load() } }.buttonStyle(.ink)
                }
            } else {
                LogoLoader().frame(maxWidth: .infinity)
            }
        }
        .inkList()
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .screenTrail("Agency notices")
        .refreshable { await load() }
        .task { if list == nil { await load() } }
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            list = try await TransitousClient.shared.agencyNotices(operatorGlobalId: operatorGlobalId)
            failed = nil
        } catch is CancellationError {
            return
        } catch {
            // A failed load or refresh says so with Try again; an older list is not left standing as if it were current.
            failed = ApiMessages.textOr(for: error, screenGeneric: L10n.t("Couldn't load the notices"))
            list = nil
        }
    }
}

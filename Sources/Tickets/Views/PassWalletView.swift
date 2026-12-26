import SwiftUI

struct PassRoute: Hashable {
    let id: String
}

/// All tickets as passes: valid now first, then upcoming, without dates and just expired;
/// older ones in the archive.
/// Expects a NavigationStack around it and a PassStore in the environment.
struct PassWalletView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(PassStore.self) private var store
    @Environment(AccountStore.self) private var account
    @State private var importing = false
    var now: Date = .now

    var body: some View {
        Group {
            if store.passes.isEmpty && account.currentTickets(at: now).isEmpty {
                empty
            } else {
                list
            }
        }
        .liveBarPadding()
        .background(Color.ground)
        .navigationTitle(L10n.t("Tickets"))
        .screenTrail("Tickets")
        .withSettingsButton()
        .navigationDestination(for: PassRoute.self) { PassDetailView(passId: $0.id) }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { importing = true } label: { Label(L10n.t("Add ticket"), systemImage: "plus") }
                    .accessibilityIdentifier("addPass")
                    .tourTarget(.addTicket)
            }
        }
        .sheet(isPresented: $importing) { PassImportView() }
        // Wallet passes with an update address (#325): newer versions from the operator, each at most every 6 hours.
        .task { await WalletPassRefresher.refresh(store) }
    }

    private var list: some View {
        let groups = store.grouped(at: now)
        let archived = store.archived(at: now).count
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                // Tickets bought in Publit, from the account (only when signed in).
                AccountTicketsCard()
                if groups.isEmpty {
                    Text("No current tickets").font(.subheadline).foregroundStyle(.secondary).padding(.top, 8)
                }
                ForEach(groups, id: \.group) { section in
                    Text(verbatim: section.group.title).font(.headline).padding(.top, 8)
                        .accessibilityAddTraits(.isHeader)
                    PassCards(passes: section.passes, now: now)
                }
                if archived > 0 {
                    NavigationLink {
                        PassArchiveView(now: now)
                    } label: {
                        HStack {
                            Label(L10n.t("Archive"), systemImage: "archivebox")
                            Spacer()
                            Text(verbatim: "\(archived)").foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(14)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressableRow)
                    .padding(.top, 8)
                    .accessibilityIdentifier("passArchive")
                }
                // Buying tickets will live here; until then its place is held (Elijá, 10 Dec 2026).
                SoonBanner(title: L10n.t("Buy tickets in Publit"), systemImage: "cart").padding(.top, 8)
            }
            .padding()
        }
        .refreshable { await WalletPassRefresher.refresh(store, manual: true) }
    }

    @ViewBuilder private var empty: some View {
        if typeSize.isAccessibilitySize {
            // The instructions can exceed the remaining height. Keep the action
            // outside the scroll view so it always stays above the live bar.
            VStack(spacing: 0) {
                ScrollView { emptyContent }
                addTicket.padding(.horizontal).padding(.vertical, 8)
            }
            .clearOfLiveBar(fill: .ground)
        } else {
            emptyContent.clearOfLiveBar(fill: .ground)
        }
    }

    private var addTicket: some View {
        Button { importing = true } label: { Label(L10n.t("Add ticket"), systemImage: "plus") }
            .buttonStyle(.ink)
            .accessibilityIdentifier("addFirstTicket")
    }

    private var emptyContent: some View {
        // The tab no longer stands empty: what can be added in one short line, the key, and below it the
        // place held for buying tickets (UI pass Dec 2026; the long explanation went).
        VStack(spacing: 0) {
            EmptyState(title: L10n.t("No tickets yet"), systemImage: "ticket",
                       message: L10n.t("PDF, image or Wallet pass")) {
                if !typeSize.isAccessibilitySize { addTicket }
            }
            .frame(maxHeight: .infinity)
            SoonBanner(title: L10n.t("Buy tickets in Publit"), systemImage: "cart")
                .padding(.horizontal).padding(.bottom, 12)
        }
    }
}

/// Compact cards that open the pass; long press to move a ticket to the archive or back.
struct PassCards: View {
    @Environment(PassStore.self) private var store
    let passes: [TicketPass]
    var now: Date = .now

    var body: some View {
        ForEach(passes) { pass in
            NavigationLink(value: PassRoute(id: pass.id)) {
                PassCardView(pass: pass, compact: true, now: now, logo: PassLogoCache.image(pass, store: store))
            }
            .buttonStyle(.pressableRow)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pass.accessibilitySummary)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("passCard")
            .contextMenu { PassArchiveButton(pass: pass, now: now) }
            .accessibilityActions { PassArchiveButton(pass: pass, now: now) }
        }
    }
}

struct PassArchiveButton: View {
    @Environment(PassStore.self) private var store
    let pass: TicketPass
    var now: Date = .now

    var body: some View {
        if pass.isArchived(at: now) {
            Button { withAnimation { store.unarchive(pass.id) } } label: {
                Label(L10n.t("Move back to tickets"), systemImage: "tray.and.arrow.up")
            }
        } else {
            Button { withAnimation { store.archive(pass.id) } } label: {
                Label(L10n.t("Move to archive"), systemImage: "archivebox")
            }
        }
    }
}

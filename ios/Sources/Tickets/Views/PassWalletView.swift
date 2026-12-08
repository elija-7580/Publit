import SwiftUI

struct PassRoute: Hashable {
    let id: String
}

/// All tickets as passes: valid now first, then upcoming, without dates and just expired;
/// older ones in the archive. A search field and a filter (kind, sort) sit above the list; while either narrows
/// or orders it the list is flat, and "No tickets match" when nothing is left. AI reading notices (signed in) come
/// first. The add key floats bottom trailing.
/// Expects a NavigationStack around it and a PassStore in the environment.
struct PassWalletView: View {
    @Environment(PassStore.self) private var store
    // Publit-core removed (Sherlane merge): the Publit account's tickets are not shown here.
    /// The search, kind and sort, held by the tickets tab for the session.
    @Binding var filter: WalletFilter
    @State private var importing = false
    /// Signed in: the AI reading of a photo or PDF, offered beside Add ticket.
    @State private var readingImport = false
    @ObservedObject private var auth = SherlaneAuth.shared
    @State private var showsFilter = false
    @State private var refreshID = 0
    var now: Date = .now

    init(now: Date = .now, filter: Binding<WalletFilter> = .constant(WalletFilter())) {
        self.now = now
        _filter = filter
    }

    var body: some View {
        Group {
            if store.passes.isEmpty {
                empty
            } else {
                list
            }
        }
        .liveBarPadding()
        .background(Color.ground)
        .navigationTitle(L10n.t("My tickets"))
        .screenTrail("Tickets")
        .navigationDestination(for: PassRoute.self) { PassDetailView(passId: $0.id) }
        .overlay(alignment: .bottomTrailing) {
            Group {
                if auth.isSignedIn {
                    Menu {
                        Button(L10n.t("Add ticket")) { importing = true }
                        Button(L10n.t("Import a ticket")) { readingImport = true }
                    } label: { FloatingAddLabel("Add ticket") }
                } else {
                    Button { importing = true } label: { FloatingAddLabel("Add ticket") }
                }
            }
                .buttonStyle(.plain)
                .padding(.trailing, 20)
                .padding(.bottom, 16)
                .accessibilityIdentifier("addPass")
                .tourTarget(.addTicket)
        }
        .sheet(isPresented: $importing) { PassImportView() }
        .sheet(isPresented: $readingImport) { NavigationStack { SherlaneImportView() } }
        .sheet(isPresented: $showsFilter) {
            WalletFilterSheet(filter: $filter, kinds: WalletList.kinds(in: store.passes))
        }
        // Wallet passes with an update address (#325): newer versions from the operator, each at most every 6 hours.
        .task { await WalletPassRefresher.refresh(store) }
    }

    private var list: some View {
        let groups = store.grouped(at: now)
        let archived = store.archived(at: now).count
        let wallet = store.passes.filter { !$0.isArchived(at: now) }
        let shown = WalletList.apply(wallet, filter: filter)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                TicketReadingCards(refreshID: refreshID)
                if filter.isFlat {
                    if shown.isEmpty {
                        EmptyState(title: L10n.t("No tickets match"), systemImage: "magnifyingglass")
                            .padding(.top, 24)
                    } else {
                        PassCards(passes: shown, now: now)
                    }
                } else {
                    // Publit-core removed (Sherlane merge): AccountTicketsCard (tickets bought in Publit) is gone.
                    if groups.isEmpty {
                        Text("No current tickets").font(.subheadline).foregroundStyle(.secondary).padding(.top, 8)
                    }
                    ForEach(groups, id: \.group) { section in
                        Text(verbatim: section.group.title).font(.headline).padding(.top, 8)
                            .accessibilityAddTraits(.isHeader)
                        PassCards(passes: section.passes, now: now)
                    }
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
                    .buttonStyle(.plain)
                    .padding(.top, 8)
                    .accessibilityIdentifier("passArchive")
                }
            }
            .padding()
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 10) {
                TabSearchField(text: $filter.query, prompt: "Search tickets")
                    .accessibilityIdentifier("walletSearch")
                filterButton
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Color.ground)
        }
        .refreshable {
            await WalletPassRefresher.refresh(store, manual: true)
            refreshID += 1
        }
    }

    /// Filled when a kind or a sort is chosen, so the list is seen to be narrowed.
    private var filterButton: some View {
        Button { showsFilter = true } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.title3.weight(.semibold))
                .foregroundStyle(filter.isFilterSet ? Color.onInk : Color.ink)
                .frame(width: 44, height: 44)
                .background(filter.isFilterSet ? Color.ink : Color.inkFill, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Filter"))
        .accessibilityIdentifier("walletFilter")
    }

    private var empty: some View {
        EmptyState(title: L10n.t("No tickets yet"), systemImage: "ticket",
                   message: L10n.t("Add a ticket from a PDF, a photo or a screenshot. Publit reads the details on your iPhone and keeps the code ready for ticket inspections.")) {
            Button { importing = true } label: { Text("Add ticket") }
                .buttonStyle(.ink)
        }
        .frame(maxHeight: .infinity)
    }
}

/// The wallet's filter: the kind (all, or one of the kinds the wallet has) and the sort. Kept for the session; Reset clears it.
private struct WalletFilterSheet: View {
    @Binding var filter: WalletFilter
    let kinds: [TicketPass.Symbol]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Kind", selection: $filter.kind) {
                        Text("All").tag(TicketPass.Symbol?.none)
                        ForEach(kinds, id: \.self) { kind in
                            Text(kindTitle(kind)).tag(TicketPass.Symbol?.some(kind))
                        }
                    }
                    .pickerStyle(.inline)
                }
                Section {
                    Picker("Sort", selection: $filter.sort) {
                        Text("Valid from").tag(WalletFilter.Sort.validFrom)
                        Text("Date added").tag(WalletFilter.Sort.dateAdded)
                        Text("Name").tag(WalletFilter.Sort.name)
                    }
                    .pickerStyle(.inline)
                }
            }
            .inkList()
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") { filter.kind = nil; filter.sort = .validFrom }
                        .disabled(!filter.isFilterSet)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func kindTitle(_ kind: TicketPass.Symbol) -> LocalizedStringKey {
        switch kind {
        case .train: return "Train"
        case .tram: return "Tram"
        case .metro: return "Metro"
        case .bus: return "Bus"
        case .ferry: return "Ferry"
        case .ticket: return "Ticket"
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
            .buttonStyle(.plain)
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

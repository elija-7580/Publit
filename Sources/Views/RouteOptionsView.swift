import SwiftUI

/// Filters for route search: modes, changes, walking, step-free, and the street comparison.
/// Shared by Plan and "Where to now?", kept between launches.
struct RouteOptionsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(TicketStore.self) private var tickets
    @Environment(PassStore.self) private var passes
    @State private var draft = RouteOptions()
    @State private var loaded = false

    /// Area tickets saved in Tickets (by their titles), offered first.
    private var savedTickets: Set<OwnTicket> {
        Set(tickets.tickets.compactMap { OwnTicket.recognise($0.name) } + passes.passes.compactMap { OwnTicket.recognise($0.title) })
    }

    var body: some View {
        NavigationStack {
            Form {
                // Dec 2026: "more to see, less to read". Every option is a tile or a capsule that shows its
                // state at a glance; the long explanations went, smart routing has its own page.
                Section {
                    OptionTileGrid(columns: 4) {
                        ForEach(ModeGroup.allCases) { group in
                            // The last mode cannot be switched off: no mode means no routes.
                            OptionTile(symbol: group.symbol, title: group.title, isOn: draft.modes.allows(group),
                                       locked: draft.modes.isActive && draft.modes.included == [group]) {
                                draft.modes.set(group, on: !draft.modes.allows(group))
                            }
                            .accessibilityIdentifier("routeMode-\(group.rawValue)")
                        }
                    }
                    OptionTileGrid(columns: 2) {
                        OptionTile(symbol: "train.side.rear.car", title: L10n.t("Without long-distance trains"),
                                   isOn: draft.regionalOnly) { draft.regionalOnly.toggle() }
                            .accessibilityIdentifier("routeRegionalOnly")
                        OptionTile(symbol: "bus.doubledecker", title: L10n.t("Without long-distance buses"),
                                   isOn: draft.noCoaches) { draft.noCoaches.toggle() }
                            .accessibilityIdentifier("routeNoCoaches")
                    }
                } header: {
                    Text("Transport modes")
                }

                Section("To the first stop") {
                    OptionTileGrid(columns: 3) {
                        ForEach(FirstMile.allCases) { mile in
                            OptionTile(symbol: mile.symbol, title: mile.summary, isOn: draft.firstMile == mile) {
                                draft.firstMile = mile
                            }
                            .accessibilityIdentifier("firstMile-\(mile.rawValue)")
                        }
                    }
                    .accessibilityIdentifier("routeFirstMile")
                    if draft.firstMile == .car {
                        Label("Park & Ride searches take longer.", systemImage: "hourglass")
                            .font(.footnote).foregroundStyle(.secondary)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }

                Section("Changes") {
                    OptionChoiceRow(values: RouteOptions.transferChoices, selection: $draft.maxTransfers,
                                    title: RouteOptions.transferTitle,
                                    identifier: { "routeTransfers-\($0.map(String.init) ?? "any")" })
                        .accessibilityIdentifier("routeTransfers")
                }

                Section("Walk to and from stops") {
                    OptionChoiceRow(values: RouteOptions.walkChoices, selection: $draft.maxWalkMinutes,
                                    title: { L10n.f("%lld min", $0) },
                                    identifier: { "routeWalk-\($0)" })
                }

                Section {
                    OptionTileGrid(columns: 2) {
                        OptionTile(symbol: "figure.roll", title: L10n.t("Step-free"), isOn: draft.wheelchair) { draft.wheelchair.toggle() }
                            .accessibilityIdentifier("routeStepFree")
                        OptionTile(symbol: "bicycle", title: L10n.t("Bike on board"), isOn: draft.bikeAlong) { draft.bikeAlong.toggle() }
                            .accessibilityIdentifier("routeBikeAlong")
                        OptionTile(symbol: "scooter", title: L10n.t("Shared bikes and e-scooters"), isOn: draft.usesSharing,
                                   locked: draft.carriesOwnBike) { draft.sharing.toggle() }
                            .accessibilityIdentifier("routeSharing")
                        OptionTile(symbol: "car.side", title: L10n.t("Compare with walking, cycling and driving"),
                                   isOn: draft.compareStreetModes) { draft.compareStreetModes.toggle() }
                            .accessibilityIdentifier("compareStreet")
                    }
                }

                Section {
                    NavigationLink {
                        OwnTicketsView(selection: $draft.tickets, saved: savedTickets)
                    } label: {
                        LabeledContent {
                            Text(verbatim: draft.tickets.isEmpty ? L10n.t("None") : OwnTicket.summary(draft.tickets))
                        } label: {
                            Label("My tickets", systemImage: "ticket")
                        }
                    }
                    .accessibilityIdentifier("routeOwnTickets")
                    // The same settings as Settings → Smart routing, one tap away instead of a page of text here.
                    NavigationLink {
                        Form { SmartRoutingSettingsSection() }
                            .inkList()
                            .navigationTitle("Smart routing")
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        Label("Smart routing", systemImage: "sparkles")
                    }
                    .accessibilityIdentifier("routeSmartRouting")
                } footer: {
                    if draft.tickets.isEmpty, let saved = OwnTicket.allCases.first(where: savedTickets.contains) {
                        Text(verbatim: L10n.f("Your %@ is saved in Tickets.", saved.title))
                    }
                }
            }
            .animation(.snappy(duration: 0.22), value: draft)
            .inkList()
            .navigationTitle("Route options")
            .screenTrail("Route options")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") {
                        let compare = draft.compareStreetModes
                        draft = RouteOptions()
                        draft.compareStreetModes = compare
                    }
                    .disabled(draft.isDefault)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("routeOptionsDone")
                }
            }
            .onAppear {
                guard !loaded else { return }
                draft = app.routeOptions
                loaded = true
            }
            // Swiping the sheet down keeps the changes too.
            .onDisappear { if draft != app.routeOptions { app.setRouteOptions(draft) } }
        }
    }
}

/// "Route options" row with the active filters, e.g. "Train, S-Bahn · Direct only".
struct RouteOptionsButton: View {
    /// One small line (Plan): the options are there, but not in the way.
    var compact = false
    /// A tile (`PlanOptionTile`, the release story's picture of the Plan form).
    var tile = false
    /// A chip in the Plan form's options row (`PlanOptionsRow`): the filters themselves when set.
    var chip = false
    @Environment(AppState.self) private var app
    @State private var showing = false

    var body: some View {
        let options = app.routeOptions
        Button { showing = true } label: {
            if chip {
                PlanOptionChip(symbol: options.isDefault ? "slider.horizontal.3" : "line.3.horizontal.decrease.circle.fill",
                               title: options.isDefault ? L10n.t("Route options") : options.summary ?? L10n.t("Route options"),
                               active: !options.isDefault)
            } else if tile {
                PlanOptionTile(symbol: options.isDefault ? "slider.horizontal.3" : "line.3.horizontal.decrease.circle.fill",
                               title: L10n.t("Route options"), value: options.summary ?? L10n.t("All modes"),
                               active: !options.isDefault)
            } else if compact {
                // A soft chip row, like the time chips above it.
                HStack(spacing: 8) {
                    Image(systemName: options.isDefault ? "slider.horizontal.3" : "line.3.horizontal.decrease.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(options.isDefault ? Color.secondary : Color.ink)
                        .accessibilityHidden(true)
                    Text("Route options").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text(verbatim: options.summary ?? L10n.t("All modes"))
                        .font(.subheadline).foregroundStyle(options.isDefault ? Color.secondary : Color.ink)
                        .lineLimit(1)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 40)
                .background(Color.inkFill, in: Capsule())
                .contentShape(Capsule())
            } else {
            HStack(spacing: 10) {
                Image(systemName: options.isDefault ? "slider.horizontal.3" : "line.3.horizontal.decrease.circle.fill")
                    .foregroundStyle(options.isDefault ? Color.secondary : Color.ink)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Route options").foregroundStyle(.primary)
                    Text(verbatim: options.summary ?? L10n.t("All modes"))
                        .font(.footnote).foregroundStyle(options.isDefault ? Color.secondary : Color.ink)
                        .lineLimit(2)
                }
                Spacer()
                if options.activeCount > 0 {
                    Text(verbatim: "\(options.activeCount)")
                        .font(.caption.weight(.bold)).foregroundStyle(Color.onInk)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color.ink, in: Capsule())
                        .accessibilityHidden(true)
                }
            }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("routeOptions")
        .sheet(isPresented: $showing) { RouteOptionsView().environment(\.liveBarInset, 0) }
    }
}

/// Walking, cycling and driving the whole way, next to the best public transport route.
struct StreetComparisonSection: View {
    let comparisons: [StreetComparison]
    /// Fastest public transport route, for "12 min faster".
    let bestTransit: Int?
    let fromName: String
    let toName: String

    var body: some View {
        if !comparisons.isEmpty {
            Section {
                ForEach(comparisons) { c in
                    NavigationLink {
                        ItineraryDetailView(itinerary: c.itinerary, fromName: fromName, toName: toName)
                    } label: { row(c) }
                    .accessibilityIdentifier("compare-\(c.mode)")
                    .contextMenu { openButton(c) }
                    .swipeActions(edge: .trailing) { openButton(c).tint(Color.inkAction) }
                }
            } header: {
                Text("Other ways")
            } footer: {
                if comparisons.contains(where: { $0.mode == "CAR" }) {
                    Text("Driving times are without traffic and parking.")
                }
            }
        }
    }

    /// The same way in Apple Maps (or the app chosen in Settings), with traffic and turn-by-turn.
    @ViewBuilder
    private func openButton(_ c: StreetComparison) -> some View {
        if let start = c.itinerary.legs.first?.from, let end = c.itinerary.legs.last?.to {
            let app = DirectionsApp.current
            Button {
                app.open(end.coordinate, name: toName, mode: DirectionsApp.mode(street: c.mode), from: (start.coordinate, fromName))
            } label: { Label(app.openLabel, systemImage: "arrow.up.forward.app") }
        }
    }

    private func row(_ c: StreetComparison) -> some View {
        HStack(spacing: 12) {
            Image(systemName: ModeStyle.symbol(c.mode))
                .font(.body.weight(.semibold)).foregroundStyle(.secondary)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: ModeStyle.label(c.mode)).font(.subheadline.weight(.semibold))
                if let d = c.distance {
                    Text(verbatim: Fmt.distance(meters: d)).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: Fmt.duration(seconds: c.duration)).font(.subheadline.weight(.semibold).monospacedDigit())
                if let note = Self.difference(c.duration, best: bestTransit) {
                    Text(verbatim: note).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Compared with the fastest public transport route; within 3 minutes counts as the same.
    static func difference(_ seconds: Int, best: Int?) -> String? {
        guard let best else { return nil }
        let diff = seconds - best
        if abs(diff) < 180 { return L10n.t("About as fast") }
        return diff < 0 ? L10n.f("%@ faster", Fmt.duration(seconds: -diff)) : L10n.f("%@ slower", Fmt.duration(seconds: diff))
    }
}

/// Quick choice in the planner: how to get to the first stop. The results then mix
/// variants (walk to the tram, cycle or drive to the train), like other trip planners.
struct FirstMilePicker: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let current = app.routeOptions.firstMile
        VStack(alignment: .leading, spacing: 8) {
            Text("To the first stop")
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                ForEach(FirstMile.allCases) { mode in
                    let selected = mode == current
                    Button {
                        guard !selected else { return }
                        var o = app.routeOptions
                        o.firstMile = mode
                        app.setRouteOptions(o)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: mode.symbol).font(.body.weight(.semibold))
                            Text(verbatim: mode.title)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(selected ? Color.onInk : Color.primary)
                        .background(selected ? Color.ink : Color.inkFill,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text(verbatim: mode.summary))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("firstMile-\(mode.rawValue)")
                }
            }
            if current == .car {
                Text("Park & Ride searches take longer.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Tickets that cover a whole country or region (Deutschlandticket, KlimaTicket, GA …), by country.
struct OwnTicketsView: View {
    @Binding var selection: Set<OwnTicket>
    /// Recognised among the saved tickets.
    let saved: Set<OwnTicket>

    var body: some View {
        List {
            ForEach(OwnTicket.Country.allCases) { country in
                Section(country.title) {
                    ForEach(OwnTicket.tickets(in: country)) { ticket in
                        Button {
                            if selection.contains(ticket) { selection.remove(ticket) } else { selection.insert(ticket) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: ticket.title).foregroundStyle(.primary)
                                    Text(verbatim: saved.contains(ticket) ? L10n.f("%@ · %@", ticket.detail, L10n.t("Saved in Tickets")) : ticket.detail)
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selection.contains(ticket) {
                                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.ink)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.pressableRow)
                        .accessibilityAddTraits(selection.contains(ticket) ? .isSelected : [])
                        .accessibilityIdentifier("ownTicket-\(ticket.rawValue)")
                    }
                }
            }
            Section {
                EmptyView()
            } footer: {
                Text("Publit checks the kind of train and where each ride starts and ends. Tourist and mountain railways, supplements and single exceptions are not included; ask the operator when in doubt.")
            }
        }
        .inkList()
        .navigationTitle("My tickets")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !selection.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button("None") { selection = [] }
                }
            }
        }
    }
}

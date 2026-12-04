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
                Section {
                    ForEach(ModeGroup.allCases) { group in
                        Toggle(isOn: Binding(get: { draft.modes.allows(group) },
                                             set: { draft.modes.set(group, on: $0) })) {
                            Label(group.title, systemImage: group.symbol)
                        }
                        // The last mode cannot be switched off: no mode means no routes.
                        .disabled(draft.modes.isActive && draft.modes.included == [group])
                        .accessibilityIdentifier("routeMode-\(group.rawValue)")
                    }
                    Toggle(isOn: $draft.regionalOnly) {
                        Label("Without long-distance trains", systemImage: "train.side.rear.car")
                    }
                    .accessibilityIdentifier("routeRegionalOnly")
                    Toggle(isOn: $draft.noCoaches) {
                        Label("Without long-distance buses", systemImage: "bus.doubledecker")
                    }
                    .accessibilityIdentifier("routeNoCoaches")
                } header: {
                    Text("Transport modes")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Routes only use the modes that are switched on.")
                        Text("Long-distance trains are high-speed, intercity and night trains (ICE, TGV, Railjet …).")
                        Text("Long-distance buses are coaches between cities (FlixBus, BlaBlaCar …). City and regional buses stay.")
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
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Routes only use rides your tickets cover, e.g. no ICE with the Deutschlandticket.")
                        if draft.tickets.isEmpty, let saved = OwnTicket.allCases.first(where: savedTickets.contains) {
                            Text(verbatim: L10n.f("Your %@ is saved in Tickets.", saved.title))
                        }
                    }
                }

                Section {
                    Picker("To the first stop", selection: $draft.firstMile) {
                        ForEach(FirstMile.allCases) { m in
                            Label(m.summary, systemImage: m.symbol).tag(m)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    .accessibilityIdentifier("routeFirstMile")
                } header: {
                    Text("To the first stop")
                } footer: {
                    Text("Bike & Ride: cycle to a station and park there. Park & Ride: drive to a car park at a station; this search can take up to half a minute. Walking routes stay in the list for comparison; buses, trams and trains are always included.")
                }

                // The same settings as Settings → Smart routing, right where routes are planned.
                SmartRoutingSettingsSection()

                Section("Changes") {
                    Picker("Changes", selection: $draft.maxTransfers) {
                        ForEach(RouteOptions.transferChoices, id: \.self) { n in
                            Text(verbatim: RouteOptions.transferTitle(n)).tag(n)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .accessibilityIdentifier("routeTransfers")
                }

                Section {
                    Picker("Walk to and from stops", selection: $draft.maxWalkMinutes) {
                        ForEach(RouteOptions.walkChoices, id: \.self) { m in
                            Text(verbatim: L10n.f("%lld min", m)).tag(m)
                        }
                    }
                    Toggle(isOn: $draft.wheelchair) {
                        Label("Step-free (wheelchair)", systemImage: "figure.roll")
                    }
                    Toggle(isOn: $draft.sharing) {
                        Label("Shared bikes and e-scooters", systemImage: "scooter")
                    }
                    .accessibilityIdentifier("routeSharing")
                    Toggle(isOn: $draft.bikeAlong) {
                        Label("Bike on board", systemImage: "bicycle")
                    }
                    .accessibilityIdentifier("routeBikeAlong")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Step-free routes avoid stairs where the data allows it. With sharing, routes can start or end on a rented bike or e-scooter; the search takes a little longer.")
                        Text("Bike on board: only rides that let you take your bike, as far as the operators' data says.")
                    }
                }

                Section {
                    Toggle(isOn: $draft.compareStreetModes) {
                        Label("Compare with walking, cycling and driving", systemImage: "car.side")
                    }
                    .accessibilityIdentifier("compareStreet")
                } footer: {
                    Text("Driving times are without traffic and parking.")
                }
            }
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
                        .font(.caption).foregroundStyle(options.isDefault ? Color.secondary : Color.ink)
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
                    Text(verbatim: Fmt.distance(meters: d)).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: Fmt.duration(seconds: c.duration)).font(.subheadline.weight(.semibold).monospacedDigit())
                if let note = Self.difference(c.duration, best: bestTransit) {
                    Text(verbatim: note).font(.caption).foregroundStyle(.secondary)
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
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: mode.summary))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("firstMile-\(mode.rawValue)")
                }
            }
            if current == .car {
                Text("Park & Ride searches take longer.")
                    .font(.caption).foregroundStyle(.secondary)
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
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selection.contains(ticket) {
                                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.ink)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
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

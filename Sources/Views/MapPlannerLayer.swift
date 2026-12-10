// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The planner on the Map tab's map (UI rework step 4, iPhone): From, the stops in between and To with the time and the
/// options in a panel over the top of the map, the routes in a panel at the bottom (`TripPanel`, the planner's own list:
/// `PlanView(part: .results)`), and the routes drawn on the map between the two (`StationMapView`). Opening a route pushes
/// its page, which saves it as a trip as before. It plans with the planner's model (`AppState.plan`), so everything that
/// opens the planner (`AppState.openPlanner`) lands here with its endpoints set. The iPad keeps its panel beside the big map.
struct MapPlannerLayer: View {
    /// The routes found, for the map under the panels.
    let onRoutes: (MapPlannedRoutes) -> Void
    /// How far the top panel reaches down, and how much of the screen the routes panel covers from the bottom.
    let onFrame: (_ top: CGFloat, _ bottom: CGFloat) -> Void
    @Environment(AppState.self) private var app
    @Environment(LocationManager.self) private var location
    @State private var picking: PlanView.PickTarget?
    /// Time and options shown under the places; folded into one line once routes are searched.
    @State private var showsWhen = true
    @State private var formHeight: CGFloat = 0
    @State private var panelTop: CGFloat = 0
    @State private var resolvingVia = false
    @State private var viaMissing: String?

    var body: some View {
        @Bindable var plan = app.plan
        GeometryReader { geo in
            ZStack(alignment: .top) {
                TripPanel(peek: TripPanelMetrics.peek, topGap: formHeight + 12, start: .half,
                          onTop: { top in
                              panelTop = top
                              onFrame(formHeight, max(geo.size.height - top, 0))
                          }) {
                    panelHeader(plan)
                } content: {
                    PlanView(part: .results, onRoutes: onRoutes)
                }
                .ignoresSafeArea(edges: .bottom)
                form(plan)
                    .padding(.horizontal, 10)
                    .padding(.top, 6)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height + 6 } action: { height in
                        formHeight = height
                        onFrame(height, max(geo.size.height - panelTop, 0))
                    }
            }
        }
        .sheet(item: $picking) { target in
            PlaceSearchView(title: target == .from ? "From" : target == .to ? "To" : "Via",
                            allowCurrentLocation: !target.isVia, chooseOnMap: true) { endpoint in
                switch target {
                case .from: app.plan.from = endpoint
                case .to: app.plan.to = endpoint; app.plan.source = .search
                case .via(let index): if case .place(let p) = endpoint { setVia(p, at: index) }
                }
            }
        }
        .onChange(of: app.dismissToken) { picking = nil }
        .onChange(of: plan.searchStarted, initial: true) { _, started in
            withAnimation(.snappy(duration: 0.25)) { showsWhen = !started }
        }
        .onAppear {
            // Plan is for later or now: "Now" here is "depart at" the current time, as on the planner's own screen.
            if plan.timeMode == .now { plan.timeMode = .departAt }
            if plan.date < .now.addingTimeInterval(-60) { plan.date = .now }
        }
    }

    // MARK: - The panel over the map

    private func form(_ plan: PlanModel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                VStack(spacing: 0) {
                    endpointRow(label: "From", endpoint: plan.from, target: .from)
                        .journeyRail(.start)
                        .accessibilityIdentifier("endpoint-from")
                    hairline
                    ForEach(Array(plan.vias.enumerated()), id: \.element.stopId) { index, via in
                        viaRow(index: index, via: via)
                            .journeyRail(.via)
                        hairline
                    }
                    endpointRow(label: "To", endpoint: plan.to, target: .to)
                        .journeyRail(.end)
                        .accessibilityIdentifier("endpoint-to")
                }
                VStack(spacing: 8) {
                    Button { withAnimation(.snappy(duration: 0.25)) { app.mapPlanner = false } } label: {
                        Image(systemName: "xmark")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 36, height: 36)
                            .background(Color.inkFill, in: Circle())
                    }
                    .accessibilityLabel(Text("Close planner"))
                    .accessibilityIdentifier("closeMapPlanner")
                    Button { withAnimation(.snappy(duration: 0.25)) { app.plan.swap() } } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.ink)
                            .frame(width: 36, height: 36)
                            .background(Color.inkFill, in: Circle())
                    }
                    .disabled(plan.to == nil)
                    .accessibilityLabel(Text("Swap"))
                    .accessibilityIdentifier("swapEndpoints")
                }
            }
            .buttonStyle(.borderless)
            .tourTarget(.planEndpoints)
            if showsWhen {
                whenRows(plan)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                summaryRow(plan)
                    .transition(.opacity)
            }
        }
        .padding(12)
        .matteSurface(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .mapShadow()
    }

    private var hairline: some View {
        Rectangle().fill(Color.inkFill).frame(height: 1).journeyRail(.line)
    }

    private func endpointRow(label: LocalizedStringKey, endpoint: Endpoint?, target: PlanView.PickTarget) -> some View {
        Button { picking = target } label: {
            HStack(spacing: 8) {
                Text(label).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    .frame(minWidth: 44, alignment: .leading)
                if let endpoint {
                    if case .currentLocation = endpoint { SignatureDot(size: 9) }
                    Text(endpoint.title).font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                } else {
                    Text("Where to?").foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 42)
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(endpoint?.title ?? L10n.t("not set"))
    }

    /// A stop in between: its name (tap: another one) and the key to remove it. Its stay is set on the planner's own
    /// screen; here it keeps what it has.
    private func viaRow(index: Int, via: PlanVia) -> some View {
        HStack(spacing: 8) {
            Button { picking = .via(index) } label: {
                HStack(spacing: 8) {
                    Text("Via").font(.subheadline).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                        .frame(minWidth: 44, alignment: .leading)
                    Text(verbatim: via.place.name).font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 40)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("viaStation")
            Button { withAnimation(.snappy(duration: 0.25)) { app.plan.removeVia(at: index) } } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Color.inkFill, in: Circle())
            }
            .accessibilityLabel(Text("Remove via"))
            .accessibilityIdentifier("viaRemove")
        }
    }

    /// Depart, arrive or last; the day and time; "Now"; the options; "Add stop" and the search key.
    private func whenRows(_ model: PlanModel) -> some View {
        @Bindable var plan = model
        return VStack(alignment: .leading, spacing: 10) {
            BevelSegmented(selection: $plan.timeMode,
                           options: [(TimeMode.departAt, L10n.t("Depart")), (TimeMode.arriveBy, L10n.t("Arrive")),
                                     (TimeMode.lastConnection, L10n.t("Last"))],
                           large: false)
                .accessibilityLabel(Text("When"))
            HStack(spacing: 10) {
                DatePicker(plan.timeMode == .arriveBy ? L10n.t("Arrive by") : plan.timeMode == .lastConnection ? L10n.t("Day")
                            : L10n.t("Depart at"), selection: $plan.date,
                           displayedComponents: plan.timeMode == .lastConnection ? [.date] : [.date, .hourAndMinute])
                    .labelsHidden()
                    .datePickerStyle(.compact)
                Spacer(minLength: 0)
                Button {
                    plan.date = .now
                    if plan.timeMode == .arriveBy { plan.timeMode = .departAt }
                } label: {
                    ViewThatFits(in: .horizontal) {
                        Label("Now", systemImage: "clock.arrow.circlepath").lineLimit(1).fixedSize()
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .font(.subheadline.weight(.semibold))
                }
                .accessibilityLabel(Text("Now"))
                .buttonStyle(.soft)
                .disabled(plan.timeMode == .departAt && abs(plan.date.timeIntervalSinceNow) < 90)
                .accessibilityIdentifier("planTimeNow")
            }
            PlanOptionsRow(plan: plan)
            HStack(spacing: 8) {
                if plan.canAddVia {
                    Button { picking = .via(nil) } label: {
                        HStack(spacing: 6) {
                            if resolvingVia { ProgressView().controlSize(.small) } else {
                                Image(systemName: "plus").font(.footnote.weight(.bold)).accessibilityHidden(true)
                            }
                            Text("Add stop")
                        }
                    }
                    .buttonStyle(.chip)
                    .disabled(resolvingVia)
                    .accessibilityIdentifier("viaAdd")
                }
                Spacer(minLength: 0)
                Button { search() } label: {
                    Label("Search routes", systemImage: "magnifyingglass")
                }
                .buttonStyle(.ink)
                .disabled(plan.to == nil)
                .accessibilityIdentifier("searchRoutes")
            }
            if let viaMissing {
                Text(verbatim: viaMissing).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    /// Once routes are searched: the time in one line, tap to change it or the options.
    private func summaryRow(_ plan: PlanModel) -> some View {
        Button { withAnimation(.snappy(duration: 0.25)) { showsWhen = true } } label: {
            HStack(spacing: 6) {
                Image(systemName: "clock").font(.footnote.weight(.semibold)).accessibilityHidden(true)
                Text(verbatim: whenText(plan)).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.ink)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mapPlannerWhen")
    }

    /// "Depart 14:05, Wed 10 Dec" in the device's words; the planner reads the time on the origin's clock.
    private func whenText(_ plan: PlanModel) -> String {
        let mode: String
        switch plan.timeMode {
        case .now, .departAt: mode = L10n.t("Depart")
        case .arriveBy: mode = L10n.t("Arrive")
        case .lastConnection: return "\(L10n.t("Last connection")), \(Fmt.dayLabel(plan.date))"
        }
        return "\(mode) \(Fmt.time(plan.date)), \(Fmt.dayLabel(plan.date))"
    }

    // MARK: - The routes panel

    private func panelHeader(_ plan: PlanModel) -> some View {
        HStack {
            Text(plan.searchStarted && plan.to != nil ? LocalizedStringKey("Routes") : LocalizedStringKey("Where to?"))
                .font(.headline)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Actions

    /// Starts the search; again, when the routes are already shown (the planner's model searches when it starts).
    private func search() {
        withAnimation(.snappy(duration: 0.25)) { showsWhen = false }
        if !app.plan.searchStarted { app.plan.searchStarted = true; return }
        Task { await app.plan.search(current: location.coordinate, locationDenied: location.isDenied, silent: true) }
    }

    /// A station is used as it is; another place goes via the nearest stop. `index` nil: a new stop after the others.
    private func setVia(_ place: SavedPlace, at index: Int?) {
        let stay = index.flatMap { app.plan.vias.indices.contains($0) ? app.plan.vias[$0].stayMinutes : nil } ?? 0
        resolvingVia = true
        Task {
            let via = await PlanVia.resolve(place, stay: stay)
            resolvingVia = false
            viaMissing = via == nil ? L10n.f("No station found near “%@”.", place.name) : nil
            guard let via else { return }
            withAnimation(.snappy(duration: 0.25)) {
                if let index { app.plan.replaceVia(at: index, with: via) } else { app.plan.addVia(via) }
            }
        }
    }
}

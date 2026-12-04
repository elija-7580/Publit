// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// Build your own connection, part 5 (#144): a journey laid out section by section. Places in
/// order, between each two how to travel (public transport, on foot, by bike, by car) and which
/// departure, and how long to stay at the places in between (or a set time to leave them). The
/// result is one route that can be started and saved like any other.
///
/// Dec 2026 polish: an itinerary editor on one stroke like the Plan card (ring, small rings, dot),
/// the way to travel as ink chips per section, each place with its arrival and departure, the whole
/// journey at a glance on top (times, duration, the lines on one strip, changes, time at the stops),
/// and every section saying what it waits for.
struct SectionPlanView: View {
    @Environment(LocationManager.self) private var location
    @State private var model: SectionPlanModel
    /// The place being chosen, by its position.
    @State private var picking: StopIndex?
    /// The section whose ways are listed.
    @State private var choosing: StopIndex?
    @State private var shown: BuiltRoute?

    private struct StopIndex: Identifiable { let id: Int }

    init(from: Endpoint?, to: Endpoint?, date: Date = .now) {
        _model = State(initialValue: SectionPlanModel(from: from, to: to, date: date))
    }

    /// A plan laid out beforehand, e.g. around a ticket (#24) or from the Plan form with its stops in between.
    init(model: SectionPlanModel) {
        _model = State(initialValue: model)
    }

    /// Changes when anything that needs a new search changes.
    private var searchKey: String { "\(model.revision)|\(model.isComplete)" }

    var body: some View {
        List {
            // The whole journey first: what the sections add up to, or what is still missing.
            Section {
                journeyCard
            }
            .inkCard()

            Section {
                HStack(spacing: 10) {
                    DatePicker(L10n.t("Depart at"), selection: Binding(get: { model.date }, set: { model.setDate($0) }))
                        .labelsHidden()
                        .datePickerStyle(.compact)
                    Spacer(minLength: 0)
                    Button { model.leavesNow = true; model.setDate(.now) } label: {
                        Label("Now", systemImage: "clock.arrow.circlepath").lineLimit(1).fixedSize()
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.soft)
                    .disabled(model.leavesNow)
                    .accessibilityIdentifier("sectionNow")
                }
            } header: {
                Text("Depart")
            }
            .inkCard()

            Section {
                // One row per place with the section that leaves it, on one stroke, so a place can be held
                // and dragged to another position (or moved with the handles after "Edit").
                ForEach(Array(model.stops.enumerated()), id: \.element.id) { index, stop in
                    VStack(alignment: .leading, spacing: 0) {
                        stopRow(index, stop)
                            .journeyRail(index == 0 ? .start : index == model.stops.count - 1 ? .end : .via)
                        if index < model.sections.count {
                            sectionRow(index, model.sections[index])
                                .journeyRail(.line)
                        }
                    }
                    // Flush rows: the stroke runs on from one place to the next.
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                    .listRowSeparator(.hidden)
                    .deleteDisabled(index == 0 || index == model.stops.count - 1)
                }
                .onMove { offsets, destination in
                    withAnimation(.snappy(duration: 0.25)) { model.moveStops(from: offsets, to: destination) }
                }
                .onDelete { offsets in offsets.sorted(by: >).forEach { model.removeStop(at: $0) } }
                if model.canAddStop {
                    Button { model.addStop(); picking = StopIndex(id: model.stops.count - 2) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus").font(.footnote.weight(.bold)).accessibilityHidden(true)
                            Text("Add a stop in between")
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.chip)
                    .padding(.leading, 24)
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier("addSectionStop")
                }
            } footer: {
                Text("Each section starts when the one before has arrived, plus the time you stay.")
                    + Text(verbatim: " ") + Text("Hold a place and drag it to change the order.")
            }
            .inkCard()
        }
        .inkList()
        .safeAreaInset(edge: .bottom, spacing: 0) { showRouteBar }
        .navigationTitle("Plan in sections")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { EditButton().accessibilityIdentifier("sectionReorder") } }
        .screenTrail("Plan in sections")
        .task {
            // Laid out around a ticket: the final destination is the one place still missing.
            if let missing = model.stops.lastIndex(where: { $0.place == nil }), model.anchor != nil {
                picking = StopIndex(id: missing)
            }
        }
        .task(id: searchKey) {
            guard model.isComplete else { return }
            await model.plan(current: location.coordinate)
        }
        .sheet(item: $picking) { target in
            PlaceSearchView(title: target.id == 0 ? "From" : target.id == model.stops.count - 1 ? "To" : "Stop in between",
                            allowCurrentLocation: true, chooseOnMap: true) { endpoint in
                model.setPlace(endpoint, at: target.id)
            }
        }
        .sheet(item: $choosing) { target in
            NavigationStack {
                SectionChoiceView(section: model.sections[safe: target.id],
                                  from: model.stops[safe: target.id]?.place?.title ?? "",
                                  to: model.stops[safe: target.id + 1]?.place?.title ?? "") { option in
                    model.choose(option, at: target.id)
                }
            }
        }
        .navigationDestination(item: $shown) { route in
            // Changing a ride there would plan through to the destination and drop the places in between.
            ItineraryDetailView(itinerary: route.itinerary, fromName: model.stops.first?.place?.title ?? "",
                                toName: model.stops.last?.place?.title ?? "", allowsLegChange: false)
        }
    }

    // MARK: The journey at a glance

    /// Times and duration, every line on one strip, the changes and the time at the stops; while the
    /// sections are still being found, what is missing or that it is planning.
    @ViewBuilder
    private var journeyCard: some View {
        if let route = model.route, let summary = model.summary {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(Fmt.time(summary.start, tz: route.legs.first?.from.tz)) – \(Fmt.time(summary.end, tz: route.legs.last?.to.tz))")
                        .font(.headline.monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 8)
                    DurationFigure(seconds: summary.duration, size: 22)
                }
                RouteStrip(itinerary: route)
                HStack(spacing: 14) {
                    Label(Fmt.changes(summary.changes), systemImage: "arrow.triangle.swap")
                    if summary.stayed >= 60 {
                        Label(L10n.f("%@ at stops", Fmt.duration(seconds: summary.stayed)), systemImage: "hourglass")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("sectionJourney")
        } else if !model.isComplete {
            Label("Choose a place for each stop.", systemImage: "mappin.and.ellipse")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.vertical, 4)
        } else if model.isLoading {
            HStack(spacing: 10) {
                ProgressView()
                Text("Plan in sections").font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        } else if let blocked = model.sections.firstIndex(where: { $0.state == .failed || $0.state == .empty }) {
            Label(L10n.f("Section %lld has no way yet.", blocked + 1), systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(Color.delay)
                .padding(.vertical, 4)
        } else {
            HStack(spacing: 10) { ProgressView() }.padding(.vertical, 4)
        }
    }

    /// "Show route" with the times, at the bottom while the journey is complete (an inset: the list scrolls clear).
    @ViewBuilder
    private var showRouteBar: some View {
        if let route = model.route {
            Button { shown = BuiltRoute(itinerary: route) } label: {
                HStack {
                    Text("\(Fmt.time(route.startTime, tz: route.legs.first?.from.tz)) – \(Fmt.time(route.endTime, tz: route.legs.last?.to.tz))")
                        .font(.headline.monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Spacer()
                    Label("Show route", systemImage: "arrow.right").labelStyle(.titleAndIcon).font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.ink)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 8)
            .background(Color.ground)
            .accessibilityIdentifier("showSectionRoute")
        }
    }

    // MARK: Rows

    /// A place: its name (tap: another one), and when you get there and leave; places in between also say how
    /// long you stay (or the time you leave) in a compact menu.
    private func stopRow(_ index: Int, _ stop: SectionPlanModel.Stop) -> some View {
        let between = index > 0 && index < model.stops.count - 1
        let arrival = index > 0 ? model.sections[safe: index - 1]?.route?.endTime : nil
        let departure = index < model.sections.count ? model.sections[safe: index]?.route?.startTime : nil
        return HStack(alignment: .center, spacing: 8) {
            Button { picking = StopIndex(id: index) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        if let place = stop.place {
                            if case .currentLocation = place { SignatureDot(size: 9) }
                            Text(place.title).font(.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                        } else {
                            Text(between ? "Where do you stop?" : "Where to?").foregroundStyle(.secondary)
                        }
                    }
                    if let times = Self.timesLine(arrival: arrival, departure: departure) {
                        Text(verbatim: times)
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("sectionStop")
            if between {
                stayControl(index, stop)
            }
        }
        .padding(.vertical, 4)
    }

    /// "10:13 → 10:40" at a place in between, "Leave 10:03" at the start, "Arrive 10:55" at the end.
    private static func timesLine(arrival: Date?, departure: Date?) -> String? {
        switch (arrival, departure) {
        case let (a?, d?): return "\(Fmt.time(a)) → \(Fmt.time(d))"
        case let (a?, nil): return L10n.f("Arrive %@", Fmt.time(a))
        case let (nil, d?): return L10n.f("Leave at %@", Fmt.time(d))
        default: return nil
        }
    }

    /// How long to stay at a place in between, or the time to leave it; and taking the place out.
    @ViewBuilder
    private func stayControl(_ index: Int, _ stop: SectionPlanModel.Stop) -> some View {
        if let leave = stop.leaveAt {
            HStack(spacing: 4) {
                DatePicker(L10n.t("Depart at"), selection: Binding(get: { leave }, set: { model.setLeaveAt($0, at: index) }),
                           displayedComponents: [.hourAndMinute])
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .accessibilityIdentifier("sectionLeaveAt")
                Button { model.setLeaveAt(nil, at: index) } label: {
                    Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        .frame(width: 28, height: 28).background(Color.inkFill, in: Circle())
                        .frame(width: 34, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("Stay after arriving"))
            }
        } else {
            Menu {
                Picker("Stay", selection: Binding(get: { stop.stay }, set: { model.setStay($0, at: index) })) {
                    ForEach(SectionPlanModel.stays, id: \.self) { minutes in
                        Text(minutes == 0 ? L10n.t("No stay") : Fmt.duration(seconds: minutes * 60)).tag(minutes)
                    }
                }
                Button {
                    // From when the section in front arrives (or the stay after it), rounded to the next 5 minutes.
                    let base = model.earliest(for: index) ?? model.date
                    let step: TimeInterval = 300
                    model.setLeaveAt(Date(timeIntervalSince1970: (base.timeIntervalSince1970 / step).rounded(.up) * step), at: index)
                } label: {
                    Label("Set a departure time", systemImage: "clock")
                }
                Divider()
                Button(role: .destructive) { model.removeStop(at: index) } label: {
                    Label("Remove stop", systemImage: "trash")
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "hourglass").font(.caption2.weight(.bold)).accessibilityHidden(true)
                    Text(verbatim: stop.stay == 0 ? L10n.t("No stay") : Fmt.duration(seconds: stop.stay * 60)).lineLimit(1)
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 9)
                .frame(minHeight: 30)
                .background(Color.inkFill, in: Capsule())
                .fixedSize()
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(L10n.f("Stay: %@", Fmt.duration(seconds: stop.stay * 60))))
            .accessibilityIdentifier("sectionStay")
        }
    }

    /// The way between two places: how to travel as four ink chips, then the way found (tap: another
    /// departure), or what the section waits for.
    private func sectionRow(_ index: Int, _ section: SectionPlanModel.Section) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(SectionMode.allCases) { mode in
                    let on = section.mode == mode
                    Button { withAnimation(.snappy(duration: 0.2)) { model.setMode(mode, at: index) } } label: {
                        Image(systemName: mode.symbol)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(on ? Color.onInk : Color.ink)
                            .frame(width: 44, height: 34)
                            .background(on ? Color.ink : Color.inkFill, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.borderless)
                    .disabled(model.anchor?.index == index && mode != .transit)
                    .accessibilityLabel(Text(verbatim: mode.title))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("sectionMode")
            sectionResult(index, section)
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func sectionResult(_ index: Int, _ section: SectionPlanModel.Section) -> some View {
        switch section.state {
        case .idle:
            switch model.waiting(index) {
            case .place?:
                Text("Choose a place for each stop.").font(.footnote).foregroundStyle(.secondary)
            case .sectionBefore?:
                Label("Waiting for the section before.", systemImage: "arrow.up").font(.footnote).foregroundStyle(.secondary)
            case nil:
                Text(verbatim: section.mode.title).font(.footnote).foregroundStyle(.secondary)
            }
        case .loading:
            HStack(spacing: 8) { ProgressView(); Text(verbatim: section.mode.title).font(.footnote).foregroundStyle(.secondary) }
        case .failed:
            HStack {
                Text("This section could not be loaded.").font(.footnote).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Button("Try again") { Task { await model.plan(current: location.coordinate) } }
                    .font(.footnote.weight(.semibold)).buttonStyle(.borderless)
            }
        case .empty:
            Text("No way found for this section. Try another way to travel or another time.")
                .font(.footnote).foregroundStyle(Color.delay)
        case .found:
            if let route = section.route {
                Button { choosing = StopIndex(id: index) } label: {
                    SectionSummary(route: route, mode: section.mode, canChoose: section.options.count > 1)
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .bevelField(radius: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(section.options.count < 2)
                .accessibilityHint(Text("Choose another departure"))
                .accessibilityIdentifier("sectionRoute")
                if model.anchor?.index == index {
                    Label("The ride on your ticket", systemImage: "ticket").font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                // Choose the change point yourself (#10): split the section at a stop of this way.
                let points = model.changePoints(of: index)
                if !points.isEmpty, model.canAddStop {
                    Menu {
                        ForEach(Array(points.prefix(30).enumerated()), id: \.offset) { _, p in
                            Button(p.name) { model.split(index, at: p) }
                        }
                    } label: {
                        Label("Change at…", systemImage: "arrow.triangle.branch").font(.footnote.weight(.semibold))
                            .frame(minHeight: 32)
                    }
                    .accessibilityIdentifier("sectionChangeAt")
                }
            }
        }
    }
}

/// One section's way: times and duration on one line, its lines below. The times and the
/// duration never get cut off, and the lines wrap onto a second row instead of being squeezed
/// into narrow badges one letter wide (feedback on build 98: "F E", "12 h 51 mi").
private struct SectionSummary: View {
    let route: Itinerary
    let mode: SectionMode
    var canChoose = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Fmt.time(route.startTime, tz: route.legs.first?.from.tz)) – \(Fmt.time(route.endTime, tz: route.legs.last?.to.tz))")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                Text(verbatim: Fmt.duration(seconds: route.duration))
                    .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                if canChoose {
                    Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            SectionLines(route: route, mode: mode)
        }
    }
}

/// The lines of a section, or its way on the street. Every ride, wrapping onto more rows.
private struct SectionLines: View {
    let route: Itinerary
    let mode: SectionMode

    var body: some View {
        let rides = route.legs.filter(\.isTransit)
        if rides.isEmpty {
            Label(mode.title, systemImage: mode.symbol).font(.footnote).foregroundStyle(.secondary)
        } else {
            FlowRow(spacing: 4) {
                ForEach(Array(rides.enumerated()), id: \.offset) { i, leg in
                    HStack(spacing: 4) {
                        if i > 0 {
                            Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        LineBadge(leg, compact: true).fixedSize()
                    }
                }
            }
        }
    }
}

/// The ways to travel one section, earliest arrival first.
private struct SectionChoiceView: View {
    let section: SectionPlanModel.Section?
    let from: String
    let to: String
    var onChoose: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let section {
                Section {
                    ForEach(Array(section.options.enumerated()), id: \.offset) { index, option in
                        Button { onChoose(index); dismiss() } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                SectionSummary(route: option, mode: section.mode)
                                if index == section.chosen {
                                    Image(systemName: "checkmark").font(.subheadline.weight(.bold)).foregroundStyle(Color.ink)
                                        .accessibilityLabel(Text("Selected"))
                                }
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("sectionChoice")
                    }
                } header: {
                    Text(verbatim: "\(from) → \(to)")
                } footer: {
                    Text("The sections after this one are planned again from when you arrive.")
                }
                .inkCard()
            }
        }
        .inkList()
        .navigationTitle("Choose a departure")
        .navigationBarTitleDisplayMode(.inline)
        .screenTrail("Section choice")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        }
    }
}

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
///
/// Dec 2026, a full section planner: "Be there by" at any place with the conflict and its fix, nights on
/// the way with day headers, options per section, "Keep this connection", the time to change at each place,
/// earlier and later departures, a place inserted between any two, the way back, and the last plans kept
/// as drafts. The rows live in `SectionPlanStopViews.swift` and `SectionPlanSectionViews.swift`.
struct SectionPlanView: View {
    @AppStorage(TicketPrompts.key) private var showTicketPrompts = true
    @Environment(LocationManager.self) private var location
    @State private var model: SectionPlanModel
    /// The place being chosen, by its position.
    @State private var picking: StopIndex?
    /// The section whose ways are listed.
    @State private var choosing: StopIndex?
    /// The place in between whose stay, times and "Be there by" are being set (`SectionStopSheet`).
    @State private var editing: StopIndex?
    @State private var shown: BuiltRoute?
    @State private var drafts = SectionPlanDrafts.shared

    private struct StopIndex: Identifiable {
        let id: Int
        var insert = false
    }

    init(from: Endpoint?, to: Endpoint?, date: Date = .now) {
        _model = State(initialValue: SectionPlanModel(from: from, to: to, date: date))
    }

    /// A plan laid out beforehand, e.g. around a ticket (#24) or from the Plan form with its stops in between.
    init(model: SectionPlanModel) {
        _model = State(initialValue: model)
    }

    /// Changes when anything that needs a new search changes.
    private var searchKey: String { "\(model.revision)|\(model.isComplete)" }

    private var addStopButton: some View {
        Button { picking = StopIndex(id: model.stops.count - 1, insert: true) } label: {
            Label("Add a stop in between", systemImage: "plus")
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.chip)
        .listRowSeparator(.hidden)
        .accessibilityIdentifier("addSectionStop")
    }

    var body: some View {
        // After the handoff the next stop should not be three route cards below the fold.
        let addAtTop = model.stops.count - 2 >= PlanStops.maxVias
        List {
            // Nothing laid out yet: the plans from before, to open again.
            if model.isBlank, !drafts.drafts.isEmpty {
                draftsSection
            }

            // The whole journey first: what the sections add up to, or what is still missing.
            Section {
                if model.canAddStop && addAtTop { addStopButton }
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
                    stopItem(index, stop)
                        // Flush rows: the stroke runs on from one place to the next.
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                        .listRowSeparator(.hidden)
                        .deleteDisabled(index == 0 || index == model.stops.count - 1)
                }
                .onMove { offsets, destination in
                    withAnimation(.snappy(duration: 0.25)) { model.moveStops(from: offsets, to: destination) }
                }
                .onDelete { offsets in offsets.sorted(by: >).forEach { model.removeStop(at: $0) } }
                if model.canAddStop && !addAtTop {
                    addStopButton.padding(.leading, 24)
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
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { withAnimation(.snappy(duration: 0.25)) { model.reverse() } } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .disabled(model.stops.allSatisfy { $0.place == nil })
                .accessibilityLabel(Text("Reverse journey"))
                .accessibilityIdentifier("sectionReverse")
            }
            ToolbarItem(placement: .topBarTrailing) { EditButton().accessibilityIdentifier("sectionReorder") }
        }
        .screenTrail("Plan in sections")
        .task {
            // Laid out around a ticket: the final destination is the one place still missing.
            if let missing = model.stops.lastIndex(where: { $0.place == nil }), model.anchor != nil {
                picking = StopIndex(id: missing)
            }
        }
        .task(id: searchKey) {
            guard model.isComplete else { return }
            // Dec 2026, "Plan in sections is slow": tapping through stays or times searched once per tap; a
            // short pause lets the last change win (each new change cancels this task before it searches).
            if model.revision > 0 {
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled { return }
            }
            await model.plan { await location.freshCoordinate() }
        }
        // Results, waiting and the bar with "Show route" come and go with a short spring instead of jumping.
        .animation(.snappy(duration: 0.25), value: model.sections.map(\.state))
        .animation(.snappy(duration: 0.25), value: model.route != nil)
        // Kept as a draft while it is more than Plan itself does (`SectionPlanModel.isWorthKeeping`).
        .onChange(of: model.revision) { keepDraft() }
        .onDisappear { keepDraft() }
        .sheet(item: $picking) { target in
            PlaceSearchView(title: target.id == 0 ? "From" : !target.insert && target.id == model.stops.count - 1 ? "To" : "Stop in between",
                            allowCurrentLocation: true, chooseOnMap: true) { endpoint in
                // Cancelling the picker must leave the complete journey and its draft intact.
                if target.insert {
                    guard model.canAddStop else { return }
                    model.insertStop(at: target.id)
                }
                model.setPlace(endpoint, at: target.id)
            }
        }
        .sheet(item: $editing) { target in
            SectionStopSheet(model: model, index: target.id)
        }
        .sheet(item: $choosing) { target in
            NavigationStack {
                SectionChoiceView(model: model, index: target.id,
                                  from: model.stops[safe: target.id]?.place?.title ?? "",
                                  to: model.stops[safe: target.id + 1]?.place?.title ?? "",
                                  current: location.coordinate)
            }
        }
        .navigationDestination(item: $shown) { route in
            // Changing a ride there would plan through to the destination and drop the places in between.
            ItineraryDetailView(itinerary: route.itinerary, fromName: model.stops.first?.place?.title ?? "",
                                toName: model.stops.last?.place?.title ?? "", allowsLegChange: false)
        }
    }

    /// One place with what belongs to it (its set times, what is late, the time to change) and the section
    /// that leaves it, with a day header where that section starts on a new day.
    @ViewBuilder
    private func stopItem(_ index: Int, _ stop: SectionPlanModel.Stop) -> some View {
        let last = index == model.stops.count - 1
        VStack(alignment: .leading, spacing: 0) {
            if index == 0, let day = model.newDay(atSection: 0) {
                SectionDayHeader(day: day).padding(.leading, 24)
            }
            SectionStopRow(model: model, index: index, stop: stop, onPick: { picking = StopIndex(id: index) },
                           onEdit: { editing = StopIndex(id: index) })
                .journeyRail(index == 0 ? .start : last ? .end : .via)
            if last {
                SectionStopDetails(model: model, index: index, stop: stop).padding(.leading, 24)
            } else {
                SectionStopDetails(model: model, index: index, stop: stop).journeyRail(.line)
            }
            if index < model.sections.count {
                if index > 0, let day = model.newDay(atSection: index) {
                    SectionDayHeader(day: day).journeyRail(.line)
                }
                SectionRow(model: model, index: index, section: model.sections[index],
                           onChoose: { choosing = StopIndex(id: index) },
                           onInsert: { picking = StopIndex(id: index + 1, insert: true) })
                    .journeyRail(.line)
            }
        }
    }

    private func keepDraft() {
        guard model.isWorthKeeping else { return }
        drafts.save(model.draft())
    }

    // MARK: Drafts

    /// "Your section plans": the last few, newest first; a tap opens one, a swipe deletes it.
    private var draftsSection: some View {
        Section {
            ForEach(drafts.drafts) { draft in
                Button {
                    withAnimation(.snappy(duration: 0.25)) { model = SectionPlanModel.restore(draft) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: draft.title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        Text(verbatim: Fmt.ago(draft.savedAt))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressableRow)
                .accessibilityIdentifier("sectionDraft")
            }
            .onDelete { offsets in
                let ids = offsets.compactMap { drafts.drafts[safe: $0]?.id }
                ids.forEach { drafts.remove($0) }
            }
        } header: {
            Text("Your section plans")
        }
        .inkCard()
    }

    // MARK: The journey at a glance

    /// Times and duration, every line on one strip, the changes, the time at the stops, the days and the
    /// fare; what does not work (too late somewhere, a kept connection missed); while the sections are
    /// still being found, what is missing or that it is planning.
    @ViewBuilder
    private var journeyCard: some View {
        if let route = model.route, let summary = model.summary {
            VStack(alignment: .leading, spacing: 10) {
                if summary.days > 1 {
                    Text(verbatim: "\(Fmt.dayLabel(summary.start, tz: route.legs.first?.from.tz)) – \(Fmt.dayLabel(summary.end, tz: route.legs.last?.to.tz)) · \(L10n.f("%lld days", summary.days))")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(Fmt.time(summary.start, tz: route.legs.first?.from.tz)) – \(Fmt.time(summary.end, tz: route.legs.last?.to.tz))")
                        .font(.headline.monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 8)
                    if showTicketPrompts, let price = summary.price {
                        Text(verbatim: "≈ " + price.formattedAmount)
                            .font(.footnote.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .layoutPriority(-1)
                            .accessibilityLabel(Text(verbatim: L10n.f("Fare estimate: %@", price.formattedAmount)))
                    }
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
                conflicts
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
        } else if let missed = model.missedSections.first {
            Label(L10n.f("Section %lld: the kept connection can no longer be reached.", missed + 1), systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(Color.delay)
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

    /// What does not work in a complete plan, one line each (the fix is at the place itself).
    @ViewBuilder
    private var conflicts: some View {
        let late = model.lateStops
        let missed = model.missedSections
        if !late.isEmpty || !missed.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(late, id: \.self) { i in
                    Label(L10n.f("Too late at %@", model.stops[safe: i]?.place?.title ?? ""), systemImage: "exclamationmark.triangle")
                }
                ForEach(missed, id: \.self) { i in
                    Label(L10n.f("Section %lld: the kept connection can no longer be reached.", i + 1), systemImage: "exclamationmark.triangle")
                }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.delay)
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
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityIdentifier("showSectionRoute")
            .clearOfLiveBar(fill: .ground)
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// The way between two places of a journey planned in sections (#144): how to travel as four ink chips,
/// this section's own options and a "+" for a place in between; then the way found (tap: another departure),
/// "Keep this connection" and "Change at…", or what the section waits for.
struct SectionRow: View {
    @Environment(LocationManager.self) private var location
    let model: SectionPlanModel
    let index: Int
    let section: SectionPlanModel.Section
    var onChoose: () -> Void
    var onInsert: () -> Void

    var body: some View {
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
                if section.mode == .transit {
                    SectionOptionsMenu(model: model, index: index, options: section.searchOptions)
                }
                if model.canAddStop {
                    Button(action: onInsert) {
                        Image(systemName: "plus")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Color.ink)
                            .frame(width: 30, height: 30)
                            .background(Color.inkFill, in: Circle())
                            .frame(width: 36, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text("Add a stop here"))
                    .accessibilityIdentifier("sectionInsertStop")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("sectionMode")
            if section.mode == .transit, let summary = section.searchOptions.summary {
                Label(summary, systemImage: "slider.horizontal.3")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            result
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var result: some View {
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
            // The same soft field the way found will fill (Dec 2026): it fades in where the spinner was, no jump.
            HStack(spacing: 10) {
                ProgressView()
                Image(systemName: section.mode.symbol).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(verbatim: section.mode.title).font(.footnote).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 40)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .bevelField(radius: 14)
            .transition(.opacity)
        case .failed:
            HStack {
                Text("This section could not be loaded.").font(.footnote).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Button("Try again") { Task { await model.plan { await location.freshCoordinate() } } }
                    .font(.footnote.weight(.semibold)).buttonStyle(.borderless)
            }
        case .empty:
            Text("No way found for this section. Try another way to travel or another time.")
                .font(.footnote).foregroundStyle(Color.delay)
        case .found:
            if let route = section.route {
                Button(action: onChoose) {
                    SectionSummary(route: route, mode: section.mode, canChoose: true, pinned: section.pinned)
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .bevelField(radius: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressableRow)
                .accessibilityHint(Text("Choose another departure"))
                .accessibilityIdentifier("sectionRoute")
                if model.isMissed(index) {
                    HStack(spacing: 8) {
                        Label("This connection can no longer be reached.", systemImage: "exclamationmark.triangle")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.delay)
                        Spacer(minLength: 4)
                        Button("Plan again") { withAnimation(.snappy(duration: 0.2)) { model.planAgain(index) } }
                            .font(.footnote.weight(.semibold)).buttonStyle(.borderless)
                            .accessibilityIdentifier("sectionPlanAgain")
                    }
                }
                if model.anchor?.index == index {
                    Label("The ride on your ticket", systemImage: "ticket").font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 16) {
                    if model.anchor?.index != index {
                        Button { model.setPinned(!section.pinned, at: index) } label: {
                            Label(section.pinned ? L10n.t("Connection kept") : L10n.t("Keep this connection"),
                                  systemImage: section.pinned ? "pin.fill" : "pin")
                                .font(.footnote.weight(.semibold))
                                .frame(minHeight: 32)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityAddTraits(section.pinned ? .isSelected : [])
                        .accessibilityIdentifier("sectionKeep")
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
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

/// This section's own options (`SectionOptions`): without long-distance trains or buses, at most so many
/// changes, step-free, bike on board. The chip is ink while anything is set.
struct SectionOptionsMenu: View {
    let model: SectionPlanModel
    let index: Int
    let options: SectionOptions

    private func binding<T>(_ key: WritableKeyPath<SectionOptions, T>) -> Binding<T> {
        Binding(get: { options[keyPath: key] }, set: { value in
            var changed = options
            changed[keyPath: key] = value
            model.setOptions(changed, at: index)
        })
    }

    var body: some View {
        let on = !options.isDefault
        Menu {
            Toggle(isOn: binding(\.noLongDistanceTrains)) { Text("Without long-distance trains") }
            Toggle(isOn: binding(\.noCoaches)) { Text("Without long-distance buses") }
            Picker("Changes", selection: binding(\.maxTransfers)) {
                ForEach(RouteOptions.transferChoices, id: \.self) { n in
                    Text(verbatim: RouteOptions.transferTitle(n)).tag(n)
                }
            }
            .pickerStyle(.menu)
            Toggle(isOn: binding(\.stepFree)) { Text("Step-free") }
            Toggle(isOn: binding(\.bikeAlong)) { Text("Bike on board") }
            if on {
                Divider()
                Button("Reset") { model.setOptions(SectionOptions(), at: index) }
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.footnote.weight(.bold))
                .foregroundStyle(on ? Color.onInk : Color.ink)
                .frame(width: 30, height: 30)
                .background(on ? Color.ink : Color.inkFill, in: Circle())
                .frame(width: 36, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("Options for this section"))
        .accessibilityValue(Text(verbatim: options.summary ?? ""))
        .accessibilityIdentifier("sectionOptions")
    }
}

/// One section's way: times and duration on one line, its lines below. The times and the
/// duration never get cut off, and the lines wrap onto a second row instead of being squeezed
/// into narrow badges one letter wide (feedback on build 98: "F E", "12 h 51 mi").
struct SectionSummary: View {
    @AppStorage(TicketPrompts.key) private var showTicketPrompts = true
    let route: Itinerary
    let mode: SectionMode
    var canChoose = false
    /// "Keep this connection" is on: a pin before the duration.
    var pinned = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Fmt.time(route.startTime, tz: route.legs.first?.from.tz)) – \(Fmt.time(route.endTime, tz: route.legs.last?.to.tz))")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                if pinned {
                    Image(systemName: "pin.fill").font(.caption.weight(.bold)).foregroundStyle(Color.ink)
                        .accessibilityLabel(Text("Connection kept"))
                }
                if showTicketPrompts, let fare = route.fareEstimate {
                    Text(verbatim: "≈ " + fare.formattedAmount)
                        .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                        .lineLimit(1)
                        .layoutPriority(-1)
                }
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
struct SectionLines: View {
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

/// The ways to travel one section, earliest arrival first, with "Earlier" above and "Later" below to load
/// more departures.
struct SectionChoiceView: View {
    let model: SectionPlanModel
    let index: Int
    let from: String
    let to: String
    /// Stands in for "Current location" in the searches for more departures.
    let current: LatLon?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let section = model.sections[safe: index] {
                Section {
                    moreButton(.earlier, section: section)
                    ForEach(Array(section.options.enumerated()), id: \.offset) { option, route in
                        Button { model.choose(option, at: index); dismiss() } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                SectionSummary(route: route, mode: section.mode)
                                if option == section.chosen {
                                    Image(systemName: "checkmark").font(.subheadline.weight(.bold)).foregroundStyle(Color.ink)
                                        .accessibilityLabel(Text("Selected"))
                                }
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.pressableRow)
                        .accessibilityIdentifier("sectionChoice")
                    }
                    moreButton(.later, section: section)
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

    /// "Earlier" / "Later": more departures of this section, the chosen one stays chosen.
    private func moreButton(_ direction: SectionPlanModel.Direction, section: SectionPlanModel.Section) -> some View {
        Button {
            Task { await model.loadMore(direction, at: index, current: current) }
        } label: {
            HStack(spacing: 6) {
                if section.loadingMore == direction {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: direction == .earlier ? "chevron.up" : "chevron.down")
                        .font(.footnote.weight(.bold)).accessibilityHidden(true)
                }
                Text(verbatim: direction == .earlier ? L10n.t("Earlier") : L10n.t("Later"))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableRow)
        .disabled(section.loadingMore != nil)
        .accessibilityIdentifier(direction == .earlier ? "sectionEarlier" : "sectionLater")
    }
}

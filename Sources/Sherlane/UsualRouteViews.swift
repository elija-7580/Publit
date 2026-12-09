// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Observation
import SwiftUI

// MARK: - Saving a route as a usual route (the route screen)

/// "Save as usual route" at the end of a planned or saved trip. The route is kept on this iPhone (at most 10) and copied to
/// the account when signed in. A walk-only route has no ride to check, so it offers nothing.
struct UsualRouteSaveSection: View {
    let itinerary: Itinerary
    let fromName: String
    let toName: String

    @State private var store = UsualRouteStore.shared
    @State private var editing = false

    private var legs: [SherlaneLeg] { itinerary.legs.map { SherlaneLeg($0, withPath: true) } }

    var body: some View {
        if legs.contains(where: \.isTransit) {
            Section {
                if store.isFull {
                    InlineNotice(text: L10n.t("You can keep up to 10 usual routes. Delete one to save another."),
                                 tint: .secondary, systemImage: "info.circle.fill")
                } else {
                    Button { editing = true } label: {
                        Label("Save as usual route", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.soft)
                    .accessibilityIdentifier("saveUsualRoute")
                }
            } footer: {
                Text("A route you ride again and again: Publit checks it before you leave and tells you what changed.")
            }
            .inkCard()
            .sheet(isPresented: $editing) {
                NavigationStack {
                    UsualRouteEditor(mode: .new(legs: legs, name: "\(fromName) → \(toName)"))
                }
            }
        }
    }
}

// MARK: - The cards on the Saved tab

/// The usual routes as cards, each checked while on screen (`journeys/usual-status` and `fares/price`). A check older than
/// three minutes is asked again; a failed check says so with Try again and is never "no changes".
struct UsualRoutesSection: View {
    @State private var store = UsualRouteStore.shared
    @State private var checks = UsualRouteChecks()

    var body: some View {
        if !store.routes.isEmpty {
            Section {
                // Not a link: the card holds its own Try again. Changes are made from "Edit usual routes" below.
                ForEach(store.routes) { route in
                    UsualRouteCard(route: route, result: checks.results[route.id]) {
                        Task { await checks.check(route, force: true) }
                    }
                    .task(id: route.id) { await checks.check(route, force: false) }
                }
                NavigationLink { UsualRoutesView() } label: {
                    Label("Edit usual routes", systemImage: "slider.horizontal.3")
                }
                .accessibilityIdentifier("usualRoutes")
            } header: {
                Text("Usual routes")
            }
            .inkCard()
        }
    }
}

/// What the card shows after a check.
struct UsualCardResult: Equatable {
    var lines: [UsualStatusLine] = []
    var statusFailed = false
    var priceLines: [String] = []
    /// The price as it is now, when it was checked and nothing changed.
    var priceNow: String?
    var priceFailed = false
    var checkedAt: Date?
    var checking = false
}

/// The cards' checks, kept while the Saved tab lives, so scrolling does not ask again.
@MainActor
@Observable
final class UsualRouteChecks {
    private(set) var results: [String: UsualCardResult] = [:]

    func check(_ route: UsualRoute, force: Bool, now: Date = .now) async {
        var result = results[route.id] ?? UsualCardResult()
        guard !result.checking else { return }
        guard force || result.statusFailed || UsualRouteRules.isStale(result.checkedAt, now: now) else { return }
        result.checking = true
        results[route.id] = result

        // Today, from now to the end of the route's own day (its first ride's zone).
        let zone = route.zone ?? .current
        let to = max(UsualRouteSchedule.endOfLocalDay(now, zone: zone), now.addingTimeInterval(3600))
        async let status = UsualRouteChecker.status(route, now: now, from: now, to: to)
        async let price = UsualRouteChecker.price(route, now: now)
        let (s, p) = await (status, price)

        var next = UsualCardResult()
        next.lines = s.lines
        next.statusFailed = !s.ok
        next.checkedAt = s.ok ? (s.checkedAt ?? now) : nil
        next.priceFailed = !p.ok
        next.priceLines = p.changes.map(UsualRouteRules.priceLine)
        if p.ok, p.changes.isEmpty, let answer = p.answer { next.priceNow = SherlaneMoney.cardLine(answer) }
        results[route.id] = next
    }
}

struct UsualRouteCard: View {
    let route: UsualRoute
    let result: UsualCardResult?
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: route.name).font(.subheadline.weight(.semibold))
            Text(verbatim: route.summary).font(.footnote).foregroundStyle(.secondary)
            Text(verbatim: UsualRouteRules.scheduleSummary(route.schedule)).font(.footnote).foregroundStyle(.secondary)
            if route.schedule?.notify == true, route.zone == nil {
                InlineNotice(text: L10n.t("This route's time zone is not known, so it is not checked before you leave."))
            }
            if let result {
                if result.checking && result.lines.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Checking…").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                ForEach(Array(result.lines.enumerated()), id: \.offset) { _, line in
                    if line.warning {
                        InlineNotice(text: line.text)
                    } else {
                        InlineNotice(text: line.text, tint: .live, systemImage: "checkmark.circle.fill")
                    }
                }
                ForEach(Array(result.priceLines.enumerated()), id: \.offset) { _, line in
                    InlineNotice(text: line, systemImage: "eurosign.circle.fill")
                }
                if let price = result.priceNow {
                    Label { Text(verbatim: price) } icon: { Image(systemName: "ticket") }
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if result.priceFailed {
                    Text("The price could not be checked just now.").font(.footnote).foregroundStyle(.secondary)
                }
                if result.statusFailed {
                    Button(L10n.t("Try again"), action: retry)
                        .buttonStyle(.soft)
                        .accessibilityIdentifier("usualRouteRetry")
                } else if let at = result.checkedAt {
                    Text(verbatim: L10n.f("Checked %@", Fmt.time(at, tz: nil)))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - The list

/// Every usual route: open one to change it, swipe to delete. At most 10.
struct UsualRoutesView: View {
    @State private var store = UsualRouteStore.shared

    var body: some View {
        List {
            if store.routes.isEmpty {
                Section {
                    EmptyState(title: L10n.t("No usual routes yet"), systemImage: "arrow.triangle.2.circlepath",
                               message: L10n.t("Plan a route you ride often and choose Save as usual route at the end of it."))
                }
            } else {
                Section {
                    ForEach(store.routes) { route in
                        NavigationLink { UsualRouteEditor(mode: .edit(route.id)) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: route.name).font(.subheadline.weight(.semibold))
                                Text(verbatim: route.summary).font(.footnote).foregroundStyle(.secondary)
                                Text(verbatim: UsualRouteRules.scheduleSummary(route.schedule))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { indexes in
                        for id in indexes.map({ store.routes[$0].id }) { delete(id) }
                    }
                } footer: {
                    Text(verbatim: L10n.f("%1$lld of %2$lld. Kept on this iPhone; copied to your Sherlane account when you are signed in.",
                                          store.routes.count, UsualRouteRules.limit))
                }
                .inkCard()
            }
        }
        .inkList()
        .navigationTitle("Usual routes")
    }

    private func delete(_ id: String) {
        store.remove(id)
        UsualRouteAlarms.shared.forget(routeId: id)
    }
}

// MARK: - New or edit

/// A usual route's name and schedule: the days, the leave time (on the clock of the first ride's place), how long before
/// to check, and whether to be told. Saving a new route also keeps today's price, which later prices are compared with.
struct UsualRouteEditor: View {
    enum Mode {
        case new(legs: [SherlaneLeg], name: String)
        case edit(String)
    }

    let mode: Mode

    @State private var store = UsualRouteStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var hasSchedule = true
    @State private var days = SherlaneUsualSchedule.weekdays
    @State private var leave = Date()
    @State private var lead = SherlaneUsualSchedule.defaultLead
    @State private var notify = true
    @State private var notificationsOff = false
    @State private var loaded = false
    @State private var confirmDelete = false

    private var legs: [SherlaneLeg] {
        switch mode {
        case .new(let legs, _): return legs
        case .edit(let id): return store.route(id)?.legs ?? []
        }
    }

    /// The leave time's clock: the first ride's zone, else the phone's (said below the picker).
    private var zone: TimeZone { UsualRouteSchedule.zone(of: legs) ?? .current }
    private var zoneKnown: Bool { UsualRouteSchedule.zone(of: legs) != nil }

    private var isNew: Bool { if case .new = mode { return true } else { return false } }
    private var gone: Bool { if case .edit(let id) = mode { return store.route(id) == nil } else { return false } }

    var body: some View {
        Form {
            if gone {
                Section {
                    EmptyState(title: L10n.t("This usual route was deleted"), systemImage: "trash")
                }
            } else {
                form
            }
        }
        .inkList()
        .navigationTitle(isNew ? L10n.t("New usual route") : L10n.t("Usual route"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isNew {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            if !gone {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (hasSchedule && days == 0))
                        .accessibilityIdentifier("usualRouteSave")
                }
            }
        }
        .onAppear(perform: load)
        .confirmationDialog(L10n.t("Delete this usual route?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(L10n.t("Delete"), role: .destructive) {
                if case .edit(let id) = mode {
                    store.remove(id)
                    UsualRouteAlarms.shared.forget(routeId: id)
                }
                dismiss()
            }
        }
    }

    @ViewBuilder
    private var form: some View {
        Section {
            TextField("Name", text: $name)
                .accessibilityIdentifier("usualRouteName")
            Text(verbatim: UsualRouteRules.summary(lineLabels: legs.filter(\.isTransit).map(UsualRouteRules.lineLabel),
                                                   from: legs.first(where: \.isTransit)?.fromStopName ?? legs.first?.fromName,
                                                   to: legs.last(where: \.isTransit)?.toStopName ?? legs.last?.toName))
                .font(.footnote).foregroundStyle(.secondary)
        }
        .inkCard()

        Section {
            Toggle("Repeat on a schedule", isOn: $hasSchedule)
            if hasSchedule {
                UsualDaysPicker(days: $days)
                DatePicker("Leave at", selection: $leave, displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, zone)
                Toggle("Warn me about changes", isOn: $notify)
                    .onChange(of: notify) { _, on in if on { Task { await askPermission() } } }
                if notify {
                    BevelSegmented(selection: $lead, options: SherlaneUsualSchedule.leadChoices.map { ($0, UsualRouteRules.leadText($0)) })
                    if notificationsOff {
                        InlineNotice(text: L10n.t("Notifications are off for Publit. Turn them on in iOS Settings to be warned."))
                    }
                }
            }
        } header: {
            Text("Schedule")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if hasSchedule {
                    if zoneKnown {
                        Text(verbatim: L10n.f("The leave time is on the clock of %@.", zone.identifier))
                    } else {
                        Text("This route's time zone is not known, so it is not checked before you leave.")
                    }
                    if notify {
                        Text("Publit checks the route before you leave and at 20:00 the evening before, and tells you each change once.")
                        Text("On iPhone, checks run when iOS allows, usually near this time.")
                    }
                }
            }
        }
        .inkCard()

        if !isNew {
            Section {
                Button(role: .destructive) { confirmDelete = true } label: {
                    Label("Delete usual route", systemImage: "trash").foregroundStyle(Color.danger)
                }
                .accessibilityIdentifier("usualRouteDelete")
            }
            .inkCard()
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let calendar = UsualRouteSchedule.calendar(zone)
        switch mode {
        case .new(let legs, let defaultName):
            name = defaultName
            let start = legs.first(where: \.isTransit)?.startDate ?? legs.first?.startDate ?? .now
            leave = start
            days = SherlaneUsualSchedule.weekdays
            lead = SherlaneUsualSchedule.defaultLead
            notify = true
        case .edit(let id):
            guard let route = store.route(id) else { return }
            name = route.name
            hasSchedule = route.schedule != nil
            if let schedule = route.schedule {
                days = schedule.days
                lead = schedule.leadMinutes
                notify = schedule.notify
                if let time = schedule.leaveTime,
                   let date = UsualRouteSchedule.wall(time.hour, time.minute, on: .now, calendar) { leave = date }
            } else if let start = route.legs.first(where: \.isTransit)?.startDate {
                leave = start
            }
        }
        if notify { Task { notificationsOff = !(await UsualRouteAlarms.notificationsAllowed()) } }
    }

    private var schedule: SherlaneUsualSchedule? {
        guard hasSchedule else { return nil }
        let parts = UsualRouteSchedule.calendar(zone).dateComponents([.hour, .minute], from: leave)
        return SherlaneUsualSchedule(days: days,
                                     leaveAt: SherlaneUsualSchedule.formatLeaveAt(hour: parts.hour ?? 0, minute: parts.minute ?? 0),
                                     leadMinutes: lead, notify: notify)
    }

    private func save() {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        switch mode {
        case .new(let legs, _):
            let now = Date()
            let route = UsualRoute(id: UUID().uuidString.lowercased(), name: trimmed, legs: legs, schedule: schedule,
                                   priceSnapshot: nil, createdAt: now, updatedAt: now, changedSinceSync: true)
            guard store.add(route) else { dismiss(); return }
            // Today's price, which later checks compare with. Unknown when it fails: then no price change is ever said.
            Task { @MainActor in
                if let answer = try? await SherlaneFares.price(legs) {
                    store.update(route.id) { $0.priceSnapshot = answer }
                }
            }
        case .edit(let id):
            let newSchedule = schedule
            store.update(id) {
                $0.name = trimmed
                $0.schedule = newSchedule
            }
        }
        dismiss()
    }

    private func askPermission() async {
        notificationsOff = !(await UsualRouteAlarms.requestPermission())
    }
}

/// The weekdays as chips, Monday first, with Weekdays and Every day.
struct UsualDaysPicker: View {
    @Binding var days: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(SherlaneUsualSchedule.weekOrder, id: \.self) { weekday in
                    let bit = SherlaneUsualSchedule.bit(forCalendarWeekday: weekday)
                    let on = days & bit != 0
                    Button { days ^= bit } label: {
                        Text(verbatim: Calendar.current.veryShortWeekdaySymbols[weekday - 1])
                            .frame(minWidth: 20)
                    }
                    .buttonStyle(.chip(selected: on))
                    .accessibilityLabel(Text(verbatim: Calendar.current.weekdaySymbols[weekday - 1]))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            HStack(spacing: 6) {
                Button(L10n.t("Weekdays")) { days = SherlaneUsualSchedule.weekdays }
                    .buttonStyle(.chip(selected: days == SherlaneUsualSchedule.weekdays))
                Button(L10n.t("Every day")) { days = SherlaneUsualSchedule.everyDay }
                    .buttonStyle(.chip(selected: days == SherlaneUsualSchedule.everyDay))
            }
            if days == 0 {
                InlineNotice(text: L10n.t("Choose at least one day."))
            }
        }
        .padding(.vertical, 2)
    }
}

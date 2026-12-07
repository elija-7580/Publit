// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// The account's usual routes: the list, each route's schedule and notification switch, and delete. Opening the list checks each
/// route against the map once (`SherlaneUsualStatus`). Creating a usual route is not on this screen yet.
struct SherlaneUsualRoutesView: View {
    @State private var routes: [SherlaneJourney] = []
    @State private var loaded = false
    @State private var message: String?

    var body: some View {
        List {
            if loaded && routes.isEmpty {
                Text(L10n.t("No usual routes yet."))
                    .foregroundStyle(.secondary)
            }
            ForEach(routes) { route in
                NavigationLink {
                    SherlaneUsualRouteEditor(route: route) { Task { await load() } }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(route.name)
                        if let schedule = route.usualSchedule {
                            Text(Self.scheduleText(schedule))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .onDelete { offsets in
                Task { await delete(at: offsets) }
            }
            if let message {
                Text(message).foregroundStyle(.red)
            }
        }
        .navigationTitle(L10n.t("Usual routes"))
        .task { await load() }
    }

    private func load() async {
        do {
            routes = try await SherlaneJourneyService.list(usual: true)
            loaded = true
            message = nil
            for route in routes {
                await check(route)
            }
        } catch {
            message = L10n.t("Couldn't load your usual routes.")
        }
    }

    /// The route's status over the next day; a change is notified once. A failed check says nothing.
    private func check(_ route: SherlaneJourney) async {
        let now = Date()
        guard let request = SherlaneUsualStatus.request(for: route, from: now, to: now.addingTimeInterval(24 * 60 * 60)),
              let reply = try? await SherlaneUsualStatus.check(request) else { return }
        await SherlaneUsualStatus.notifyIfChanged(route: route, reply: reply)
    }

    private func delete(at offsets: IndexSet) async {
        for index in offsets {
            let route = routes[index]
            do {
                try await SherlaneJourneyService.delete(id: route.id)
                await SherlaneUsualNotifier.remove(routeID: route.id)
            } catch {
                message = L10n.t("Couldn't delete this usual route.")
                return
            }
        }
        await load()
    }

    /// "Mon, Wed · 07:30 · checked 60 min before".
    static func scheduleText(_ schedule: SherlaneUsualSchedule) -> String {
        let symbols = Calendar.current.shortWeekdaySymbols
        let names = (0..<7).filter { schedule.days & (1 << $0) != 0 }.map { index -> String in
            // Bit 0 is Monday; Calendar's weekdays run 1 (Sunday) to 7 (Saturday).
            let weekday = index == 6 ? 1 : index + 2
            return symbols[weekday - 1]
        }
        return L10n.f("%@ · %@ · checked %lld min before", names.joined(separator: ", "), schedule.leaveAt, schedule.leadMinutes)
    }
}

/// One usual route's schedule: the weekdays, the leave time, the lead, and whether the phone notifies about changes.
struct SherlaneUsualRouteEditor: View {
    let route: SherlaneJourney
    var onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var days: Int
    @State private var time: Date
    @State private var lead: Int
    @State private var notify: Bool
    @State private var message: String?

    init(route: SherlaneJourney, onSaved: @escaping () -> Void) {
        self.route = route
        self.onSaved = onSaved
        let schedule = route.usualSchedule ?? SherlaneUsualSchedule(days: 31, leaveAt: "08:00", leadMinutes: 60, notify: true)
        _days = State(initialValue: schedule.days)
        _time = State(initialValue: Self.time(from: schedule.leaveAt))
        _lead = State(initialValue: schedule.leadMinutes)
        _notify = State(initialValue: schedule.notify)
    }

    var body: some View {
        Form {
            Section(L10n.t("Days")) {
                ForEach(0..<7, id: \.self) { index in
                    Toggle(Self.dayName(index), isOn: dayBinding(index))
                }
            }
            Section {
                DatePicker(L10n.t("Leave at"), selection: $time, displayedComponents: .hourAndMinute)
                Picker(L10n.t("Check before leaving"), selection: $lead) {
                    ForEach(SherlaneUsualSchedule.leadChoices, id: \.self) { minutes in
                        Text(L10n.f("%lld min", minutes)).tag(minutes)
                    }
                }
                Toggle(L10n.t("Notify me about changes"), isOn: $notify)
            }
            Section {
                Button(L10n.t("Save")) { Task { await save() } }
                if let message {
                    Text(message).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(route.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func dayBinding(_ index: Int) -> Binding<Bool> {
        Binding(
            get: { days & (1 << index) != 0 },
            set: { on in
                if on { days |= (1 << index) } else { days &= ~(1 << index) }
            })
    }

    private func save() async {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        let leaveAt = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        let schedule = SherlaneUsualSchedule(days: days, leaveAt: leaveAt, leadMinutes: lead, notify: notify)
        guard schedule.isValid else {
            message = L10n.t("Choose at least one day.")
            return
        }
        do {
            let updated = try await SherlaneJourneyService.update(
                id: route.id, SherlaneUpdateJourney(name: nil, schedule: schedule, clearSchedule: nil))
            await SherlaneUsualNotifier.reschedule(route: updated, zone: SherlaneJourneySyncRunner.zone(of: route.routeLegs ?? []))
            onSaved()
            dismiss()
        } catch {
            message = L10n.t("Couldn't save this usual route.")
        }
    }

    private static func dayName(_ index: Int) -> String {
        let symbols = Calendar.current.weekdaySymbols
        let weekday = index == 6 ? 1 : index + 2
        return symbols[weekday - 1]
    }

    private static func time(from text: String) -> Date {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        var components = DateComponents()
        components.hour = parts.first ?? 8
        components.minute = parts.count > 1 ? parts[1] : 0
        return Calendar.current.date(from: components) ?? Date()
    }
}

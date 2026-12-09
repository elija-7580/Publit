// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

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
            message = ApiMessages.textOr(for: error, screenGeneric: L10n.t("Couldn't save this usual route."))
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

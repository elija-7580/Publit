// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import SwiftUI

/// "Make this a usual route" for a saved trip: the days it runs, the leave time and the lead before it. The route keeps the
/// trip's legs and no tickets or dates (`SherlaneJourneySyncRunner.saveUsualRoute`). Needs a signed-in account.
struct SherlaneUsualCreateView: View {
    let trip: SavedTrip

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var auth = SherlaneAuth.shared
    /// Monday 1 … Sunday 64, the server's bitmask. Weekdays by default.
    @State private var days = 31
    @State private var hour = 8
    @State private var minute = 0
    @State private var lead = 60
    @State private var notify = true
    @State private var saving = false
    @State private var message: String?

    /// The leave time is a wall clock in the first transit leg's zone, as the server and the phone's checks read it.
    private var zone: TimeZone { SherlaneJourneySyncRunner.zone(of: legs) }
    private var legs: [SherlaneLeg] { trip.itinerary.legs.map { SherlaneLeg($0) } }

    var body: some View {
        Form {
            if !auth.isSignedIn {
                Section {
                    Text("Sign in to make a usual route.").foregroundStyle(.secondary)
                }
            }
            Section {
                ForEach(Self.weekdays, id: \.bit) { weekday in
                    Toggle(weekday.name, isOn: Binding(
                        get: { days & weekday.bit != 0 },
                        set: { on in
                            if on { days |= weekday.bit } else { days &= ~weekday.bit }
                        }))
                }
            } header: {
                Text("Runs on")
            }
            Section {
                Picker(L10n.t("Hour"), selection: $hour) {
                    ForEach(0..<24, id: \.self) { Text(verbatim: String(format: "%02d", $0)).tag($0) }
                }
                Picker(L10n.t("Minute"), selection: $minute) {
                    ForEach(0..<60, id: \.self) { Text(verbatim: String(format: "%02d", $0)).tag($0) }
                }
            } header: {
                Text("Usually leave at")
            } footer: {
                Text(verbatim: L10n.f("Times are in %@, where the trip starts.", zone.identifier))
            }
            Section {
                Picker(L10n.t("Check before leaving"), selection: $lead) {
                    ForEach(SherlaneUsualSchedule.leadChoices, id: \.self) { minutes in
                        Text(verbatim: L10n.f("%lld minutes", minutes)).tag(minutes)
                    }
                }
                Toggle(L10n.t("Notify me of changes"), isOn: $notify)
            } footer: {
                Text("Publit checks the route before you leave and the evening before, and tells you of a change.")
            }
            if let message {
                Section { Text(verbatim: message).foregroundStyle(.red) }
            }
        }
        .navigationTitle(L10n.t("Usual route"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(L10n.t("Cancel")) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.t("Save")) { Task { await save() } }
                    .disabled(saving || !auth.isSignedIn || days == 0)
            }
        }
        .onAppear(perform: setStartTime)
    }

    private struct Weekday {
        let name: String
        let bit: Int
    }

    /// Monday first. The names follow the phone's language; the bit is the server's.
    private static var weekdays: [Weekday] {
        let symbols = Calendar.current.weekdaySymbols
        return (0..<7).map { index in
            // Monday is index 0 and Calendar's weekday 2; Sunday is index 6 and Calendar's weekday 1.
            let calendarWeekday = (index + 1) % 7 + 1
            return Weekday(name: symbols[calendarWeekday - 1], bit: 1 << index)
        }
    }

    /// The pickers start at the trip's own departure, read in its zone.
    private func setStartTime() {
        var calendar = Calendar.current
        calendar.timeZone = zone
        hour = calendar.component(.hour, from: trip.startTime)
        minute = calendar.component(.minute, from: trip.startTime)
    }

    private func save() async {
        let schedule = SherlaneUsualSchedule(days: days, leaveAt: String(format: "%02d:%02d", hour, minute),
                                             leadMinutes: lead, notify: notify)
        guard schedule.isValid else {
            message = L10n.t("Check the days and the time.")
            return
        }
        saving = true
        message = nil
        defer { saving = false }
        do {
            _ = try await SherlaneJourneySyncRunner.saveUsualRoute(name: trip.title, legs: legs, schedule: schedule)
            dismiss()
        } catch {
            message = ApiMessages.text(for: error)
        }
    }
}

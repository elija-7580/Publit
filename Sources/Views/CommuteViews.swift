// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI
import UserNotifications

/// Smart Commute (#444): weekdays, arrival time and notifications for one saved connection.
struct CommuteSheet: View {
    let connection: SavedConnection
    let current: Commute?
    /// Runs first on Save (a suggested commute saves its connection only then, not on Cancel).
    var onSave: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var days: Set<Int>
    @State private var time: Date
    @State private var alerts: Bool

    init(connection: SavedConnection, current: Commute?, proposed: Commute? = nil, onSave: (() -> Void)? = nil) {
        self.connection = connection
        self.current = current
        self.onSave = onSave
        let start = current ?? proposed ?? Commute(weekdays: Commute.workdays, arriveBy: 8 * 60 + 30)
        _days = State(initialValue: start.weekdays)
        _time = State(initialValue: CommuteSchedule.arrival(start, onDayOf: Date()) ?? Date())
        _alerts = State(initialValue: start.alerts)
    }

    private var order: [Int] {
        let cal = Calendar.current
        return (0..<7).map { (cal.firstWeekday - 1 + $0) % 7 + 1 }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: connection.from.name).font(.body.weight(.semibold))
                        Text(verbatim: "→ " + connection.to.name).font(.subheadline).foregroundStyle(.secondary)
                    }
                } footer: {
                    Text(L10n.t("On these days Publit finds the connection that gets you there in time."))
                }
                Section(L10n.t("Days")) {
                    HStack(spacing: 6) {
                        ForEach(order, id: \.self) { d in
                            Button {
                                if days.contains(d) { days.remove(d) } else { days.insert(d) }
                            } label: {
                                Text(verbatim: Calendar.current.veryShortWeekdaySymbols[d - 1])
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.chip(selected: days.contains(d)))
                            .accessibilityLabel(Text(verbatim: Calendar.current.weekdaySymbols[d - 1]))
                            .accessibilityAddTraits(days.contains(d) ? .isSelected : [])
                        }
                    }
                    .accessibilityIdentifier("commuteDays")
                }
                Section {
                    DatePicker(L10n.t("Arrive by"), selection: $time, displayedComponents: .hourAndMinute)
                        .accessibilityIdentifier("commuteTime")
                    Toggle(L10n.t("Notifications"), systemImage: "bell", isOn: $alerts)
                        .accessibilityIdentifier("commuteAlerts")
                } footer: {
                    Text(L10n.t("Up to two hours before, Publit looks for the connection: “Leave at …” ten minutes before you have to go, and a notification when it is late or cancelled. Stays on your device."))
                }
                if current != nil {
                    Section {
                        Button(L10n.t("Remove commute"), role: .destructive) {
                            CommuteStore.shared.set(nil, for: connection.id)
                            CommuteMonitor.cancel(connection.id)
                            dismiss()
                        }
                        .accessibilityIdentifier("commuteRemove")
                    }
                }
            }
            .navigationTitle(L10n.t("Commute"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.t("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("Save")) { save() }
                        .disabled(days.isEmpty)
                        .accessibilityIdentifier("commuteSave")
                }
            }
        }
    }

    private func save() {
        onSave?()
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        let commute = Commute(weekdays: days, arriveBy: (c.hour ?? 8) * 60 + (c.minute ?? 0), alerts: alerts)
        CommuteStore.shared.set(commute, for: connection.id)
        CommuteMonitor.cancel(connection.id)
        dismiss()
        Task {
            if alerts { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
            LineAlertMonitor.scheduleBackgroundCheck()
            await CommuteMonitor.check()
        }
    }
}

/// A regular trip Publit noticed (`CommuteLearning`): "Make this a commute?" with its days and time,
/// and "Not now", which puts it away for good. Two rows, one key each (like the support card).
struct CommuteSuggestionCard: View {
    let suggestion: CommuteLearning.Suggestion
    let open: () -> Void
    let dismiss: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "calendar.badge.clock")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(white: 0.07))
                    .frame(width: 34, height: 34)
                    .background(Color.signature, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("Make this a commute?")).font(.body.weight(.semibold)).foregroundStyle(.primary)
                    Text(verbatim: "\(suggestion.from.name) → \(suggestion.to.name)")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(2)
                    Text(L10n.f("You took it on %lld days, usually arriving by %@. Publit can tell you when to leave and when it is late.",
                                suggestion.trips, CommuteSchedule.arrival(suggestion.commute, onDayOf: Date()).map { Fmt.time($0) } ?? ""))
                        .font(.footnote).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    .padding(.top, 10)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableRow)
        .swipeActions {
            Button(action: dismiss) { Label("Not now", systemImage: "xmark") }
        }
        .accessibilityIdentifier("commuteSuggestion")
        Button(action: dismiss) {
            Text("Not now").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableRow)
        .accessibilityIdentifier("commuteSuggestionHide")
    }
}

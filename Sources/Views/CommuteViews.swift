// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI
import UserNotifications

/// Smart Commute (#444): weekdays, "Arrive by" or "Depart at" with its time, the line you take, notifications and
/// the way back for one saved connection. Shows the connection Publit would pick with these settings.
struct CommuteSheet: View {
    let connection: SavedConnection
    let current: Commute?
    /// Runs first on Save (a suggested commute saves its connection only then, not on Cancel).
    var onSave: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(FavoritesStore.self) private var favorites
    @State private var days: Set<Int>
    @State private var time: Date
    @State private var alerts: Bool
    /// The time is when you leave ("Depart at"), not when you arrive.
    @State private var departs: Bool
    /// The line of the first ride you take; nil = any.
    @State private var line: String?
    /// Lines the connections at that time start with (for the line choice) and the one Publit would take.
    @State private var lines: [String] = []
    @State private var preview: Itinerary?
    @State private var looking = false
    /// The way back: the same days on the reversed connection, by `backTime` (arriving or leaving like the way there).
    @State private var wayBack: Bool
    @State private var backTime: Date
    private let hadWayBack: Bool

    private var back: SavedConnection { SavedConnection(from: connection.to, to: connection.from) }

    init(connection: SavedConnection, current: Commute?, proposed: Commute? = nil, onSave: (() -> Void)? = nil) {
        self.connection = connection
        self.current = current
        self.onSave = onSave
        let start = current ?? proposed ?? Commute(weekdays: Commute.workdays, arriveBy: 8 * 60 + 30)
        _days = State(initialValue: start.weekdays)
        _time = State(initialValue: CommuteSchedule.arrival(start, onDayOf: Date()) ?? Date())
        _alerts = State(initialValue: start.alerts)
        _departs = State(initialValue: start.departs)
        _line = State(initialValue: start.line)
        let existing = CommuteStore.shared.commute(for: SavedConnection(from: connection.to, to: connection.from).id)
        hadWayBack = existing != nil
        _wayBack = State(initialValue: existing != nil)
        let backStart = existing ?? Commute(weekdays: start.weekdays, arriveBy: 17 * 60 + 30)
        _backTime = State(initialValue: CommuteSchedule.arrival(backStart, onDayOf: Date()) ?? Date())
    }

    private var order: [Int] {
        let cal = Calendar.current
        return (0..<7).map { (cal.firstWeekday - 1 + $0) % 7 + 1 }
    }

    private func minutes(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 8) * 60 + (c.minute ?? 0)
    }

    /// The commute as set in the sheet right now.
    private var draft: Commute {
        Commute(weekdays: days, arriveBy: minutes(time), alerts: alerts, departs: departs, line: line)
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
                    Picker(L10n.t("Commute"), selection: $departs) {
                        Text(L10n.t("Arrive by")).tag(false)
                        Text(L10n.t("Depart at")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .accessibilityIdentifier("commuteMode")
                    DatePicker(L10n.t(departs ? "Depart at" : "Arrive by"), selection: $time, displayedComponents: .hourAndMinute)
                        .accessibilityIdentifier("commuteTime")
                    Picker(L10n.t("Line"), selection: $line) {
                        Text(L10n.t("Any line")).tag(String?.none)
                        ForEach(Array(Set(lines + [line].compactMap { $0 })).sorted { a, b in
                            (lines.firstIndex(of: a) ?? .max, a) < (lines.firstIndex(of: b) ?? .max, b)
                        }, id: \.self) { l in
                            Text(verbatim: l).tag(String?.some(l))
                        }
                    }
                    .accessibilityIdentifier("commuteLine")
                    Toggle(L10n.t("Notifications"), systemImage: "bell", isOn: $alerts)
                        .accessibilityIdentifier("commuteAlerts")
                } footer: {
                    Text(L10n.t("Up to two hours before, Publit looks for the connection: “Leave at …” ten minutes before you have to go, and a notification when it is late or cancelled. Stays on your device."))
                }
                // The connection Publit would take with these settings (on the next commute day).
                if let preview {
                    Section {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.f("Leave at %@ for %@", Fmt.time(preview.startTime, tz: preview.legs.first?.from.tz), connection.to.name))
                                .font(.subheadline.weight(.semibold))
                            Text(verbatim: CommuteMonitor.rideText(preview)).font(.footnote).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("commutePreview")
                    }
                } else if looking {
                    Section { ProgressView().frame(maxWidth: .infinity) }
                }
                Section {
                    Toggle(L10n.t("Way back"), systemImage: "arrow.uturn.left", isOn: $wayBack.animation())
                        .accessibilityIdentifier("commuteWayBack")
                    if wayBack {
                        DatePicker(L10n.t(departs ? "Depart at" : "Arrive back by"), selection: $backTime, displayedComponents: .hourAndMinute)
                            .accessibilityIdentifier("commuteBackTime")
                    }
                }
                if current != nil {
                    Section {
                        Button(L10n.t("Remove commute"), role: .destructive) {
                            CommuteStore.shared.set(nil, for: connection.id)
                            CommuteMonitor.cancel(connection.id)
                            // Its way back goes with it.
                            if hadWayBack {
                                CommuteStore.shared.set(nil, for: back.id)
                                CommuteMonitor.cancel(back.id)
                            }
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
            .task(id: "\(departs)|\(minutes(time))|\(days.sorted())") { await look() }
            .onChange(of: line) { _, _ in pickPreview() }
        }
    }

    @State private var found: [Itinerary] = []
    @State private var foundTarget: Date?

    /// One search for the next commute day with these settings (after a short pause, so turning the time
    /// wheel does not search for every minute).
    private func look() async {
        // The last search was for other settings: nothing shown from it any more.
        preview = nil
        found = []
        foundTarget = nil
        looking = false
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled, let target = CommuteSchedule.next(draft, after: .now) else { return }
        looking = true
        // A newer search (other settings) has its own spinner: only this one's end turns it off.
        defer { if !Task.isCancelled { looking = false } }
        let res = try? await PlanBudget.$extra.withValue(true) {
            try await TransitousClient.shared.plan(from: connection.from.coordinate, to: connection.to.coordinate,
                                                   time: target, arriveBy: !departs,
                                                   stops: PlanStops(from: connection.from.stopId, to: connection.to.stopId))
        }
        guard !Task.isCancelled, let routes = res?.itineraries else { return }
        found = routes
        foundTarget = target
        var seen: [String] = []
        for r in routes { if let l = r.firstTransitLeg?.lineName, !l.isEmpty, !seen.contains(l) { seen.append(l) } }
        lines = Array(seen.prefix(8))
        pickPreview()
    }

    private func pickPreview() {
        guard let target = foundTarget else { preview = nil; return }
        preview = CommuteSchedule.best(found, commute: draft, target: target, now: .now)
    }

    private func save() {
        onSave?()
        let commute = draft
        CommuteStore.shared.set(commute, for: connection.id)
        CommuteMonitor.cancel(connection.id)
        // The way back is a commute of its own on the reversed connection (saved with it).
        if wayBack {
            if !favorites.containsConnection(from: back.from, to: back.to) { favorites.toggleConnection(from: back.from, to: back.to) }
            let keepLine = CommuteStore.shared.commute(for: back.id)?.line
            CommuteStore.shared.set(Commute(weekdays: days, arriveBy: minutes(backTime), alerts: alerts, departs: departs, line: keepLine), for: back.id)
            CommuteMonitor.cancel(back.id)
        } else if hadWayBack {
            CommuteStore.shared.set(nil, for: back.id)
            CommuteMonitor.cancel(back.id)
        }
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

/// Smart Commute (#444) on Nearby: the next planned commute (today, or tomorrow from the evening before) with when to
/// leave, its first ride and whether that ride is late or cancelled. Tapping opens the connection, arriving by the
/// commute's time. A card like the notice card (surface, symbol plate); gone once the ride has left.
struct CommuteTodayCard: View {
    let connection: SavedConnection
    let snapshot: CommuteSnapshot
    let open: () -> Void

    private var day: String {
        Calendar.current.isDateInToday(snapshot.target) ? L10n.t("Today") : L10n.t("Tomorrow")
    }

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "calendar.badge.clock")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color(white: 0.07))
                    .frame(width: 34, height: 34)
                    .background(Color.signature, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: L10n.t("Your commute") + " · " + day)
                        .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    Text(L10n.f("Leave at %@ for %@", Fmt.time(snapshot.leave), connection.to.name))
                        .font(.body.weight(.semibold)).foregroundStyle(Color.ink)
                    Text(L10n.f("%@ at %@ from %@, arrive %@.", snapshot.line, Fmt.time(snapshot.departure), snapshot.fromStop,
                                Fmt.time(snapshot.arrival)))
                        .font(.footnote).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if snapshot.toldCancelled {
                        Text(L10n.f("%@ at %@ is cancelled", snapshot.line, Fmt.time(snapshot.scheduledDeparture)))
                            .font(.footnote.weight(.semibold)).foregroundStyle(Color.danger)
                    } else if snapshot.lateMinutes > 0 {
                        Text(L10n.f("%@ is %lld min late", snapshot.line, snapshot.lateMinutes))
                            .font(.footnote.weight(.semibold)).foregroundStyle(Color.delay)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    .padding(.top, 10)
                    .accessibilityHidden(true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("commuteToday")
    }
}

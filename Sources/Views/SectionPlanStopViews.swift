// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// A place of a journey planned in sections (#144): its name (tap: another one), and when you get there and
/// leave; places in between also say how long you stay (or the time you leave, or a night there) in a
/// compact menu; the destination offers "Be there by".
struct SectionStopRow: View {
    let model: SectionPlanModel
    let index: Int
    let stop: SectionPlanModel.Stop
    var onPick: () -> Void

    private var between: Bool { index > 0 && index < model.stops.count - 1 }

    var body: some View {
        let arrival = index > 0 ? model.sections[safe: index - 1]?.route?.endTime : nil
        let departure = index < model.sections.count ? model.sections[safe: index]?.route?.startTime : nil
        HStack(alignment: .center, spacing: 8) {
            Button(action: onPick) {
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
                            .minimumScaleFactor(0.8)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("sectionStop")
            if between {
                stayControl
            } else if index > 0, stop.arriveBy == nil {
                // The destination: "Be there by" (a meeting, a train to catch elsewhere).
                Button { model.setArriveBy(model.suggestedArriveBy(at: index), at: index) } label: {
                    SectionChip(symbol: "flag.checkered", text: L10n.t("Be there by"))
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("sectionArriveBy")
            }
        }
        .padding(.vertical, 4)
    }

    /// "10:13 → 10:40" at a place in between, "Leave at 10:03" at the start, "Arrive 10:55" at the end;
    /// leaving on another day (after a night): "18:05 → Sat 6 Dec, 09:12".
    static func timesLine(arrival: Date?, departure: Date?) -> String? {
        switch (arrival, departure) {
        case let (a?, d?):
            if Fmt.dayOffset(from: a, to: d) != 0 { return "\(Fmt.time(a)) → \(Fmt.dayLabel(d)), \(Fmt.time(d))" }
            return "\(Fmt.time(a)) → \(Fmt.time(d))"
        case let (a?, nil): return L10n.f("Arrive %@", Fmt.time(a))
        case let (nil, d?): return L10n.f("Leave at %@", Fmt.time(d))
        default: return nil
        }
    }

    /// How long to stay at a place in between, the time to leave it or a night there; "Be there by"; and
    /// taking the place out.
    @ViewBuilder
    private var stayControl: some View {
        if let leave = stop.leaveAt, !stop.overnight {
            HStack(spacing: 4) {
                DatePicker(L10n.t("Depart at"), selection: Binding(get: { leave }, set: { model.setLeaveAt($0, at: index) }),
                           displayedComponents: [.hourAndMinute])
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .accessibilityIdentifier("sectionLeaveAt")
                SectionClearButton(label: L10n.t("Stay after arriving")) { model.setLeaveAt(nil, at: index) }
            }
        } else {
            Menu {
                Picker("Stay", selection: Binding(get: { stop.overnight ? -1 : stop.stay }, set: { model.setStay($0, at: index) })) {
                    ForEach(SectionPlanModel.stays, id: \.self) { minutes in
                        Text(minutes == 0 ? L10n.t("No stay") : Fmt.duration(seconds: minutes * 60)).tag(minutes)
                    }
                }
                Button {
                    // From when the section in front arrives (or the stay after it), rounded to the next 5 minutes.
                    let base = model.earliest(for: index) ?? model.date
                    let step: TimeInterval = 300
                    model.setOvernight(false, at: index)
                    model.setLeaveAt(Date(timeIntervalSince1970: (base.timeIntervalSince1970 / step).rounded(.up) * step), at: index)
                } label: {
                    Label("Set a departure time", systemImage: "clock")
                }
                Toggle(isOn: Binding(get: { stop.overnight }, set: { model.setOvernight($0, at: index) })) {
                    Label("Stay overnight", systemImage: "moon.zzz")
                }
                if stop.arriveBy == nil {
                    Button { model.setArriveBy(model.suggestedArriveBy(at: index), at: index) } label: {
                        Label("Be there by", systemImage: "flag.checkered")
                    }
                }
                Divider()
                Button(role: .destructive) { model.removeStop(at: index) } label: {
                    Label("Remove stop", systemImage: "trash")
                }
            } label: {
                if stop.overnight {
                    SectionChip(symbol: "moon.zzz", text: L10n.t("Overnight"))
                } else {
                    SectionChip(symbol: "hourglass", text: stop.stay == 0 ? L10n.t("No stay") : Fmt.duration(seconds: stop.stay * 60))
                }
            }
            .accessibilityLabel(Text(stop.overnight ? L10n.t("Stay overnight") : L10n.f("Stay: %@", Fmt.duration(seconds: stop.stay * 60))))
            .accessibilityIdentifier("sectionStay")
        }
    }
}

/// Under a place, on the stroke: when to go on after a night there, "Be there by" with its time, what is
/// late and how to fix it, and the time to change.
struct SectionStopDetails: View {
    let model: SectionPlanModel
    let index: Int
    let stop: SectionPlanModel.Stop

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if stop.overnight, index > 0, index < model.stops.count - 1 {
                overnightRow
            }
            if let deadline = stop.arriveBy, index > 0 {
                arriveByRow(deadline)
            }
            if let late = model.lateness(at: index), let arrival = model.sections[safe: index - 1]?.route?.endTime {
                lateRow(late: late, arrival: arrival)
            }
            if !stop.overnight, let change = model.change(at: index) {
                changeRow(change)
            }
        }
        .padding(.bottom, 2)
    }

    /// "Overnight" with the day and time it goes on (the next morning unless set).
    private var overnightRow: some View {
        let on = stop.leaveAt ?? model.earliest(for: index)
            ?? SectionPlanModel.nextMorning(after: model.sections[safe: index - 1]?.route?.endTime ?? model.date, timeZone: model.timeZone)
        return HStack(spacing: 6) {
            Image(systemName: "moon.zzz").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text("Overnight").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 4)
            DatePicker(L10n.t("Depart at"), selection: Binding(get: { on }, set: { model.setLeaveAt($0, at: index) }),
                       displayedComponents: [.date, .hourAndMinute])
                .labelsHidden()
                .datePickerStyle(.compact)
                .accessibilityIdentifier("sectionOvernightLeave")
            SectionClearButton(label: L10n.t("Stay after arriving")) { model.setOvernight(false, at: index) }
        }
    }

    /// "Be there by" and its time; the day too when the journey is not on one day.
    private func arriveByRow(_ deadline: Date) -> some View {
        let otherDay = Fmt.dayOffset(from: model.date, to: deadline) != 0 || (model.summary?.days ?? 1) > 1
        return HStack(spacing: 6) {
            Image(systemName: "flag.checkered").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text("Be there by").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 4)
            DatePicker(L10n.t("Be there by"), selection: Binding(get: { deadline }, set: { model.setArriveBy($0, at: index) }),
                       displayedComponents: otherDay ? [.date, .hourAndMinute] : [.hourAndMinute])
                .labelsHidden()
                .datePickerStyle(.compact)
                .accessibilityIdentifier("sectionArriveByTime")
            SectionClearButton(label: L10n.t("Remove arrival time")) { model.setArriveBy(nil, at: index) }
        }
    }

    /// "Arrives 10:12, 12 min too late" and what fixes it.
    private func lateRow(late: Int, arrival: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(L10n.f("Arrives %@, %@ too late", Fmt.time(arrival), Fmt.duration(seconds: late)), systemImage: "exclamationmark.triangle")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.delay)
            if let fix = model.fix(forLateArrivalAt: index) {
                Button { withAnimation(.snappy(duration: 0.2)) { model.apply(fix) } } label: {
                    Text(verbatim: Self.title(of: fix, model: model)).font(.footnote.weight(.semibold))
                        .frame(minHeight: 32)
                }
                .buttonStyle(.chip)
                .accessibilityIdentifier("sectionFixLate")
            } else {
                Text("Not possible in time from here. Start earlier or stay shorter.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    static func title(of fix: SectionPlanModel.Fix, model: SectionPlanModel) -> String {
        switch fix {
        case .startEarlier(let start):
            return L10n.f("Leave at %@", Fmt.time(start))
        case let .leaveEarlier(stop, time):
            return L10n.f("Leave %@ at %@", model.stops[safe: stop]?.place?.title ?? "", Fmt.time(time))
        }
    }

    /// "12 min to change", "30 min here" with a stay, or "Only 2 min to change" in the delay colour.
    @ViewBuilder
    private func changeRow(_ change: SectionPlanModel.Change) -> some View {
        let time = Fmt.duration(seconds: max(0, change.buffer))
        if change.isTight {
            Label(L10n.f("Only %@ to change", time), systemImage: "exclamationmark.triangle")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.delay)
                .accessibilityIdentifier("sectionChangeTight")
        } else {
            Label(stop.stay == 0 && stop.leaveAt == nil ? L10n.f("%@ to change", time) : L10n.f("%@ here", time),
                  systemImage: stop.stay == 0 && stop.leaveAt == nil ? "arrow.triangle.swap" : "hourglass")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

/// "Sat 6 Dec" above the part of a journey over several days that starts that day.
struct SectionDayHeader: View {
    let day: Date

    var body: some View {
        Text(verbatim: Fmt.dayLabel(day))
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(nil)
            .padding(.top, 8)
            .padding(.bottom, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A small ink capsule with a symbol and a word (stay, night, "Be there by"), 44 pt tall to tap.
struct SectionChip: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.caption2.weight(.bold)).accessibilityHidden(true)
            Text(verbatim: text).lineLimit(1)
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
}

/// The small x next to a time that takes it away again.
struct SectionClearButton: View {
    let label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                .frame(width: 28, height: 28).background(Color.inkFill, in: Circle())
                .frame(width: 34, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(verbatim: label))
    }
}

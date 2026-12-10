// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import SwiftUI

/// How full a vehicle is or usually is, from the map's `crowding`: "Few seats free (ZET's live data)" or "Usually very full
/// at this hour (14 of 20 days, ZET)". Never a percentage. Nothing is drawn for an unknown level or a Usual without its day
/// counts. Live says when it was read, in the viewer's zone (an event time). The one building block for crowding (Android
/// `CrowdingLine`).
struct CrowdingRow: View {
    let crowding: MapCrowding

    private var symbol: String {
        switch RideWords.crowdingSeverity(crowding.level) {
        case 0: return "person.fill"
        case 1: return "person.2.fill"
        default: return "person.3.fill"
        }
    }

    private var tint: Color {
        switch RideWords.crowdingSeverity(crowding.level) {
        case 0: return .live
        case 1: return .delay
        default: return .danger
        }
    }

    var body: some View {
        if let text = RideWords.crowding(crowding) {
            VStack(alignment: .leading, spacing: 1) {
                Label(text, systemImage: symbol)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(tint)
                    .fixedSize(horizontal: false, vertical: true)
                if crowding.isLive, let asOf = crowding.asOf {
                    Text(L10n.f("As of %@", Fmt.time(asOf)))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("crowding")
        }
    }
}

/// The small "AI" mark beside anything an AI reading of a notice made.
struct AiBadge: View {
    var body: some View {
        Text(RideWords.aiBadge)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(Capsule().strokeBorder(Color.delay, lineWidth: 1))
            .foregroundStyle(Color.delay)
            .accessibilityLabel(Text(RideWords.aiWarning))
    }
}

/// One note about a ride: an AI-made alert or an AI reading of an agency's notice (with the AI badge, "Read by AI and may be
/// wrong", the notice's own words and "From this notice", as the MAUI app showed them), a general warning or our own live
/// observation.
struct RideNoteRow: View {
    let note: RideNote
    /// Lines of the note's text shown at most (a long agency notice on a board); nil shows all.
    var textLimit: Int? = nil
    /// "All notices from <agency>" under an AI reading that names its agency; off where the agency's link is already shown.
    var showsAgencyLink = true
    /// An agency's own notice shows its title, day and page, and its text opens on a tap of the title (stop boards, as the MAUI
    /// app did); an AI reading always shows in full.
    var foldsText = false
    @State private var open = false

    private var folds: Bool {
        foldsText && note.kind == RideNote.notice
            && (!note.text.isEmpty || !(note.periods ?? []).isEmpty || !(note.trips ?? []).isEmpty)
    }
    private var shows: Bool { !folds || open }

    /// The notice's printed day in the phone's format; it is a calendar day, so it is read and written in UTC (no shift).
    static func noticeDay(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let reader = DateFormatter()
        reader.locale = Locale(identifier: "en_US_POSIX")
        reader.timeZone = TimeZone(identifier: "UTC")
        reader.dateFormat = "yyyy-MM-dd"
        guard let day = reader.date(from: raw) else { return nil }
        let writer = DateFormatter()
        writer.timeZone = TimeZone(identifier: "UTC")
        writer.dateStyle = .medium
        writer.timeStyle = .none
        return writer.string(from: day)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if note.ai { AiBadge() }
                Text(note.title).font(.footnote.weight(.semibold))
                    .foregroundStyle(note.kind == RideNote.observation ? Color.secondary : Color.delay)
                    .fixedSize(horizontal: false, vertical: true)
                if folds {
                    Spacer(minLength: 4)
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { if folds { open.toggle() } }
            if let level = RideWords.noticeLevel(note.level), note.kind != RideNote.warning {
                Text(level).font(.caption).foregroundStyle(.secondary)
            }
            if note.ai {
                Text(RideWords.aiWarning(note, formattedDate: Self.noticeDay(note.date)))
                    .font(.caption).foregroundStyle(.secondary)
            } else if note.kind == RideNote.notice, let day = Self.noticeDay(note.date) {
                Text(RideWords.published(day)).font(.caption).foregroundStyle(.secondary)
            }
            if shows, !note.text.isEmpty {
                Text(note.text).font(.footnote).foregroundStyle(.secondary)
                    .lineLimit(folds ? nil : textLimit)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array((shows ? note.periods ?? [] : []).enumerated()), id: \.offset) { _, p in
                Label(RideWords.periodText(p, zone: note.timeZone), systemImage: "calendar")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array((shows ? note.trips ?? [] : []).enumerated()), id: \.offset) { _, t in
                Label(RideWords.noticeTrip(t, time: RideWords.tripTime(t)), systemImage: "plus.circle")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let effects = RideWords.readEffects(note.effects) {
                // What an AI read from the agency's own notice: marked as the AI's, never as the agency's words.
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    AiBadge()
                    VStack(alignment: .leading, spacing: 1) {
                        Text(effects).font(.caption.weight(.semibold)).foregroundStyle(Color.delay)
                        Text(RideWords.aiWarning).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            // The source: an agency for its own alerts, the kind of event for a general warning (AI-made or not).
            if !note.ai || note.kind == RideNote.warning, let source = note.source, !source.isEmpty {
                Text(source).font(.caption).foregroundStyle(.secondary)
            }
            if let link = RideWords.safeLink(note.url) {
                Link(destination: link) {
                    Label(RideWords.fromNotice, systemImage: "arrow.up.right.square")
                        .font(.footnote.weight(.semibold))
                }
            }
            if showsAgencyLink, note.kind == RideNote.reading, let id = note.operatorGlobalId, let agency = note.source {
                AgencyNoticesLink(operatorGlobalId: id, name: agency)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A ride's facts beyond its times: cancelled or reduced (AI-made ones with the badge), skipped stops, an assumed date, old
/// live data, the usual habit of the line, and the notes. Empty when the map said nothing. Android `RideFactsBlock`.
struct RideFactsBlock: View {
    let facts: LegFacts?
    var habit: LegDelayFact? = nil

    var body: some View {
        let lines = facts.map(RideWords.legFacts) ?? []
        let habits = habit.map(RideWords.habit) ?? []
        let notes = facts?.notes ?? []
        if !lines.isEmpty || !habits.isEmpty || !notes.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(lines, id: \.self) { line in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            if line.ai { AiBadge() }
                            Text(line.text).font(.footnote.weight(.semibold)).foregroundStyle(Color.delay)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if line.ai {
                            Text(RideWords.aiWarning).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                ForEach(habits, id: \.self) { line in
                    Text(line).font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(notes, id: \.self) { note in RideNoteRow(note: note) }
            }
            .accessibilityIdentifier("rideFacts")
        }
    }
}

/// The short form on a board row: the state lines only (AI-made ones with the badge) and the AI notes' titles with their
/// warning; the whole notes are on the trip screen.
struct RideFactsCompact: View {
    let facts: LegFacts?

    var body: some View {
        if let facts, !facts.isEmpty {
            let lines = RideWords.legFacts(facts)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(lines, id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        if line.ai { AiBadge() }
                        Text(line.text).font(.caption.weight(.semibold)).foregroundStyle(Color.delay).lineLimit(2)
                    }
                }
                ForEach(facts.notes.filter(\.ai), id: \.self) { note in
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        AiBadge()
                        Text(note.title).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                if lines.contains(where: \.ai) || facts.notes.contains(where: \.ai) {
                    Text(RideWords.aiWarning).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// The map's reliability read of a route in the route details: its badge (only when the read is actionable; NoData reads
/// "Not enough history yet"), the reasons and the leave-earlier minutes, from recorded live data. Android `ReliabilityCard`.
struct ReliabilitySection: View {
    let reliability: DelayFacts

    private var tint: Color {
        switch reliability.badge {
        case "Reliable": return .live
        case "Risky": return .danger
        case "UsuallyOk": return .delay
        default: return .secondary
        }
    }

    var body: some View {
        if let badge = RideWords.badge(reliability) {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(badge).font(.subheadline.weight(.semibold)).foregroundStyle(tint)
                    ForEach(RideWords.reasons(reliability), id: \.self) { reason in
                        Text(reason).font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(L10n.t("From recorded live data")).font(.caption2).foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("reliability")
            }
        }
    }
}

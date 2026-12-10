// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// How full a vehicle is (`kind` "Live") or usually is at this stop and hour (`kind` "Usual"), as the map's `crowding` gives it
/// (Android `MapCrowding`). `level` is ManySeats, FewSeats, StandingRoom, Full or NotTakingPassengers, kept as the server's word
/// so a new value never breaks reading (it is then not shown). Live names its feed and when it was read; Usual names the recorded
/// days behind it. No percentage exists here: the server sends none and the app shows none.
struct MapCrowding: Codable, Hashable, Sendable {
    static let live = "Live"
    static let usual = "Usual"

    let kind: String
    let level: String
    var sourceName: String = ""
    var asOf: Date? = nil
    var dayKind: String? = nil
    var localHour: Int? = nil
    var timeZone: String? = nil
    var daysRecorded: Int? = nil
    var daysWithLevel: Int? = nil
    var lookbackDays: Int? = nil

    var isLive: Bool { kind == Self.live }
    var isUsual: Bool { kind == Self.usual }
}

/// Something said about a ride that is not a time: an operator's alert, an AI reading of a notice, a general warning or our own
/// live-data observation. `ai` is set when an AI reading made it: it is then always shown with the AI badge, the warning and,
/// where there is one, the https link `url` ("From this notice").
struct RideNote: Codable, Hashable, Sendable {
    static let alert = "alert"
    static let reading = "reading"
    static let warning = "warning"
    static let observation = "observation"
    /// An agency's own notice from its website, as the agency wrote it (`stations/{id}/notices`, `operator-notices`).
    static let notice = "notice"

    let kind: String
    let title: String
    var text: String = ""
    var ai: Bool = false
    var url: String? = nil
    var source: String? = nil
    /// The notice's printed day (`yyyy-MM-dd`) of a reading, or the day an agency's notice was published.
    var date: String? = nil
    /// Where the notice applies (`level`: trip, stop, line, mode, agency, network or general); nil when not said.
    var level: String? = nil
    /// Whose notice it is (`operatorGlobalId`), so the agency's notice list can be opened; nil when not known.
    var operatorGlobalId: String? = nil
    /// When an AI reading says it is in force; a period without an end is open ("from …"). Nil or empty when none is given.
    var periods: [NoticePeriod]? = nil
    /// The zone the periods are read in (the agency's); nil when not known, then they are shown in UTC and say so.
    var timeZone: String? = nil
    /// The trips a notice adds, as its AI reading gives them (`trips`).
    var trips: [NoticeTrip]? = nil
    /// What the AI read from an agency's notice (`readEffects`). Empty means not read, never "no effect".
    var effects: [String]? = nil
}

/// One period an AI reading of a notice gives (`periods`, or `openFrom` with no end). Instants; `allDay` periods show dates only.
struct NoticePeriod: Codable, Hashable, Sendable {
    let start: Date
    var end: Date? = nil
    var allDay: Bool = false
}

/// A trip a notice adds, as its AI reading gives it (`trips[]`), seen from the stop asked about. `departure` is nil when the
/// notice gives no time there (`hereTimeGiven` false): it is then said as "time not given", never filled in.
struct NoticeTrip: Codable, Hashable, Sendable {
    let line: String
    var headsign: String? = nil
    var stopName: String? = nil
    var departure: Date? = nil
    var timeGiven: Bool = false
    var timeZone: String? = nil
    /// How many more days the notice adds this trip on.
    var moreDays: Int = 0
}

/// One agency's notices at a station or in its own list (`AgencyNoticesResponse`): its own website notices (`notices`, as the
/// agency wrote them) and the AI readings that name this station (`readings`). A stale source says so; a source whose text is
/// off says how many notices are only in the agency's own list.
struct NoticeGroup: Hashable, Sendable, Identifiable {
    var id: String { operatorGlobalId + "|" + sourceName }
    let operatorGlobalId: String
    let operatorName: String
    var operatorUnnamed = false
    /// The host the notices were read from, e.g. `zet.hr`.
    var sourceName = ""
    var isStale = false
    var credit: String? = nil
    var textHidden = false
    var hiddenNoticeCount = 0
    var notices: [RideNote] = []
    var readings: [RideNote] = []

    /// Nothing to say: no notice, no reading, not stale and nothing hidden. Such a group is not shown.
    var isEmpty: Bool { notices.isEmpty && readings.isEmpty && !isStale && hiddenNoticeCount == 0 }
}

/// An agency's whole notice list (`operator-notices/{operatorGlobalId}`). `hasSource` false means its notices are not read,
/// which is not "no notices"; `truncated` means only the newest are listed.
struct AgencyNoticeList: Hashable, Sendable {
    let operatorGlobalId: String
    let operatorName: String
    var officialName = ""
    var hasSource = false
    var truncated = false
    var groups: [NoticeGroup] = []
}

/// What the map says about one ride beyond its times (from `journeys/status` for a planned or saved leg, from the vehicle's trip for
/// a ride opened from the map). Every field is a fact the answer gave; an absent one is false or empty, never assumed.
struct LegFacts: Codable, Hashable, Sendable {
    var cancelReason: String? = nil
    var cancelByAi = false
    var reduced = false
    var reducedByAi = false
    var skippedAtBoard = false
    var skippedAtAlight = false
    var skipByAi = false
    /// TimetableOnly, Live, NotSeenRunning or LiveOnly (`journeys/status`); nil when not said.
    var liveState: String? = nil
    /// When the live estimate was made: an event time, shown in the viewer's zone.
    var liveAsOf: Date? = nil
    var dateAssumed = false
    var daysUnconfirmed = false
    var realtimeExpired = false
    var skippedStops: [String] = []
    var skippedStopsByAi: [String] = []
    var alertsNotLoaded = false
    var notes: [RideNote] = []

    var isEmpty: Bool { self == LegFacts() }
}

/// A planned leg's habit from the map's recorded history (`reliability.legs`). `legIndex` is the itinerary's leg index.
struct LegDelayFact: Codable, Hashable, Sendable {
    let legIndex: Int
    var delay: String? = nil
    var minutesLow: Int? = nil
    var minutesHigh: Int? = nil
    var observations: Int? = nil
    var notRunOneIn: Int? = nil
    var cancelledOneIn: Int? = nil
    var notable = false
    var state = "Habit"
    var basis = ""
    var delayBasis: String? = nil
    var routeShortName: String? = nil
    var operatorName: String? = nil
    var operatorUnnamed = false
}

/// One change between two rides as the map read it from recorded runs (`reliability.transfers`), by itinerary leg index. Only
/// `state` Read has `atLeastPercent`, a floored lower bound; Frequent has `headwayMinutes`; NoHistory and DelayNotMeasured have
/// no chance. The counts are recorded runs, never predictions.
struct TransferFact: Codable, Hashable, Sendable {
    let fromLeg: Int
    let toLeg: Int
    let state: String
    var stopName: String? = nil
    var atLeastPercent: Int? = nil
    var risky = false
    var basis = ""
    var headwayMinutes: Int? = nil
    var inboundRoute: String? = nil
    var outboundRoute: String? = nil
    var inboundOperator: String? = nil
    var outboundOperator: String? = nil
    var inboundLateMinutes: Int? = nil
    var inboundLateCount: Int? = nil
    var inboundTotal: Int? = nil
    var outboundEarlyCount: Int? = nil
    var outboundTotal: Int? = nil
}

/// One reason behind the reliability badge; `legIndex` is the itinerary's leg it names.
struct ReliabilityReason: Codable, Hashable, Sendable {
    let kind: String
    var legIndex: Int? = nil
    var routeShortName: String? = nil
    var operatorName: String? = nil
    var operatorUnnamed = false
    var stopName: String? = nil
    var percent: Int? = nil
    var minutes: Int? = nil
    var basis = ""
}

/// The reliability read of a route (`journeys/status` → `reliability`). `badge` is "Reliable", "UsuallyOk", "Risky" or "NoData";
/// `actionable` false means no badge and no reasons are shown (the server's one decision). The journey chance is never read.
struct DelayFacts: Codable, Hashable, Sendable {
    var badge: String? = nil
    var legs: [LegDelayFact] = []
    var actionable = false
    var leaveEarlierSeconds: Int? = nil
    var firstLegHeadwayMinutes: Int? = nil
    var reasons: [ReliabilityReason] = []
    var transfers: [TransferFact] = []

    /// The recorded facts of the change into leg `toLeg`, if the map read one.
    func transfer(into toLeg: Int) -> TransferFact? { transfers.first { $0.toLeg == toLeg } }
    func habit(of legIndex: Int) -> LegDelayFact? { legs.first { $0.legIndex == legIndex } }
}

/// The words for the map's facts, the same on both apps (Android `RideWords`). Every sentence names its source; absence reads as
/// absence ("Not enough history yet"), never as a guess.
enum RideWords {
    // MARK: Crowding

    static func crowdingLevel(_ level: String) -> String? {
        switch level {
        case "ManySeats": return L10n.t("Many seats free")
        case "FewSeats": return L10n.t("Few seats free")
        case "StandingRoom": return L10n.t("Standing room only")
        case "Full": return L10n.t("Very full")
        case "NotTakingPassengers": return L10n.t("Not taking passengers")
        default: return nil
        }
    }

    /// "Few seats free (ZET's live data)" for Live, "Usually few seats free at this hour (12 of 20 days, ZET)" for Usual. Nil for an
    /// unknown level or a Usual without its day counts: nothing is said then.
    static func crowding(_ c: MapCrowding) -> String? {
        let source = c.sourceName.isEmpty ? L10n.t("the operator") : c.sourceName
        if c.isLive {
            guard let label = crowdingLevel(c.level) else { return nil }
            return L10n.f("%1$@ (%2$@'s live data)", label, source)
        }
        guard c.isUsual, let with = c.daysWithLevel, let recorded = c.daysRecorded, recorded > 0 else { return nil }
        let key: String
        switch c.level {
        case "ManySeats": key = "Usually many seats free at this hour (%1$lld of %2$lld days, %3$@)"
        case "FewSeats": key = "Usually few seats free at this hour (%1$lld of %2$lld days, %3$@)"
        case "StandingRoom": key = "Usually standing room only at this hour (%1$lld of %2$lld days, %3$@)"
        case "Full": key = "Usually very full at this hour (%1$lld of %2$lld days, %3$@)"
        case "NotTakingPassengers": key = "Usually not taking passengers at this hour (%1$lld of %2$lld days, %3$@)"
        default: return nil
        }
        return L10n.f(key, with, recorded, source)
    }

    /// 0 many seats, 1 few seats, 2 standing, full or not taking passengers.
    static func crowdingSeverity(_ level: String) -> Int {
        switch level {
        case "ManySeats": return 0
        case "FewSeats": return 1
        default: return 2
        }
    }

    // MARK: Habits and reliability

    static func operatorName(_ name: String?, unnamed: Bool = false) -> String {
        guard let name, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return L10n.t("the operator") }
        return unnamed ? L10n.f("%@ (company not named)", name) : name
    }

    static func habit(_ f: LegDelayFact) -> [String] {
        let op = operatorName(f.operatorName, unnamed: f.operatorUnnamed)
        var lines: [String] = []
        switch f.state {
        case "NotEnoughHistory": lines.append(L10n.t("Not enough history yet"))
        case "DelayNotReported": lines.append(L10n.f("%@ does not report delays", op))
        case "NotSeenRunningNow": lines.append(L10n.f("Not seen running in %@'s live data right now", op))
        default: break
        }
        if let runs = f.observations, runs > 0, f.state != "NotEnoughHistory" {
            switch f.delay {
            case "OnTime": lines.append(L10n.f("Usually on time (%lld runs)", runs))
            case "Late":
                if let low = f.minutesLow {
                    if let high = f.minutesHigh, high > low {
                        lines.append(L10n.f("Usually %1$lld–%2$lld min late (%3$lld runs)", low, high, runs))
                    } else {
                        lines.append(L10n.f("Usually %1$lld min late (%2$lld runs)", low, runs))
                    }
                }
            case "Early":
                if let low = f.minutesLow { lines.append(L10n.f("Usually %1$lld min early (%2$lld runs)", low, runs)) }
            default: break
            }
            if f.delayBasis == "Operator" { lines.append(L10n.f("Delay figures are for all of %@'s lines", op)) }
        }
        if let n = f.cancelledOneIn, n > 1 { lines.append(L10n.f("Cancelled about 1 in %1$lld (%2$@'s live data)", n, op)) }
        if let n = f.notRunOneIn, n > 1 { lines.append(L10n.f("About 1 in %1$lld runs did not appear in %2$@'s live data", n, op)) }
        return lines
    }

    /// NoData always reads "Not enough history yet"; the other badges only when the read is actionable.
    static func badge(_ r: DelayFacts) -> String? {
        switch r.badge {
        case "NoData": return L10n.t("Not enough history yet")
        case "Reliable": return r.actionable ? L10n.t("Usually works out") : nil
        case "UsuallyOk": return r.actionable ? L10n.t("Usually OK") : nil
        case "Risky": return r.actionable ? L10n.t("Risky") : nil
        default: return nil
        }
    }

    static func reasons(_ r: DelayFacts) -> [String] {
        guard r.actionable else { return [] }
        var lines = r.reasons.compactMap(reason)
        if let s = r.leaveEarlierSeconds, s >= 60 { lines.append(L10n.f("Leave %lld min earlier to be safe", (s + 59) / 60)) }
        var seen = Set<String>()
        return lines.filter { seen.insert($0).inserted }
    }

    static func reason(_ r: ReliabilityReason) -> String? {
        let op = operatorName(r.operatorName, unnamed: r.operatorUnnamed)
        let line = (r.routeShortName?.isEmpty == false ? r.routeShortName : nil) ?? op
        var text: String?
        switch r.kind {
        case "NotSeenRunningNow": text = L10n.f("%@ is not seen running in the live data right now", line)
        case "OftenNotRunning": text = L10n.f("%1$@ is often cancelled at this hour (%2$@)", line, op)
        case "TightTransfer":
            if let minutes = r.minutes {
                if let stop = r.stopName, !stop.isEmpty { text = L10n.f("Tight change at %1$@ (%2$lld min)", stop, minutes) }
                else { text = L10n.f("Tight change (%lld min)", minutes) }
            }
        case "FrequentLine": text = r.minutes.map { L10n.f("%1$@ runs every %2$lld min", line, $0) }
        case "RunsEarly": text = r.minutes.map { L10n.f("%1$@ sometimes leaves up to %2$lld min early", line, $0) }
        case "ArriveByRisk": text = L10n.t("You may arrive after the time you asked for")
        case "ThinData": text = L10n.t("Only a few recorded runs behind this")
        case "DelayNotMeasured": text = L10n.f("%@ does not report delays", op)
        case "NoHistory": text = L10n.t("Not enough history yet")
        case "StatsUnavailable": text = L10n.t("History is not available right now")
        default: text = nil
        }
        guard let text else { return nil }
        if r.basis == "Operator", r.kind != "DelayNotMeasured" {
            return text + " · " + L10n.f("Delay figures are for all of %@'s lines", op)
        }
        return text
    }

    // MARK: Changes

    /// The map's lower bound for making the change when it read one; nil means the app's own estimate stands.
    static func measuredChance(_ t: TransferFact?) -> Double? {
        guard let t, t.state == "Read", let p = t.atLeastPercent else { return nil }
        return min(0.99, max(0.01, Double(p) / 100))
    }

    static func transfer(_ t: TransferFact) -> [String] {
        var lines: [String] = []
        switch t.state {
        case "Frequent":
            if let h = t.headwayMinutes { lines.append(L10n.f("Runs every %lld min: a missed one is soon followed by the next", h)) }
        case "NoHistory": lines.append(L10n.t("Not enough history yet"))
        case "DelayNotMeasured": lines.append(L10n.t("Delays are not reported for this change"))
        default: break
        }
        if let late = t.inboundLateCount, let total = t.inboundTotal, total > 0, let minutes = t.inboundLateMinutes {
            let name = (t.inboundRoute?.isEmpty == false ? t.inboundRoute : nil) ?? operatorName(t.inboundOperator)
            lines.append(L10n.f("%1$lld of %2$lld recorded runs of %3$@ were %4$lld min or more late here", late, total, name, minutes))
        }
        if let early = t.outboundEarlyCount, let total = t.outboundTotal, total > 0, early > 0 {
            let name = (t.outboundRoute?.isEmpty == false ? t.outboundRoute : nil) ?? operatorName(t.outboundOperator)
            lines.append(L10n.f("%1$lld of %2$lld recorded runs of %3$@ left early here", early, total, name))
        }
        return lines
    }

    // MARK: Ride facts

    /// One state line of a ride; `ai` when an AI reading made it (shown with the AI badge and its warning).
    struct FactLine: Hashable, Sendable {
        let text: String
        var ai = false
    }

    static func legFacts(_ f: LegFacts) -> [FactLine] {
        var lines: [FactLine] = []
        if let reason = f.cancelReason, !reason.isEmpty { lines.append(FactLine(text: L10n.f("Cancelled: %@", reason), ai: f.cancelByAi)) }
        if f.reduced { lines.append(FactLine(text: L10n.t("Reduced service on this line"), ai: f.reducedByAi)) }
        if f.skippedAtBoard { lines.append(FactLine(text: L10n.t("Does not stop where you get on"), ai: f.skipByAi)) }
        if f.skippedAtAlight { lines.append(FactLine(text: L10n.t("Does not stop where you get off"), ai: f.skipByAi)) }
        if !f.skippedStops.isEmpty { lines.append(FactLine(text: L10n.f("Skips %@", f.skippedStops.joined(separator: ", ")))) }
        if !f.skippedStopsByAi.isEmpty { lines.append(FactLine(text: L10n.f("Skips %@", f.skippedStopsByAi.joined(separator: ", ")), ai: true)) }
        switch f.liveState {
        case "NotSeenRunning": lines.append(FactLine(text: L10n.t("Not seen running in the live data")))
        case "LiveOnly": lines.append(FactLine(text: L10n.t("Only in the live data, not in the timetable")))
        default: break
        }
        if f.realtimeExpired { lines.append(FactLine(text: L10n.t("The live data is too old: times are from the timetable"))) }
        if f.dateAssumed { lines.append(FactLine(text: L10n.t("Date assumed: the live data gave no date"))) }
        if f.daysUnconfirmed { lines.append(FactLine(text: L10n.t("The timetable does not say on which days this runs"))) }
        if f.alertsNotLoaded { lines.append(FactLine(text: L10n.t("Alerts are not loaded yet"))) }
        return lines
    }

    /// The warning above an AI note, as the MAUI app said it: "Read by AI from ZET's notice of 30 Oct 2026, may be wrong:" for a
    /// reading of a named agency's notice (`formattedDate` in the phone's format, or nil), else "Read by AI and may be wrong".
    static func aiWarning(_ note: RideNote, formattedDate: String?) -> String {
        guard note.kind == RideNote.reading, let source = note.source, !source.isEmpty else { return aiWarning }
        if let formattedDate { return L10n.f("Read by AI from %@'s notice of %@, may be wrong:", source, formattedDate) }
        return L10n.f("Read by AI from %@'s notice, may be wrong:", source)
    }

    /// Only an https link is opened ("From this notice"); anything else is no link.
    static func safeLink(_ url: String?) -> URL? {
        guard let text = url?.trimmingCharacters(in: .whitespaces), text.lowercased().hasPrefix("https://") else { return nil }
        return URL(string: text)
    }

    static var aiBadge: String { L10n.t("AI") }
    static var aiWarning: String { L10n.t("Read by AI and may be wrong") }
    static var fromNotice: String { L10n.t("From this notice") }

    // MARK: Notices

    /// The words of a read notice's effect, for a notice whose text is hidden or has no header.
    static func noticeEffect(_ effect: String?) -> String {
        switch effect {
        case "detour": return L10n.t("Detour")
        case "stop-closed": return L10n.t("Stop closed")
        case "line-not-running": return L10n.t("Line not running")
        case "reduced": return L10n.t("Reduced service")
        case "timetable-change": return L10n.t("Timetable change")
        case "delays": return L10n.t("Delays")
        case "extra-service": return L10n.t("Extra service")
        default: return L10n.t("Information")
        }
    }

    /// Where a notice applies, from its `level`; nil for a level this build does not know (then nothing is said).
    static func noticeLevel(_ level: String?) -> String? {
        switch level {
        case "trip": return L10n.t("For one trip")
        case "stop": return L10n.t("For this stop")
        case "line": return L10n.t("For one line")
        case "mode": return L10n.t("For one kind of transport")
        case "agency": return L10n.t("For the whole agency")
        case "network": return L10n.t("For the whole network")
        case "general": return L10n.t("General warning")
        default: return nil
        }
    }

    /// "Read by AI as: Detour · Stop closed" for the effects an AI read from an agency's notice; nil when it read none.
    static func readEffects(_ effects: [String]?) -> String? {
        let words = (effects ?? []).map(noticeEffect)
        var seen = Set<String>()
        let unique = words.filter { seen.insert($0).inserted }
        guard !unique.isEmpty else { return nil }
        return L10n.f("Read by AI as: %@", unique.joined(separator: " · "))
    }

    /// One added trip: "Added trip: 5 → Dubrava, 10:05 at Trg" or, without a time there, "…, time not given at Trg".
    /// `time` is the departure already written in the place's zone; nil when the notice gives none.
    static func noticeTrip(_ t: NoticeTrip, time: String?) -> String {
        var line = t.line
        if let headsign = t.headsign, !headsign.isEmpty { line += " → " + headsign }
        let when = (t.timeGiven ? time : nil) ?? L10n.t("time not given")
        var text: String
        if let stop = t.stopName, !stop.isEmpty { text = L10n.f("Added trip: %1$@, %2$@ at %3$@", line, when, stop) }
        else { text = L10n.f("Added trip: %1$@, %2$@", line, when) }
        if t.moreDays > 0 { text += " " + L10n.f("(and on %lld more days)", t.moreDays) }
        return text
    }

    /// "15 Dec 08:00 – 20 Dec 20:00", or "From 15 Dec 08:00" for a period the notice gives no end for. Both ends already
    /// written in the agency's zone.
    static func noticePeriod(start: String, end: String?) -> String {
        guard let end else { return L10n.f("In force from %@", start) }
        return start + " – " + end
    }

    /// One period of a reading in the agency's zone: whole days as dates (the end is exclusive, so its last day is the day
    /// before), else day and time. A zone other than the phone's is named ("GMT+1"); with no zone the phone's is used and
    /// its offset is named, never a silent guess.
    static func periodText(_ p: NoticePeriod, zone id: String?, device: TimeZone = .current) -> String {
        let known = id.flatMap(TimeZone.init(identifier:))
        let zone = known ?? device
        let tz = zone.identifier
        func moment(_ d: Date) -> String { p.allDay ? Fmt.dayLabel(d, tz: tz) : Fmt.dayLabel(d, tz: tz) + " " + Fmt.time(d, tz: tz) }
        let start = moment(p.start)
        let end = p.end.map { e in moment(p.allDay ? e.addingTimeInterval(-1) : e) }
        // A single whole day is that day alone, not "from" it.
        var text = end == start ? start : noticePeriod(start: start, end: end)
        if !p.allDay {
            let label = known == nil ? gmtOffset(device, at: p.start) : zoneLabel(zone, at: p.start, device: device)
            if let label { text += " (" + label + ")" }
        }
        return text
    }

    /// The time of an added trip at this stop in its own zone, labelled when that zone is not the phone's; nil when the notice
    /// gives none.
    static func tripTime(_ t: NoticeTrip, device: TimeZone = .current) -> String? {
        guard t.timeGiven, let at = t.departure else { return nil }
        let known = t.timeZone.flatMap(TimeZone.init(identifier:))
        let zone = known ?? device
        var text = Fmt.time(at, tz: zone.identifier)
        let label = known == nil ? gmtOffset(device, at: at) : zoneLabel(zone, at: at, device: device)
        if let label { text += " " + label }
        return text
    }

    /// "Published 30 Oct 2026" for an agency's own notice.
    static func published(_ day: String) -> String { L10n.f("Published %@", day) }

    /// A source that was not checked lately: its notices may be out of date, or, with none, it could not be checked.
    static func staleGroup(hasNotices: Bool) -> String {
        hasNotices ? L10n.t("These notices may be out of date: the agency's page was not read lately.")
            : L10n.t("Couldn't check this agency's notices lately.")
    }

    /// The notices whose text is only in the agency's own list (text switched off where an AI reading covers them).
    static func hiddenNotices(_ count: Int) -> String { L10n.f("All notices (%lld)", count) }

    static func allNotices(from name: String) -> String { L10n.f("All notices from %@", name) }

    /// An agency's folded notices on a stop board, "ZET · 9 notices", as the MAUI app's group line read.
    static func noticesLine(_ name: String, count: Int) -> String { L10n.f("%@ · %lld notices", name, count) }

    /// The kind of a general event (`category`): Road, Rail, Weather, Airport, Port or Other.
    static func generalCategory(_ category: String?) -> String {
        switch category {
        case "Road": return L10n.t("Roads")
        case "Rail": return L10n.t("Railway")
        case "Weather": return L10n.t("Weather")
        case "Airport": return L10n.t("Airport")
        case "Port": return L10n.t("Port")
        default: return L10n.t("General warning")
        }
    }

    /// "GMT+1" when `zone` differs from the phone's at `date`, so a place time in another zone is labelled; nil when the same.
    static func zoneLabel(_ zone: TimeZone, at date: Date, device: TimeZone = .current) -> String? {
        guard zone.secondsFromGMT(for: date) != device.secondsFromGMT(for: date) else { return nil }
        return gmtOffset(zone, at: date)
    }

    /// "GMT+1", "GMT−3:30" or "GMT+0": a zone's offset at `date`.
    static func gmtOffset(_ zone: TimeZone, at date: Date) -> String {
        let offset = zone.secondsFromGMT(for: date)
        let minutes = abs(offset) / 60
        let sign = offset >= 0 ? "+" : "−"
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "GMT\(sign)\(h)" : String(format: "GMT\(sign)%d:%02d", h, m)
    }
}

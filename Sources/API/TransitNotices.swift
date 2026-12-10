// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// The map's notices as the app reads them (Android `TransitNotices` in `TransitGraphMapping.kt`): a station's agencies' notices
/// (`stations/{id}/notices`), an agency's whole notice list (`operator-notices/{operatorGlobalId}`) and the general events around
/// a point (`general-events`). An agency's own notice keeps its words; an AI reading is always marked as one (`RideNote.ai`).
/// Nothing is guessed: a notice with no words is left out, a date that does not read is no date.
extension TransitGraphMapping {
    // MARK: Wire shapes

    /// One agency's notices from one source (`AgencyNoticesResponse`).
    struct AgencyNoticesWire: Decodable {
        let operatorGlobalId: String?
        let operatorName: String?
        var operatorUnnamed: Bool? = nil
        var officialName: String? = nil
        var sourceName: String? = nil
        var isStale: Bool? = nil
        /// The agency's zone its notice dates were read in; nil means they are UTC dates.
        var timeZone: String? = nil
        var credit: String? = nil
        var readNotices: [ReadNoticeWire]? = nil
        var textHidden: Bool? = nil
        var hiddenNoticeCount: Int? = nil
        var items: [AgencyNoticeItemWire]? = nil
    }

    /// One notice of an agency (`AgencyNoticeItemResponse`). `publishedAt` is the printed day at 00:00 in the agency's zone.
    struct AgencyNoticeItemWire: Decodable {
        var header: String? = nil
        var description: String? = nil
        var url: String? = nil
        var fullText: String? = nil
        var publishedAt: String? = nil
        var notTiedToOneAgency: Bool? = nil
        var readEffects: [String]? = nil
        var level: String? = nil
        var ai: Bool? = nil
        var noticeUrl: String? = nil
    }

    /// `operator-notices/{operatorGlobalId}` (`AgencyNoticeListResponse`).
    struct AgencyNoticeListWire: Decodable {
        let operatorGlobalId: String?
        let operatorName: String?
        var officialName: String? = nil
        var hasSource: Bool? = nil
        var truncated: Bool? = nil
        var groups: [AgencyNoticesWire]? = nil
    }

    /// `general-events` (`GeneralEventsResponse`): each event's warning and where it is.
    struct GeneralEventsWire: Decodable {
        var events: [GeneralEventWire]? = nil
    }

    struct GeneralEventWire: Decodable {
        let warning: GeneralWarningWire?
        var latitude: Double? = nil
        var longitude: Double? = nil
    }

    // MARK: Mapping

    /// A station's notices by agency and source. A group with nothing to say is left out; a stale one stays, so the screen can
    /// say it could not check (never "no notices").
    static func noticeGroups(_ wire: [AgencyNoticesWire]) -> [NoticeGroup] {
        wire.compactMap(noticeGroup).filter { !$0.isEmpty }
    }

    /// One group: the agency's own notices (each once, by header) and the AI readings that name this station.
    static func noticeGroup(_ g: AgencyNoticesWire) -> NoticeGroup? {
        guard let id = cleaned(g.operatorGlobalId) else { return nil }
        let name = cleaned(g.operatorName) ?? cleaned(g.officialName) ?? id
        let zone = cleaned(g.timeZone)
        let notices = distinctNotices((g.items ?? []).compactMap { noticeNote($0, zone: zone, operatorGlobalId: id) })
        var seen = Set<RideNote>()
        let readings = (g.readNotices ?? []).map(readingNote).filter { seen.insert($0).inserted }
        return NoticeGroup(operatorGlobalId: id, operatorName: name, operatorUnnamed: g.operatorUnnamed ?? false,
                           sourceName: cleaned(g.sourceName) ?? "", isStale: g.isStale ?? false, credit: cleaned(g.credit),
                           textHidden: g.textHidden ?? false, hiddenNoticeCount: max(0, g.hiddenNoticeCount ?? 0),
                           notices: notices, readings: readings)
    }

    /// One agency notice as a note: its header (else the first words of its text), its full text (else its summary), the day
    /// it was published in the agency's zone, where it applies, its own page (https only) and what the AI read from it. Nil
    /// when it has no words.
    static func noticeNote(_ item: AgencyNoticeItemWire, zone: String?, operatorGlobalId: String?) -> RideNote? {
        let header = cleaned(item.header)
        let body = cleaned(item.fullText) ?? cleaned(item.description)
        guard let title = header ?? body else { return nil }
        let text = header == nil ? "" : (body == header ? "" : (body ?? ""))
        let effects = (item.readEffects ?? []).compactMap(cleaned)
        return RideNote(kind: RideNote.notice, title: title, text: text, ai: item.ai ?? false,
                        url: RideWords.safeLink(item.noticeUrl ?? item.url)?.absoluteString,
                        source: (item.notTiedToOneAgency ?? false) ? L10n.t("Covers several agencies") : nil,
                        date: publishedDay(item.publishedAt, zone: zone), level: cleaned(item.level),
                        operatorGlobalId: operatorGlobalId, effects: effects.isEmpty ? nil : effects)
    }

    /// The printed day (`yyyy-MM-dd`) of an agency's notice: its instant read in the agency's zone, or in UTC when the answer
    /// names none (the server then sent the UTC date). Nil when it does not read.
    static func publishedDay(_ text: String?, zone: String?) -> String? {
        guard let at = instant(text) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone.flatMap(TimeZone.init(identifier:)) ?? TimeZone(identifier: "UTC")!
        let c = calendar.dateComponents([.year, .month, .day], from: at)
        guard let y = c.year, let m = c.month, let d = c.day else { return nil }
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    /// One notice per header (a notice can come twice: its title alone, then with its text); the copy with the longer text is
    /// kept, in the order first seen.
    static func distinctNotices(_ notes: [RideNote]) -> [RideNote] {
        var order: [String] = []
        var kept: [String: RideNote] = [:]
        for n in notes {
            let key = n.title.lowercased()
            if let old = kept[key] {
                if n.text.count > old.text.count { kept[key] = n }
            } else {
                order.append(key)
                kept[key] = n
            }
        }
        return order.compactMap { kept[$0] }
    }

    /// An agency's notice list.
    static func agencyNoticeList(_ w: AgencyNoticeListWire, asked: String) -> AgencyNoticeList {
        let id = cleaned(w.operatorGlobalId) ?? asked
        return AgencyNoticeList(operatorGlobalId: id, operatorName: cleaned(w.operatorName) ?? cleaned(w.officialName) ?? id,
                                officialName: cleaned(w.officialName) ?? "", hasSource: w.hasSource ?? false,
                                truncated: w.truncated ?? false, groups: noticeGroups(w.groups ?? []))
    }

    /// The general events around a point as warning notes, each once.
    static func generalEventNotes(_ w: GeneralEventsWire) -> [RideNote] {
        var seen = Set<RideNote>()
        return (w.events ?? []).compactMap { $0.warning.flatMap(warningNote) }.filter { seen.insert($0).inserted }
    }

    private static func cleaned(_ text: String?) -> String? {
        guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// One notice of an agency for a station (`AgencyNoticeItemResponse`), the fields Publit shows. A notice the map's AI read
/// (`ai`) is shown with the words "may be wrong".
struct StopNotice: Decodable, Equatable, Sendable {
    let header: String?
    let description: String?
    let level: String?
    let noticeUrl: String?
    let ai: Bool?

    /// The words to show, the header first; nil when the notice carries no text.
    var text: String? {
        let parts = [header, description].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        return parts.first(where: { !$0.isEmpty })
    }
}

/// One agency's notices for a station (`AgencyNoticesResponse`, one element of `stations/{id}/notices`).
struct StopNoticeGroup: Decodable, Equatable, Sendable {
    let operatorGlobalId: String
    let operatorName: String?
    let officialName: String?
    let items: [StopNotice]?
}

/// The notices of one agency across the saved stops, shown as one group.
struct StopAgencyNotices: Equatable, Identifiable, Sendable {
    let operatorGlobalId: String
    let name: String
    let notices: [StopNotice]

    var id: String { operatorGlobalId }
}

enum StopNotices {
    /// The groups of the saved stops' notices, one per agency in the order first seen. The same notice of one agency is
    /// shown once. Agencies with no notice that has text are left out, so an empty result means "no alerts".
    static func byAgency(_ perStop: [[StopNoticeGroup]]) -> [StopAgencyNotices] {
        var order: [String] = []
        var names: [String: String] = [:]
        var notices: [String: [StopNotice]] = [:]
        var seen: [String: Set<String>] = [:]
        for groups in perStop {
            for group in groups {
                let id = group.operatorGlobalId
                let withText = (group.items ?? []).filter { $0.text != nil }
                guard !withText.isEmpty else { continue }
                if notices[id] == nil {
                    order.append(id)
                    notices[id] = []
                    names[id] = group.operatorName ?? group.officialName ?? ""
                }
                for notice in withText {
                    let key = (notice.text ?? "") + "|" + (notice.noticeUrl ?? "")
                    guard seen[id, default: []].insert(key).inserted else { continue }
                    notices[id, default: []].append(notice)
                }
            }
        }
        return order.map { StopAgencyNotices(operatorGlobalId: $0, name: names[$0] ?? "", notices: notices[$0] ?? []) }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation
import Observation

/// A journey planned in sections, kept to open again later (Plan in sections, Dec 2026): the places in
/// order with their stays, set times, nights and "Be there by", and per section the way to travel and its
/// options. No routes: they are searched again when it is opened.
struct SectionPlanDraft: Codable, Identifiable, Equatable, Sendable {
    struct Stop: Codable, Equatable, Sendable {
        var place: Endpoint?
        var stay: Int
        var leaveAt: Date?
        var arriveBy: Date?
        var overnight: Bool
    }

    struct Section: Codable, Equatable, Sendable {
        var mode: SectionMode
        var options: SectionOptions
    }

    var id: UUID
    var savedAt: Date
    var stops: [Stop]
    var sections: [Section]
    /// When the journey starts; nil: it leaves when opened.
    var date: Date?

    /// "Vienna → Linz → Salzburg".
    var title: String { stops.map { $0.place?.title ?? "…" }.joined(separator: " → ") }

    /// Nights on the way.
    var nights: Int { stops.filter(\.overnight).count }
}

/// The last few section plans (`SectionPlanModel.draft`), newest first, in `section-plans.json`.
@MainActor
@Observable
final class SectionPlanDrafts {
    static let shared = SectionPlanDrafts()
    static let limit = 5
    private(set) var drafts: [SectionPlanDraft] = []
    @ObservationIgnored private let file: JSONFile<[SectionPlanDraft]>

    init(directory: URL? = nil) {
        file = JSONFile(name: "section-plans.json", directory: directory)
        drafts = Array((file.loadList() ?? []).sorted { $0.savedAt > $1.savedAt }.prefix(Self.limit))
    }

    /// Keeps `draft` on top; the same plan (by its ID) once.
    func save(_ draft: SectionPlanDraft) {
        drafts.removeAll { $0.id == draft.id }
        drafts.insert(draft, at: 0)
        drafts = Array(drafts.prefix(Self.limit))
        file.saveInBackground(drafts)
    }

    func remove(_ id: UUID) {
        drafts.removeAll { $0.id == id }
        file.saveInBackground(drafts)
    }
}

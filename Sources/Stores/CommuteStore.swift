// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation
import Observation

/// Smart Commute (#444): the commute of each saved connection (by its ID), the learned suggestions you put away,
/// and what Publit last said about each commute day. On this device only: not in iCloud, not in the account.
@MainActor @Observable
final class CommuteStore {
    static let shared = CommuteStore()

    static let commutesSlot = "publit.commutes.v1"
    static let dismissedSlot = "publit.commuteDismissed.v1"
    static let snapshotsSlot = "publit.commuteWatch.v1"

    private(set) var commutes: [String: Commute]
    private(set) var dismissed: Set<String>
    /// The planned commute days (for the card on Nearby); read again after each check.
    private(set) var snapshots: [String: CommuteSnapshot]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        commutes = Self.loadCommutes(defaults)
        dismissed = Set(defaults.stringArray(forKey: Self.dismissedSlot) ?? [])
        snapshots = Self.snapshots(defaults)
    }

    /// After a check wrote new snapshots.
    func reloadSnapshots() { snapshots = Self.snapshots(defaults) }

    func commute(for connectionId: String) -> Commute? { commutes[connectionId] }

    func set(_ commute: Commute?, for connectionId: String) {
        commutes[connectionId] = commute
        if let data = try? JSONEncoder().encode(commutes) { defaults.set(data, forKey: Self.commutesSlot) }
        Self.forgetSnapshot(connectionId, defaults)
        snapshots[connectionId] = nil
    }

    /// "Not now" on a learned suggestion: it does not come back.
    func dismiss(_ key: String) {
        dismissed.insert(key)
        defaults.set(Array(dismissed).sorted(), forKey: Self.dismissedSlot)
    }

    /// Commutes of connections that are no longer saved go too.
    func keepOnly(_ connectionIds: Set<String>) {
        let gone = commutes.keys.filter { !connectionIds.contains($0) }
        guard !gone.isEmpty else { return }
        for id in gone { set(nil, for: id) }
    }

    // MARK: Read without a store (background refresh)

    nonisolated static func loadCommutes(_ defaults: UserDefaults = .standard) -> [String: Commute] {
        defaults.data(forKey: commutesSlot).flatMap { try? JSONDecoder().decode([String: Commute].self, from: $0) } ?? [:]
    }

    nonisolated static func snapshots(_ defaults: UserDefaults = .standard) -> [String: CommuteSnapshot] {
        defaults.data(forKey: snapshotsSlot).flatMap { try? JSONDecoder().decode([String: CommuteSnapshot].self, from: $0) } ?? [:]
    }

    nonisolated static func saveSnapshot(_ snap: CommuteSnapshot?, for id: String, _ defaults: UserDefaults = .standard) {
        var all = snapshots(defaults)
        all[id] = snap
        // Only today's matter; older days go.
        all = all.filter { $0.value.target > Date().addingTimeInterval(-24 * 3600) }
        if let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: snapshotsSlot) }
    }

    nonisolated static func forgetSnapshot(_ id: String, _ defaults: UserDefaults = .standard) {
        saveSnapshot(nil, for: id, defaults)
    }
}

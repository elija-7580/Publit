// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// What the iPhone remembers about one kind of synced thing (saved trips, favourite stops, usual routes): which local item
/// is which server row (`links`, local id → server key), and the server keys both sides held after the last sync (`base`).
/// The base is what tells a deletion from a new item: a server row that was in the base and is gone here was deleted here.
struct SherlaneSyncState: Codable, Equatable, Sendable {
    var links: [String: String] = [:]
    var base: Set<String> = []
}

/// The pure three-way plan of one sync: the items on this iPhone, the rows on the account, and the last synced base.
///
/// - Linked on both sides: kept.
/// - Only here: created on the account, unless it was linked to a row in the base that the account no longer has, which
///   means another phone deleted it: then it is deleted here.
/// - Only on the account: added here, unless its key is in the base, which means it was deleted here: then it is deleted
///   on the account.
/// - `limit` (usual routes: 10) caps what either side ends up holding; what does not fit stays where it is and is counted.
///
/// Nothing is overwritten: an item on both sides keeps its own content here (the runner decides about edits).
enum SherlaneSyncPlan {
    struct Plan: Equatable, Sendable {
        /// Local ids linked to a server row both sides still hold.
        var kept: [String] = []
        /// Local ids to create on the account.
        var create: [String] = []
        /// Server keys to add to this iPhone.
        var adopt: [String] = []
        /// Server keys to delete on the account (deleted here).
        var deleteRemote: [String] = []
        /// Local ids to delete here (deleted on the account from another phone).
        var deleteLocal: [String] = []
        /// Items left out because a side is at its limit.
        var overLimit = 0
    }

    static func plan(local: [String], server: [String], state: SherlaneSyncState, limit: Int? = nil) -> Plan {
        var plan = Plan()
        let serverSet = Set(server)
        var linkedServerKeys = Set<String>()
        var seenLocal = Set<String>()

        for id in local where seenLocal.insert(id).inserted {
            if let key = state.links[id] {
                if serverSet.contains(key) {
                    plan.kept.append(id)
                    linkedServerKeys.insert(key)
                } else if state.base.contains(key) {
                    plan.deleteLocal.append(id)
                } else {
                    // A link to a row the account never confirmed (or another account's): made again.
                    plan.create.append(id)
                }
            } else {
                plan.create.append(id)
            }
        }

        var seenServer = Set<String>()
        for key in server where seenServer.insert(key).inserted && !linkedServerKeys.contains(key) {
            if state.base.contains(key) {
                plan.deleteRemote.append(key)
            } else {
                plan.adopt.append(key)
            }
        }

        if let limit {
            let serverAfter = server.count - plan.deleteRemote.count
            let room = max(0, limit - serverAfter)
            if plan.create.count > room {
                plan.overLimit += plan.create.count - room
                plan.create = Array(plan.create.prefix(room))
            }
            let localAfter = seenLocal.count - plan.deleteLocal.count
            let space = max(0, limit - localAfter)
            if plan.adopt.count > space {
                plan.overLimit += plan.adopt.count - space
                plan.adopt = Array(plan.adopt.prefix(space))
            }
        }
        return plan
    }

    /// The lower-case UUID text of an id, or nil when it is not a UUID. A saved trip's or usual route's id is sent as the
    /// server's `ClientId` (a Guid), so a retried create never makes a second copy.
    static func uuidKey(_ id: String?) -> String? {
        guard let id else { return nil }
        return UUID(uuidString: id)?.uuidString.lowercased()
    }
}

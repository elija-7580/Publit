// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

// iCloud sync of saved places, settings, tickets (wish #59) and upcoming trips (#498, `CloudTrips`), the platform-independent part: what goes into
// the user's own iCloud key-value store and how two devices' lists are merged. The store itself
// (`NSUbiquitousKeyValueStore`) is only touched in `ICloudSync` (app target).
//
// Model: every collection is one key holding a list of entries, one per item, each with the time it last changed
// and either the item or nothing (deleted). Every device keeps a ledger: per item, the fingerprint and time it last
// agreed on. A local item whose fingerprint differs from the ledger changed here since; an item in the ledger that
// is gone here was deleted here. Per item the later change wins (last writer wins). Absence in iCloud never deletes
// anything, and an item this device has never synced is never deleted by iCloud, so a first sync only adds.

/// One item in iCloud: its content, or nil when it was deleted at `at`.
struct CloudEntry<Value: Codable>: Codable {
    var id: String
    var at: Date
    var value: Value?
}

/// What this device last agreed on for one item: its fingerprint (nil: deleted) and when that version was made.
struct CloudMark: Codable, Equatable, Sendable {
    var print: String?
    var at: Date
}

/// How one kind of item is synced.
struct CloudKind<Value: Codable> {
    /// The item's identity, the same on every device.
    var id: (Value) -> String
    /// The form that goes to iCloud (device-only parts left out).
    var outgoing: (Value) -> Value = { $0 }
    /// Fingerprint of the outgoing form; parts that may differ between devices for the same content are left out.
    var fingerprint: (Value) -> String
    /// The item from iCloud as it is kept here, given this device's own copy (if any): device-only parts stay.
    var adopt: (_ remote: Value, _ local: Value?) -> Value = { remote, _ in remote }
    /// When the item says it was last edited (tickets), used for a changed item instead of "now".
    var stamp: (Value) -> Date? = { _ in nil }
    /// Which item goes first when not all fit into the budget; nil: the most recently changed.
    var goesFirst: ((Value, Value) -> Bool)? = nil
    /// How long a deletion is remembered.
    var tombstoneLife: TimeInterval = CloudMerge.tombstoneLife
}

struct CloudMergeResult<Value: Codable> {
    /// This device's list after the merge (its own order kept, new items at the end).
    var local: [Value]
    /// What iCloud should hold.
    var remote: [CloudEntry<Value>]
    var ledger: [String: CloudMark]
    /// Something here was added, changed or deleted.
    var localChanged: Bool
    /// iCloud needs the new list (ignores order, so two devices with different orders do not write in turn).
    var remoteChanged: Bool
}

enum CloudMerge {
    /// Deletions are remembered this long, then forgotten (a device offline longer could bring an item back).
    static let tombstoneLife: TimeInterval = 180 * 24 * 3600

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        return e
    }()

    static func fingerprint<T: Encodable>(_ value: T) -> String {
        SHA1.hex((try? encoder.encode(value)) ?? Data())
    }

    static func encode<Value>(_ entries: [CloudEntry<Value>]) -> Data? { try? encoder.encode(entries) }

    /// Entries from iCloud; nil when they cannot be read (then that collection is left alone, never overwritten).
    static func decode<Value>(_ data: Data?, as type: Value.Type) -> [CloudEntry<Value>]? {
        guard let data else { return [] }
        return try? JSONDecoder().decode([CloudEntry<Value>].self, from: data)
    }

    static func merge<Value>(local: [Value], remote: [CloudEntry<Value>], ledger: [String: CloudMark], kind: CloudKind<Value>,
                             now: Date = .now, maxBytes: Int? = nil) -> CloudMergeResult<Value> {
        typealias Mine = (value: Value, print: String, at: Date, known: Bool)
        func print(_ v: Value) -> String { kind.fingerprint(kind.outgoing(v)) }

        // This device's items. A second item with the same identity stays here untouched and is not synced.
        var mine: [String: Mine] = [:]
        var order: [(id: String?, value: Value)] = []
        for v in local {
            let id = kind.id(v)
            guard mine[id] == nil else { order.append((nil, v)); continue }
            order.append((id, v))
            let fp = print(v)
            let mark = ledger[id]
            let at: Date
            if let mark, mark.print == fp {
                at = mark.at
            } else if let s = kind.stamp(v), s > (mark?.at ?? .distantPast), s <= now {
                at = s
            } else {
                at = now
            }
            mine[id] = (value: v, print: fp, at: at, known: mark != nil)
        }

        // iCloud's items (the later one if an ID is there twice).
        var theirs: [String: CloudEntry<Value>] = [:]
        var theirOrder: [String] = []
        for e in remote {
            if let old = theirs[e.id] {
                if e.at > old.at { theirs[e.id] = e }
            } else {
                theirs[e.id] = e
                theirOrder.append(e.id)
            }
        }

        var winners: [String: CloudEntry<Value>] = [:]
        var marks: [String: CloudMark] = [:]
        var replaced: [String: Value] = [:]
        var deleted = Set<String>()
        var added: [String] = []

        func keepMine(_ id: String, _ m: Mine) {
            winners[id] = CloudEntry(id: id, at: m.at, value: kind.outgoing(m.value))
            marks[id] = CloudMark(print: m.print, at: m.at)
        }
        func takeTheirs(_ id: String, _ e: CloudEntry<Value>, local: Value?) {
            winners[id] = e
            if let rv = e.value {
                let value = kind.adopt(rv, local)
                if local == nil { added.append(id) } else { replaced[id] = value }
                marks[id] = CloudMark(print: print(rv), at: e.at)
            } else {
                if local != nil { deleted.insert(id) }
                marks[id] = CloudMark(print: nil, at: e.at)
            }
        }

        var ids: [String] = order.compactMap(\.id)
        var listed = Set(ids)
        for id in theirOrder + ledger.keys.sorted() where listed.insert(id).inserted { ids.append(id) }

        for id in ids {
            let m = mine[id], e = theirs[id], mark = ledger[id]
            if let m {
                guard let e else { keepMine(id, m); continue }
                if let rv = e.value {
                    let rp = print(rv)
                    if rp == m.print {
                        // Same content: nothing to do, iCloud's entry stays as it is.
                        winners[id] = e
                        marks[id] = CloudMark(print: rp, at: e.at)
                    } else if !m.known || e.at > m.at || (e.at == m.at && rp > m.print) {
                        // Newer there, or an item this device never synced that iCloud already has: take iCloud's.
                        takeTheirs(id, e, local: m.value)
                    } else {
                        keepMine(id, m)
                    }
                } else if m.known && e.at > m.at {
                    // Deleted on another device after the last change here.
                    takeTheirs(id, e, local: m.value)
                } else {
                    // Never synced from here, or changed here later: it stays (and comes back in iCloud).
                    keepMine(id, m)
                }
            } else if let mark {
                // Not here, but known: deleted here (just now, or earlier and remembered).
                let goneAt = mark.print == nil ? mark.at : now
                if let e, e.value != nil, e.at > goneAt {
                    takeTheirs(id, e, local: nil) // changed or added again there after the deletion here
                } else if let e, e.value == nil, e.at >= goneAt {
                    winners[id] = e
                    marks[id] = CloudMark(print: nil, at: e.at)
                } else {
                    winners[id] = CloudEntry(id: id, at: goneAt, value: nil)
                    marks[id] = CloudMark(print: nil, at: goneAt)
                }
            } else if let e {
                if e.value != nil {
                    takeTheirs(id, e, local: nil)
                } else {
                    winners[id] = e // someone else's deletion, kept for the other devices
                }
            }
        }

        // Old deletions are forgotten.
        let horizon = now.addingTimeInterval(-kind.tombstoneLife)
        for (id, w) in winners where w.value == nil && w.at < horizon {
            winners[id] = nil
            marks[id] = nil
        }

        // This device's list: own order, replaced items in place, deleted ones out, new ones at the end in iCloud's order.
        var out: [Value] = []
        for (id, v) in order {
            guard let id else { out.append(v); continue }
            if deleted.contains(id) { continue }
            out.append(replaced[id] ?? v)
        }
        var outIds = order.compactMap(\.id).filter { !deleted.contains($0) }
        for id in added {
            if let rv = winners[id]?.value { out.append(kind.adopt(rv, nil)); outIds.append(id) }
        }

        // iCloud's list: the items in this device's order, then the deletions (newest first).
        var entries = outIds.compactMap { winners[$0] }.filter { $0.value != nil }
        let seen = Set(entries.map(\.id))
        entries += winners.values.filter { $0.value != nil && !seen.contains($0.id) }.sorted { $0.id < $1.id }
        entries += winners.values.filter { $0.value == nil }.sorted { ($0.at, $0.id) > ($1.at, $1.id) }
        if let maxBytes { entries = trim(entries, maxBytes: maxBytes, goesFirst: kind.goesFirst) }

        func signature(_ list: [CloudEntry<Value>]) -> [String: String] {
            var s: [String: String] = [:]
            for e in list where s[e.id] == nil { s[e.id] = "\(e.at.timeIntervalSinceReferenceDate)|\(e.value.map(print) ?? "-")" }
            return s
        }
        let remoteChanged = signature(entries) != signature(Array(theirs.values))
        // Items are only replaced when iCloud's content differs from this device's.
        let localChanged = !deleted.isEmpty || !added.isEmpty || !replaced.isEmpty
        return CloudMergeResult(local: out, remote: entries, ledger: marks, localChanged: localChanged, remoteChanged: remoteChanged)
    }

    /// At most `maxBytes` of JSON: every deletion (small), then the items by `goesFirst`, else the most recently
    /// changed ones. Order is kept.
    static func trim<Value>(_ entries: [CloudEntry<Value>], maxBytes: Int,
                            goesFirst: ((Value, Value) -> Bool)? = nil) -> [CloudEntry<Value>] {
        let sizes = entries.map { (try? encoder.encode($0).count) ?? 0 }
        var budget = maxBytes - 2
        var keep = Set<Int>()
        let ranked = entries.indices.sorted { a, b in
            let da = entries[a].value == nil, db = entries[b].value == nil
            if da != db { return da }
            if let goesFirst, let va = entries[a].value, let vb = entries[b].value { return goesFirst(va, vb) }
            return entries[a].at > entries[b].at
        }
        for i in ranked where sizes[i] + 1 <= budget {
            keep.insert(i)
            budget -= sizes[i] + 1
        }
        return entries.indices.filter(keep.contains).map { entries[$0] }
    }
}

// MARK: - What is synced

/// The iCloud keys (versioned: a later format gets new keys, older apps leave them alone) and their size budgets.
/// iCloud's key-value store holds 1 MB in all. Older versions write up to the budgets they know, so a new collection
/// only gets what is left: it never takes room from the others.
enum CloudKeys {
    static let places = "v1.places"
    static let lines = "v1.lines"
    static let connections = "v1.connections"
    static let settings = "v1.settings"
    static let tickets = "v1.tickets"
    static let trips = "v1.trips"

    static let budget: [String: Int] = [places: 96_000, lines: 64_000, connections: 64_000, settings: 32_000, tickets: 680_000,
                                        trips: 64_000]
}

/// One setting as it is stored on the device (a property list), so any value type goes across unchanged.
struct CloudSetting: Codable, Hashable, Sendable {
    var key: String
    var plist: Data
}

enum CloudSettings {
    /// Settings that mean the same on every device. Left out on purpose: anything that needs a permission on the
    /// device (location always, notifications, calendar, Health), the Apple Watch (paired with one iPhone), learned
    /// or measured values, the Google API key (a credential), and screen state (filters, onboarding, hidden bars).
    static let keys: [String] = [
        // General
        "startTab", "startStop", "tabBarTickets", TicketPrompts.key,
        // Travel
        "getOffAlert", "rideCheck", "estimateUnderground", "liveActivityStops", "routeTimelines", "routeOptions",
        "smartRouting", "smartTransferMinutes", "smartWalkWeight", "smartExtraTransfer", "smartFlatWalks", "smartRoadTraffic",
        // Map
        "nearbyMap", MapAtTop.defaultsKey, "mapProvider", "mapBase", "map3D", "mapPOI", "mapTraffic", "mapLines", "mapVehicles", "mapVehicleIcons",
        "mapOverviewLines", "mapOverviewVehiclesOn", "mapSharing", "directionsApp",
        // Stations
        "stationPlatformMap", "stationBoardByPlatform", "stationChangeGuide", "stationPhotos", "nearbyLessModes", "nearbyHiddenStops", "nearbyHiddenLines", "nearbyFoldedStops", "nearbySoonestFirst",
        // Search and data
        "searchProvider", "extraLiveSources", "stationExitNumbers",
    ]

    static let kind = CloudKind<CloudSetting>(id: \.key, fingerprint: { SHA1.hex($0.plist) })
}

enum CloudFavorites {
    /// Places are known by what they are (role and stop, else the spot), as in the Publit account's sync, so the same
    /// place that came in through the account and through iCloud is one item. The local ID is left out of the fingerprint.
    static let places = CloudKind<SavedPlace>(
        id: AccountSyncMapper.placeId,
        fingerprint: { p in var q = p; q.id = ""; return CloudMerge.fingerprint(q) },
        adopt: { remote, local in
            var p = remote
            if let local { p.id = local.id } // keep this device's ID (start stop, shortcuts point to it)
            return p
        })

    static let lines = CloudKind<SavedLine>(id: \.id, fingerprint: { CloudMerge.fingerprint($0) })

    static let connections = CloudKind<SavedConnection>(
        id: AccountSyncMapper.connectionId,
        fingerprint: { c in
            var q = c
            q.from.id = ""
            q.to.id = ""
            return CloudMerge.fingerprint(q)
        })

    /// Saved places merged, then cleaned: one Home and one Work (the later one; the other stays as a saved place,
    /// unless it is saved as such already), and no two places with the same local ID.
    static func mergePlaces(local: [SavedPlace], remote: [CloudEntry<SavedPlace>], ledger: [String: CloudMark],
                            now: Date = .now, maxBytes: Int? = nil) -> CloudMergeResult<SavedPlace> {
        let first = CloudMerge.merge(local: local, remote: remote, ledger: ledger, kind: places, now: now, maxBytes: maxBytes)
        let fixed = uniqueIDs(oneHolderPerRole(first.local, ledger: first.ledger))
        guard fixed != first.local else { return first }
        var again = CloudMerge.merge(local: fixed, remote: first.remote, ledger: first.ledger, kind: places, now: now, maxBytes: maxBytes)
        again.localChanged = true
        again.remoteChanged = again.remoteChanged || first.remoteChanged
        return again
    }

    static func oneHolderPerRole(_ items: [SavedPlace], ledger: [String: CloudMark]) -> [SavedPlace] {
        var out = items
        for role in PlaceRole.allCases {
            let holders = out.indices.filter { out[$0].role == role }
            guard holders.count > 1 else { continue }
            let keeper = holders.max { a, b in
                (ledger[AccountSyncMapper.placeId(out[a])]?.at ?? .distantPast) < (ledger[AccountSyncMapper.placeId(out[b])]?.at ?? .distantPast)
            }!
            var drop: [Int] = []
            for i in holders where i != keeper {
                out[i].role = nil
                let id = AccountSyncMapper.placeId(out[i])
                if out.indices.contains(where: { $0 != i && out[$0].role == nil && AccountSyncMapper.placeId(out[$0]) == id }) { drop.append(i) }
            }
            for i in drop.sorted(by: >) { out.remove(at: i) }
        }
        return out
    }

    static func uniqueIDs(_ items: [SavedPlace]) -> [SavedPlace] {
        var seen = Set<String>()
        return items.map { p in
            var q = p
            if !seen.insert(q.id).inserted {
                q.id = "icloud|" + AccountSyncMapper.placeId(p)
                seen.insert(q.id)
            }
            return q
        }
    }
}

enum CloudTickets {
    /// The ticket's details and its code go to iCloud; the original (PDF or photo, up to 25 MB) and the logo stay on
    /// the device they were added on, as does the link to a first-version ticket.
    static let kind = CloudKind<TicketPass>(
        id: \.id,
        outgoing: { p in
            var q = p
            q.document = nil
            q.logo = nil
            q.legacyId = nil
            return q
        },
        fingerprint: { CloudMerge.fingerprint($0) },
        adopt: { remote, local in
            var p = remote
            p.document = local?.document
            p.logo = local?.logo
            p.legacyId = local?.legacyId
            return p
        },
        stamp: { $0.updatedAt })
}

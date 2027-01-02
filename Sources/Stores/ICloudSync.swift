// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation
import Observation

/// "Sync with iCloud" (wish #59): saved places, lines and connections, the settings that mean the same on every device,
/// tickets (details and code, not the original file) and upcoming trips (#498, `CloudTrips`; not reminders or the started
/// trip) in the person's own iCloud key-value store. Off until turned on in Settings → Data. Only offered when this build
/// is signed with the iCloud key-value entitlement: scripts/ci-sign.py then sets `PublitICloudSync` in Info.plist. Without
/// it nothing here runs. The merge itself is `CloudMerge`.
@MainActor
@Observable
final class ICloudSync {
    static let shared = ICloudSync()

    /// This build may use iCloud (entitlement signed in, see scripts/ci-sign.py).
    nonisolated static var isAvailable: Bool { Bundle.main.object(forInfoDictionaryKey: "PublitICloudSync") as? Bool == true }

    private(set) var isOn: Bool
    private(set) var lastSync: Date?
    var isActive: Bool { isOn && Self.isAvailable }

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private weak var favorites: FavoritesStore?
    @ObservationIgnored private weak var passes: PassStore?
    @ObservationIgnored private weak var trips: TripStore?
    /// Trips another device added, changed or deleted: reminders and Live Activities here follow (set by the app).
    @ObservationIgnored private var onTripChanges: ((CloudTripChanges) -> Void)?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var settingsPrint = ""
    @ObservationIgnored private var applying = false

    static let onKey = "publit.icloud.sync"
    private static let ledgerKey = "publit.icloud.ledger.v1"
    private static let lastSyncKey = "publit.icloud.lastSync"

    private var store: NSUbiquitousKeyValueStore { .default }

    private init() {
        isOn = defaults.bool(forKey: Self.onKey)
        lastSync = defaults.object(forKey: Self.lastSyncKey) as? Date
    }

    /// At launch: the stores whose items are synced.
    func attach(favorites: FavoritesStore, passes: PassStore, trips: TripStore, onTripChanges: @escaping (CloudTripChanges) -> Void) {
        self.favorites = favorites
        self.passes = passes
        self.trips = trips
        self.onTripChanges = onTripChanges
        guard isActive else { return }
        start()
        syncNow()
    }

    func setOn(_ on: Bool) {
        guard Self.isAvailable else { return }
        isOn = on
        defaults.set(on, forKey: Self.onKey)
        if on {
            start()
            syncNow()
        } else {
            // What is in iCloud stays there (other devices keep it); this device forgets what it agreed on,
            // so turning it on again only adds and never deletes.
            stop()
            defaults.removeObject(forKey: Self.ledgerKey)
            lastSync = nil
            defaults.removeObject(forKey: Self.lastSyncKey)
        }
    }

    /// A change here: sent a few seconds later, once.
    func syncSoon() {
        guard isActive, !applying else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.syncNow()
        }
    }

    /// Back in the app: fetch what other devices changed.
    func refresh() {
        guard isActive else { return }
        store.synchronize()
        syncNow()
    }

    private func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store,
                                            queue: .main) { [weak self] note in
            let reason = note.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            MainActor.assumeIsolated { self?.changedElsewhere(reason: reason) }
        })
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settingsMaybeChanged() }
        })
        settingsPrint = Self.settingsPrint(localSettings())
        store.synchronize()
    }

    private func stop() {
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers = []
        pending?.cancel()
    }

    private func changedElsewhere(reason: Int?) {
        switch reason ?? -1 {
        case NSUbiquitousKeyValueStoreAccountChange:
            // Another Apple account: start over as on a first sync (nothing here is deleted).
            defaults.removeObject(forKey: Self.ledgerKey)
        // Over iCloud's 1 MB (should not happen: every collection is trimmed to its budget, `CloudKeys.budget`).
        default: break
        }
        syncNow()
    }

    /// UserDefaults changes often (caches, positions); only a synced setting starts a sync.
    private func settingsMaybeChanged() {
        guard isActive, !applying else { return }
        let print = Self.settingsPrint(localSettings())
        guard print != settingsPrint else { return }
        settingsPrint = print
        syncSoon()
    }

    // MARK: Sync

    /// Both ways at once, per collection: iCloud's items merged into this device's, and the result back to iCloud.
    func syncNow() {
        guard isActive, let favorites, let passes, let trips else { return }
        applying = true
        defer { applying = false }
        var ledger = loadLedger()
        let now = Date()

        run(CloudKeys.places, SavedPlace.self, ledger: &ledger) { remote, marks in
            let r = CloudFavorites.mergePlaces(local: favorites.items, remote: remote, ledger: marks, now: now,
                                               maxBytes: CloudKeys.budget[CloudKeys.places])
            if r.localChanged { favorites.applyCloud(items: r.local) }
            return (r.remote, r.ledger, r.remoteChanged)
        }
        run(CloudKeys.lines, SavedLine.self, ledger: &ledger) { remote, marks in
            let r = CloudMerge.merge(local: favorites.lines, remote: remote, ledger: marks, kind: CloudFavorites.lines, now: now,
                                     maxBytes: CloudKeys.budget[CloudKeys.lines])
            if r.localChanged { favorites.applyCloud(lines: r.local) }
            return (r.remote, r.ledger, r.remoteChanged)
        }
        run(CloudKeys.connections, SavedConnection.self, ledger: &ledger) { remote, marks in
            let r = CloudMerge.merge(local: favorites.connections, remote: remote, ledger: marks, kind: CloudFavorites.connections,
                                     now: now, maxBytes: CloudKeys.budget[CloudKeys.connections])
            if r.localChanged { favorites.applyCloud(connections: r.local) }
            return (r.remote, r.ledger, r.remoteChanged)
        }
        run(CloudKeys.settings, CloudSetting.self, ledger: &ledger) { remote, marks in
            let local = localSettings()
            let r = CloudMerge.merge(local: local, remote: remote, ledger: marks, kind: CloudSettings.kind, now: now,
                                     maxBytes: CloudKeys.budget[CloudKeys.settings])
            if r.localChanged { applySettings(r.local, replacing: local) }
            return (r.remote, r.ledger, r.remoteChanged)
        }
        if Features.passes {
            run(CloudKeys.tickets, TicketPass.self, ledger: &ledger) { remote, marks in
                let r = CloudMerge.merge(local: passes.passes, remote: remote, ledger: marks, kind: CloudTickets.kind, now: now,
                                         maxBytes: CloudKeys.budget[CloudKeys.tickets])
                if r.localChanged { passes.applyCloud(r.local) }
                return (r.remote, r.ledger, r.remoteChanged)
            }
        }

        var tripChanges = CloudTripChanges()
        run(CloudKeys.trips, CloudTrip.self, ledger: &ledger) { remote, marks in
            let r = CloudTrips.merge(trips: trips.trips, startedId: trips.activeTripId, remote: remote, ledger: marks, now: now,
                                     maxBytes: CloudKeys.budget[CloudKeys.trips])
            if r.localChanged { trips.applyCloud(r.trips) }
            tripChanges = r.changes
            return (r.remote, r.ledger, r.remoteChanged)
        }

        saveLedger(ledger)
        if !tripChanges.isEmpty { onTripChanges?(tripChanges) }
        settingsPrint = Self.settingsPrint(localSettings())
        lastSync = now
        defaults.set(now, forKey: Self.lastSyncKey)
    }

    /// One collection: read, merge, write back only when iCloud's copy changes. A copy this version cannot read
    /// (written by a newer Publit) is left alone.
    private func run<Value: Codable>(_ key: String, _ type: Value.Type, ledger: inout [String: [String: CloudMark]],
                            merge: ([CloudEntry<Value>], [String: CloudMark]) -> ([CloudEntry<Value>], [String: CloudMark], Bool)) {
        guard let remote = CloudMerge.decode(store.data(forKey: key), as: Value.self) else { return }
        let (entries, marks, changed) = merge(remote, ledger[key] ?? [:])
        if changed, let data = CloudMerge.encode(entries) { store.set(data, forKey: key) }
        ledger[key] = marks
    }

    private func loadLedger() -> [String: [String: CloudMark]] {
        defaults.data(forKey: Self.ledgerKey).flatMap { try? JSONDecoder().decode([String: [String: CloudMark]].self, from: $0) } ?? [:]
    }

    private func saveLedger(_ ledger: [String: [String: CloudMark]]) {
        if let data = try? JSONEncoder().encode(ledger) { defaults.set(data, forKey: Self.ledgerKey) }
    }

    // MARK: Settings

    /// The synced settings this device has set (a setting never changed keeps its default and is not sent).
    private func localSettings() -> [CloudSetting] {
        CloudSettings.keys.compactMap { key in
            guard let value = defaults.object(forKey: key),
                  let data = try? PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0) else { return nil }
            return CloudSetting(key: key, plist: data)
        }
    }

    private func applySettings(_ settings: [CloudSetting], replacing old: [CloudSetting]) {
        let before = Dictionary(old.map { ($0.key, $0.plist) }, uniquingKeysWith: { a, _ in a })
        for s in settings where before[s.key] != s.plist {
            if let value = try? PropertyListSerialization.propertyList(from: s.plist, options: [], format: nil) {
                defaults.set(value, forKey: s.key)
            }
        }
        let now = Set(settings.map(\.key))
        for key in before.keys where !now.contains(key) { defaults.removeObject(forKey: key) }
    }

    private static func settingsPrint(_ settings: [CloudSetting]) -> String {
        settings.map { "\($0.key)=\($0.plist.base64EncodedString())" }.joined(separator: "&")
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// iCloud sync (wish #59): the per-item merge (last writer wins), first syncs that never delete, deletions,
/// Home/Work on two devices, and tickets without their originals.
final class ICloudSyncTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_796_112_000) // 2026-12-01 08:00 UTC

    private func place(_ id: String, _ name: String, stop: Bool = true, lat: Double = 48.2, role: PlaceRole? = nil) -> SavedPlace {
        var p = SavedPlace(id: id, name: name, subtitle: nil, lat: lat, lon: 16.37, stopId: stop ? id : nil)
        p.role = role
        return p
    }

    private struct Device {
        var places: [SavedPlace]
        var ledger: [String: CloudMark] = [:]
    }

    /// One sync of `device` against `cloud` at `now`; returns the cloud afterwards.
    @discardableResult
    private func sync(_ device: inout Device, _ cloud: inout [CloudEntry<SavedPlace>], at now: Date) -> CloudMergeResult<SavedPlace> {
        let r = CloudFavorites.mergePlaces(local: device.places, remote: cloud, ledger: device.ledger, now: now)
        device.places = r.local
        device.ledger = r.ledger
        if r.remoteChanged { cloud = r.remote }
        return r
    }

    private func names(_ places: [SavedPlace]) -> [String] { places.map(\.name).sorted() }

    func testFirstSyncOfTwoDevicesKeepsEverythingFromBoth() {
        var cloud: [CloudEntry<SavedPlace>] = []
        var a = Device(places: [place("s1", "Karlsplatz"), place("s2", "Praterstern")])
        var b = Device(places: [place("s3", "Westbahnhof")])
        sync(&a, &cloud, at: t0)
        sync(&b, &cloud, at: t0.addingTimeInterval(60))
        sync(&a, &cloud, at: t0.addingTimeInterval(120))
        XCTAssertEqual(names(a.places), ["Karlsplatz", "Praterstern", "Westbahnhof"])
        XCTAssertEqual(names(b.places), ["Karlsplatz", "Praterstern", "Westbahnhof"])
        // Own order first, new items at the end.
        XCTAssertEqual(b.places.first?.name, "Westbahnhof")
    }

    func testFirstSyncIgnoresDeletionsOfItemsThisDeviceNeverSynced() {
        // Another device deleted Karlsplatz long ago; this device still has it and joins now.
        let gone = CloudEntry<SavedPlace>(id: AccountSyncMapper.placeId(place("s1", "Karlsplatz")), at: t0.addingTimeInterval(3600), value: nil)
        var cloud = [gone]
        var d = Device(places: [place("s1", "Karlsplatz")])
        let r = sync(&d, &cloud, at: t0) // even with a deletion "in the future" (clock skew)
        XCTAssertEqual(names(d.places), ["Karlsplatz"])
        XCTAssertFalse(r.localChanged)
        XCTAssertNotNil(cloud.first { $0.id == gone.id }?.value, "the item goes back to iCloud")
    }

    func testDeletionOnOneDeviceReachesTheOther() {
        var cloud: [CloudEntry<SavedPlace>] = []
        var a = Device(places: [place("s1", "Karlsplatz"), place("s2", "Praterstern")])
        var b = Device(places: [])
        sync(&a, &cloud, at: t0)
        sync(&b, &cloud, at: t0.addingTimeInterval(10))
        XCTAssertEqual(b.places.count, 2)
        a.places.removeAll { $0.name == "Praterstern" }
        sync(&a, &cloud, at: t0.addingTimeInterval(20))
        let r = sync(&b, &cloud, at: t0.addingTimeInterval(30))
        XCTAssertTrue(r.localChanged)
        XCTAssertEqual(names(b.places), ["Karlsplatz"])
        // A deleted item stays deleted on the next round (the deletion is remembered, not re-uploaded).
        sync(&a, &cloud, at: t0.addingTimeInterval(40))
        XCTAssertEqual(names(a.places), ["Karlsplatz"])
    }

    func testLaterEditWinsPerItem() {
        var cloud: [CloudEntry<SavedPlace>] = []
        var a = Device(places: [place("s1", "Karlsplatz"), place("s2", "Praterstern")])
        var b = Device(places: [])
        sync(&a, &cloud, at: t0)
        sync(&b, &cloud, at: t0.addingTimeInterval(10))
        // A renames s1 first, B renames s1 later and s2 is renamed only on A.
        a.places[0].name = "Karlsplatz (A)"
        a.places[1].name = "Praterstern (A)"
        sync(&a, &cloud, at: t0.addingTimeInterval(100))
        b.places[b.places.firstIndex { $0.stopId == "s1" }!].name = "Karlsplatz (B)"
        sync(&b, &cloud, at: t0.addingTimeInterval(200))
        sync(&a, &cloud, at: t0.addingTimeInterval(300))
        XCTAssertEqual(names(a.places), ["Karlsplatz (B)", "Praterstern (A)"])
        XCTAssertEqual(names(b.places), ["Karlsplatz (B)", "Praterstern (A)"])
    }

    func testDeleteAgainstLaterEditKeepsTheEdit() {
        var cloud: [CloudEntry<SavedPlace>] = []
        var a = Device(places: [place("s1", "Karlsplatz")])
        var b = Device(places: [])
        sync(&a, &cloud, at: t0)
        sync(&b, &cloud, at: t0.addingTimeInterval(10))
        a.places = []
        sync(&a, &cloud, at: t0.addingTimeInterval(100)) // deleted on A
        b.places[0].name = "Karlsplatz U1"
        // B edited it before it saw the deletion, and syncs later: the later change counts, it comes back on A.
        sync(&b, &cloud, at: t0.addingTimeInterval(200))
        XCTAssertEqual(names(b.places), ["Karlsplatz U1"])
        sync(&a, &cloud, at: t0.addingTimeInterval(300))
        XCTAssertEqual(names(a.places), ["Karlsplatz U1"])
    }

    func testDifferentOrderOnTwoDevicesDoesNotRewriteICloud() {
        var cloud: [CloudEntry<SavedPlace>] = []
        var a = Device(places: [place("s1", "Karlsplatz"), place("s2", "Praterstern")])
        var b = Device(places: [])
        sync(&a, &cloud, at: t0)
        sync(&b, &cloud, at: t0.addingTimeInterval(10))
        b.places.reverse()
        let r = sync(&b, &cloud, at: t0.addingTimeInterval(20))
        XCTAssertFalse(r.remoteChanged)
        XCTAssertFalse(sync(&a, &cloud, at: t0.addingTimeInterval(30)).remoteChanged)
    }

    func testOneHomeAfterHomeWasSetOnTwoDevices() {
        var cloud: [CloudEntry<SavedPlace>] = []
        var a = Device(places: [place("h1", "Wohnung A", stop: false, lat: 48.1, role: .home)])
        sync(&a, &cloud, at: t0)
        var b = Device(places: [])
        sync(&b, &cloud, at: t0.addingTimeInterval(10))
        // B moves house later.
        b.places = [place("h2", "Neue Wohnung", stop: false, lat: 48.3, role: .home)]
        sync(&b, &cloud, at: t0.addingTimeInterval(100))
        sync(&a, &cloud, at: t0.addingTimeInterval(200))
        XCTAssertEqual(a.places.filter { $0.role == .home }.map(\.name), ["Neue Wohnung"])
        // Concurrent Homes: both devices end with one Home, the old one kept as a plain place.
        var c = Device(places: [place("h3", "Ferienwohnung", stop: false, lat: 47.0, role: .home)])
        sync(&c, &cloud, at: t0.addingTimeInterval(300))
        XCTAssertEqual(c.places.filter { $0.role == .home }.count, 1)
        XCTAssertEqual(c.places.filter { $0.role == .home }.first?.name, "Ferienwohnung")
        XCTAssertTrue(c.places.contains { $0.name == "Neue Wohnung" && $0.role == nil })
        sync(&a, &cloud, at: t0.addingTimeInterval(400))
        XCTAssertEqual(a.places.filter { $0.role == .home }.map(\.name), ["Ferienwohnung"])
        XCTAssertTrue(a.places.contains { $0.name == "Neue Wohnung" && $0.role == nil })
    }

    func testSamePlaceWithOtherLocalIDsIsOneItemAndDoesNotLoop() {
        // The same stop came to B through the Publit account under another local ID.
        var cloud: [CloudEntry<SavedPlace>] = []
        var a = Device(places: [place("s1", "Karlsplatz")])
        var other = place("s1", "Karlsplatz")
        other.id = "sync:place-abc"
        var b = Device(places: [other])
        sync(&a, &cloud, at: t0)
        sync(&b, &cloud, at: t0.addingTimeInterval(10))
        XCTAssertEqual(b.places.map(\.id), ["sync:place-abc"], "one item, B keeps its own ID")
        XCTAssertFalse(sync(&b, &cloud, at: t0.addingTimeInterval(20)).remoteChanged)
        XCTAssertFalse(sync(&a, &cloud, at: t0.addingTimeInterval(30)).remoteChanged)
    }

    func testTicketsSyncWithoutTheirOriginalAndKeepItOnTheirOwnDevice() {
        var pass = TicketPass(id: "P1", title: "KlimaTicket", category: .subscription,
                              barcode: .init(format: .qr, message: "KT-123"), createdAt: t0)
        pass.document = .init(file: "P1.pdf", kind: .pdf, page: 0)
        pass.logo = .init(file: "P1-logo.png", source: nil)
        let a = CloudMerge.merge(local: [pass], remote: [], ledger: [:], kind: CloudTickets.kind, now: t0)
        XCTAssertNil(a.remote.first?.value?.document)
        XCTAssertNil(a.remote.first?.value?.logo)
        XCTAssertEqual(a.remote.first?.value?.barcode?.message, "KT-123")

        // B gets it without the file, edits the title later.
        var b = CloudMerge.merge(local: [], remote: a.remote, ledger: [:], kind: CloudTickets.kind, now: t0.addingTimeInterval(10))
        XCTAssertEqual(b.local.first?.title, "KlimaTicket")
        XCTAssertNil(b.local.first?.document)
        var edited = b.local[0]
        edited.title = "KlimaTicket Ö"
        edited.updatedAt = t0.addingTimeInterval(50)
        b = CloudMerge.merge(local: [edited], remote: b.remote, ledger: b.ledger, kind: CloudTickets.kind, now: t0.addingTimeInterval(60))
        XCTAssertTrue(b.remoteChanged)
        XCTAssertEqual(b.remote.first?.at, t0.addingTimeInterval(50), "the ticket's own edit time counts")

        // Back on A: the new title, and A's original stays with it.
        let back = CloudMerge.merge(local: [pass], remote: b.remote, ledger: a.ledger, kind: CloudTickets.kind, now: t0.addingTimeInterval(100))
        XCTAssertEqual(back.local.first?.title, "KlimaTicket Ö")
        XCTAssertEqual(back.local.first?.document?.file, "P1.pdf")
        XCTAssertEqual(back.local.first?.logo?.file, "P1-logo.png")
        XCTAssertFalse(back.remoteChanged)
    }

    func testTrimKeepsDeletionsAndNewestItemsWithinTheBudget() {
        let big = String(repeating: "x", count: 400)
        var entries: [CloudEntry<SavedPlace>] = (0..<10).map { i in
            CloudEntry(id: "p\(i)", at: t0.addingTimeInterval(Double(i)), value: place("s\(i)", big + "\(i)"))
        }
        entries.append(CloudEntry(id: "gone", at: t0, value: nil))
        let kept = CloudMerge.trim(entries, maxBytes: 2_000)
        XCTAssertTrue(kept.contains { $0.id == "gone" })
        XCTAssertTrue(kept.contains { $0.id == "p9" })
        XCTAssertFalse(kept.contains { $0.id == "p0" })
        XCTAssertLessThanOrEqual(CloudMerge.encode(kept)!.count, 2_000)
        // Absence (trimmed out) never deletes on another device.
        let r = CloudMerge.merge(local: [place("s0", big + "0")], remote: kept, ledger: [:], kind: CloudFavorites.places, now: t0)
        XCTAssertTrue(r.local.contains { $0.stopId == "s0" })
    }

    func testOldDeletionsAreForgotten() {
        let old = CloudEntry<SavedPlace>(id: "x", at: t0, value: nil)
        let r = CloudMerge.merge(local: [], remote: [old], ledger: [:], kind: CloudFavorites.places,
                                 now: t0.addingTimeInterval(CloudMerge.tombstoneLife + 1))
        XCTAssertTrue(r.remote.isEmpty)
        XCTAssertTrue(r.remoteChanged)
    }

    func testUnreadableICloudCopyIsLeftAlone() {
        XCTAssertNil(CloudMerge.decode(Data("{\"future\":1}".utf8), as: SavedPlace.self))
        XCTAssertEqual(CloudMerge.decode(nil, as: SavedPlace.self)?.count, 0)
    }

    func testSettingsLastWriterWinsAndDeviceOnlySettingsStayOut() {
        func setting(_ key: String, _ value: Any) -> CloudSetting {
            CloudSetting(key: key, plist: try! PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0))
        }
        let a = CloudMerge.merge(local: [setting("mapBase", "satellite")], remote: [], ledger: [:], kind: CloudSettings.kind, now: t0)
        var b = CloudMerge.merge(local: [setting("mapBase", "standard"), setting("mapPOI", true)], remote: a.remote, ledger: [:],
                                 kind: CloudSettings.kind, now: t0.addingTimeInterval(10))
        // Joining: what the other device set is taken, what only this one set goes up.
        XCTAssertEqual(b.local.first { $0.key == "mapBase" }, setting("mapBase", "satellite"))
        XCTAssertEqual(b.remote.count, 2)
        b = CloudMerge.merge(local: [setting("mapBase", "standard"), setting("mapPOI", true)], remote: b.remote, ledger: b.ledger,
                             kind: CloudSettings.kind, now: t0.addingTimeInterval(20))
        XCTAssertEqual(b.remote.first { $0.id == "mapBase" }?.value, setting("mapBase", "standard"))

        for key in ["googleAPIKey", "lineAlerts", DelayWatch.defaultsKey, "autoRideDetection", "calendarSuggestions", "smartOwnWalkingSpeed",
                    "smartMeasuredSpeed", "publit.watch.tickets", "publit.icloud.sync"] {
            XCTAssertFalse(CloudSettings.keys.contains(key), key)
        }
        XCTAssertEqual(Set(CloudSettings.keys).count, CloudSettings.keys.count)
    }

    func testICloudBudgetsFitTheStore() {
        XCTAssertLessThanOrEqual(CloudKeys.budget.values.reduce(0, +), 1_000_000)
    }
}

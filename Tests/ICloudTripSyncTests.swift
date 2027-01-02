// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import XCTest
@testable import Publit

/// Upcoming trips in the iCloud sync (#498): planned on the iPad, there on the iPhone. What must not happen matters
/// most: no trip lost, no device-only state on the other device, no write for a live refresh.
final class ICloudTripSyncTests: XCTestCase {
    /// The fixture's first route leaves 2026-10-07 06:15 UTC.
    private let start = Date(timeIntervalSince1970: 1_791_353_700)
    private var t0: Date { start.addingTimeInterval(-10 * 24 * 3600) }

    private func route(_ fixture: String = "plan_muc", _ index: Int = 0, later seconds: TimeInterval = 0) throws -> Itinerary {
        let plan = try TransitousClient.makeDecoder().decode(PlanResponse.self, from: Fixtures.data(fixture))
        return moved(plan.itineraries[index], by: seconds, timetable: true)
    }

    /// The route at another time (`timetable`), or the same rides running late.
    private func moved(_ it: Itinerary, by seconds: TimeInterval, timetable: Bool) -> Itinerary {
        guard seconds != 0 else { return it }
        var out = it
        out.startTime += seconds
        out.endTime += seconds
        out.legs = it.legs.map { leg in
            var l = leg
            l.startTime += seconds
            l.endTime += seconds
            if timetable {
                l.scheduledStartTime += seconds
                l.scheduledEndTime += seconds
            } else if l.isTransit {
                l.realTime = true
            }
            return l
        }
        return out
    }

    private func trip(_ id: String, _ it: Itinerary, saved: TimeInterval = -3600) -> SavedTrip {
        SavedTrip(id: id, itinerary: it, fromName: "Home", toName: "Airport", savedAt: t0.addingTimeInterval(saved))
    }

    private struct Device {
        var trips: [SavedTrip] = []
        var ledger: [String: CloudMark] = [:]
        var started: String?
    }

    /// One sync of `device`; iCloud goes through its JSON form as in the app. Returns what changed here.
    @discardableResult
    private func sync(_ device: inout Device, _ cloud: inout Data?, at now: Date, maxBytes: Int? = nil) throws -> CloudTrips.Result {
        let remote = try XCTUnwrap(CloudMerge.decode(cloud, as: CloudTrip.self))
        let r = CloudTrips.merge(trips: device.trips, startedId: device.started, remote: remote, ledger: device.ledger,
                                 now: now, maxBytes: maxBytes)
        device.trips = r.trips
        device.ledger = r.ledger
        if r.remoteChanged { cloud = try XCTUnwrap(CloudMerge.encode(r.remote)) }
        return r
    }

    private func ids(_ d: Device) -> [String] { d.trips.map(\.id).sorted() }

    // MARK: Adding

    func testATripPlannedOnTheIPadAppearsOnTheIPhone() throws {
        var cloud: Data?
        var pad = Device(trips: [trip("a", try route())])
        var phone = Device()
        try sync(&pad, &cloud, at: t0)
        let r = try sync(&phone, &cloud, at: t0 + 60)
        XCTAssertEqual(r.changes.added.map(\.id), ["a"])
        let got = try XCTUnwrap(phone.trips.first), sent = pad.trips[0]
        XCTAssertEqual(got.fromName, "Home")
        XCTAssertEqual(got.itinerary.id, sent.itinerary.id, "live times are fetched with it")
        XCTAssertEqual(got.itinerary.legs.count, sent.itinerary.legs.count)
        XCTAssertEqual(got.startTime, sent.startTime)
        XCTAssertEqual(got.endTime, sent.endTime)
        XCTAssertEqual(got.itinerary.transitLegs.first?.intermediateStops?.map(\.name),
                       sent.itinerary.transitLegs.first?.intermediateStops?.map(\.name))
        XCTAssertGreaterThan(got.itinerary.transitLegs[0].legGeometry.coordinates.count, 2, "the map still has its line")
        XCTAssertEqual(TripStore.matchKey(got.itinerary), TripStore.matchKey(sent.itinerary))
    }

    func testFirstSyncOfTwoDevicesOnlyAdds() throws {
        var cloud: Data?
        var pad = Device(trips: [trip("a", try route())])
        var phone = Device(trips: [trip("b", try route(later: 86_400))])
        try sync(&pad, &cloud, at: t0)
        try sync(&phone, &cloud, at: t0 + 60)
        try sync(&pad, &cloud, at: t0 + 120)
        XCTAssertEqual(ids(pad), ["a", "b"])
        XCTAssertEqual(ids(phone), ["a", "b"])
    }

    func testDeviceOnlyStateStaysOnItsDevice() throws {
        var cloud: Data?
        var mine = trip("a", try route())
        mine.followLive = true
        mine.refreshedAt = t0
        var pad = Device(trips: [mine], started: "a")
        var phone = Device()
        try sync(&pad, &cloud, at: t0)
        try sync(&phone, &cloud, at: t0 + 60)
        XCTAssertNil(phone.trips[0].followLive)
        XCTAssertNil(phone.trips[0].refreshedAt)
        XCTAssertEqual(pad.trips[0].followLive, true)
    }

    func testTheSameRouteSavedOnBothDevicesStaysOneTrip() throws {
        var cloud: Data?
        var pad = Device(trips: [trip("z", try route())])
        var phone = Device(trips: [trip("a", try route())])
        try sync(&pad, &cloud, at: t0)
        let r = try sync(&phone, &cloud, at: t0 + 60)
        XCTAssertEqual(ids(phone), ["a"], "each device keeps its own ID (reminders, tickets point to it)")
        XCTAssertFalse(r.remoteChanged)
        XCTAssertFalse(try sync(&pad, &cloud, at: t0 + 120).remoteChanged)
        XCTAssertEqual(ids(pad), ["z"])
        // Deleted on one, gone on the other, although the IDs differ.
        phone.trips = []
        try sync(&phone, &cloud, at: t0 + 180)
        XCTAssertEqual(try sync(&pad, &cloud, at: t0 + 240).changes.removed.map(\.id), ["z"])
    }

    func testSameRouteSentByBothAtOnceSettlesWithoutLosingIt() throws {
        // Both wrote before they saw the other's list: iCloud keeps the last one.
        var padCloud: Data?, phoneCloud: Data?
        var pad = Device(trips: [trip("a", try route())])
        var phone = Device(trips: [trip("b", try route())])
        try sync(&pad, &padCloud, at: t0)
        try sync(&phone, &phoneCloud, at: t0 + 1)
        var cloud = phoneCloud
        for i in 1...3 {
            try sync(&pad, &cloud, at: t0 + Double(i * 20))
            try sync(&phone, &cloud, at: t0 + Double(i * 20 + 10))
        }
        XCTAssertEqual(ids(pad), ["a"])
        XCTAssertEqual(ids(phone), ["b"])
        XCTAssertFalse(try sync(&pad, &cloud, at: t0 + 100).remoteChanged)
        XCTAssertFalse(try sync(&phone, &cloud, at: t0 + 110).remoteChanged)
    }

    // MARK: Changing

    func testANewConnectionReachesTheOtherDeviceAndKeepsItsReminder() throws {
        var cloud: Data?
        var pad = Device(trips: [trip("a", try route())])
        var phone = Device()
        try sync(&pad, &cloud, at: t0)
        try sync(&phone, &cloud, at: t0 + 10)
        phone.trips[0].followLive = true
        pad.trips[0].itinerary = try route(later: 7200)
        XCTAssertTrue(try sync(&pad, &cloud, at: t0 + 20).remoteChanged)
        let r = try sync(&phone, &cloud, at: t0 + 30)
        XCTAssertEqual(r.changes.replaced.count, 1)
        XCTAssertEqual(r.changes.replaced.first?.old.startTime, start)
        XCTAssertEqual(phone.trips[0].startTime, start + 7200)
        XCTAssertEqual(phone.trips[0].followLive, true)
        XCTAssertTrue(r.changes.removed.isEmpty && r.changes.added.isEmpty)
    }

    func testLaterChangeWins() throws {
        var cloud: Data?
        var pad = Device(trips: [trip("a", try route())])
        var phone = Device()
        try sync(&pad, &cloud, at: t0)
        try sync(&phone, &cloud, at: t0 + 10)
        pad.trips[0].itinerary = try route(later: 3600)
        try sync(&pad, &cloud, at: t0 + 20)
        phone.trips[0].itinerary = try route(later: 7200)
        try sync(&phone, &cloud, at: t0 + 30)
        try sync(&pad, &cloud, at: t0 + 40)
        XCTAssertEqual(pad.trips[0].startTime, start + 7200)
        XCTAssertEqual(phone.trips[0].startTime, start + 7200)
    }

    func testALiveRefreshIsNotAChange() throws {
        var cloud: Data?
        var pad = Device(trips: [trip("a", try route())])
        var phone = Device()
        try sync(&pad, &cloud, at: t0)
        try sync(&phone, &cloud, at: t0 + 10)
        let before = cloud

        var late = moved(try route(), by: 420, timetable: false)
        late.legs[1].alerts = [Alert(headerText: "Works", descriptionText: "", url: nil)]
        late.legs[1].from.track = "9"
        phone.trips[0].itinerary = late
        phone.trips[0].refreshedAt = start
        XCTAssertEqual(CloudTrips.fingerprint(phone.trips[0]), CloudTrips.fingerprint(pad.trips[0]))
        XCTAssertEqual(CloudTrips.watched(phone.trips, now: t0), CloudTrips.watched(pad.trips, now: t0))
        let r = try sync(&phone, &cloud, at: t0 + 20)
        XCTAssertFalse(r.remoteChanged)
        XCTAssertFalse(r.localChanged)
        XCTAssertEqual(phone.trips[0].endTime, start + 42 * 60 + 420, "its own live times stay")
        XCTAssertFalse(try sync(&pad, &cloud, at: t0 + 30).localChanged)
        XCTAssertEqual(cloud, before)
    }

    func testADelayedTripGoesOutByTheTimetable() throws {
        var cloud: Data?
        var late = moved(try route(), by: 420, timetable: false)
        late.legs[1].cancelled = true
        var pad = Device(trips: [trip("a", late)])
        var phone = Device()
        try sync(&pad, &cloud, at: t0)
        try sync(&phone, &cloud, at: t0 + 10)
        let got = phone.trips[0].itinerary
        XCTAssertEqual(got.startTime, start)
        XCTAssertEqual(got.endTime, start + 42 * 60)
        XCTAssertFalse(got.hasRealtime)
        XCTAssertFalse(got.isCancelled)
        XCTAssertEqual(got.legs[0].endTime, got.legs[1].startTime, "the walk ends when the train leaves")
    }

    // MARK: Deleting and expiring

    func testADeletionReachesTheOtherDevice() throws {
        var cloud: Data?
        var pad = Device(trips: [trip("a", try route()), trip("b", try route(later: 86_400))])
        var phone = Device()
        try sync(&pad, &cloud, at: t0)
        try sync(&phone, &cloud, at: t0 + 10)
        pad.trips.removeAll { $0.id == "a" }
        try sync(&pad, &cloud, at: t0 + 20)
        let r = try sync(&phone, &cloud, at: t0 + 30)
        XCTAssertEqual(r.changes.removed.map(\.id), ["a"], "its reminders are cancelled with it")
        XCTAssertEqual(ids(phone), ["b"])
        try sync(&pad, &cloud, at: t0 + 40)
        XCTAssertEqual(ids(pad), ["b"], "it does not come back")
    }

    func testAPastTripIsNeitherDeletedNorSent() throws {
        var cloud: Data?
        var pad = Device(trips: [trip("a", try route())])
        var phone = Device()
        try sync(&pad, &cloud, at: t0)
        try sync(&phone, &cloud, at: t0 + 10)
        let after = start + 24 * 3600
        XCTAssertFalse(try sync(&pad, &cloud, at: after).localChanged)
        XCTAssertFalse(try sync(&phone, &cloud, at: after + 10).localChanged)
        // Tidied up in the past trips of one device: the other keeps its own.
        pad.trips = []
        try sync(&pad, &cloud, at: after + 20)
        XCTAssertFalse(try sync(&phone, &cloud, at: after + 30).localChanged)
        XCTAssertEqual(ids(phone), ["a"])
        // A new device does not get trips that are over, and past trips never go up.
        var new = Device()
        try sync(&new, &cloud, at: after + 40)
        XCTAssertTrue(new.trips.isEmpty)
        var empty: Data?
        var old = Device(trips: [trip("old", try route())])
        XCTAssertFalse(try sync(&old, &empty, at: after).remoteChanged)
        XCTAssertNil(empty)
    }

    func testTripsThatAreOverLeaveICloudWithTheNextChange() throws {
        var cloud: Data?
        var pad = Device(trips: [trip("a", try route())])
        try sync(&pad, &cloud, at: t0)
        let after = start + 24 * 3600
        XCTAssertFalse(try sync(&pad, &cloud, at: after).remoteChanged, "no write only to tidy up")
        pad.trips.append(trip("b", try route(later: 5 * 86_400)))
        try sync(&pad, &cloud, at: after + 10)
        XCTAssertEqual(CloudMerge.decode(cloud, as: CloudTrip.self)?.map(\.id), ["b"])
        XCTAssertEqual(ids(pad), ["a", "b"])
    }

    func testTheStartedTripIsLeftAloneUntilItEnds() throws {
        var cloud: Data?
        var pad = Device(trips: [trip("a", try route())])
        var phone = Device()
        try sync(&pad, &cloud, at: t0)
        try sync(&phone, &cloud, at: t0 + 10)
        phone.started = "a"
        pad.trips = []
        try sync(&pad, &cloud, at: t0 + 20)
        let held = cloud
        let r = try sync(&phone, &cloud, at: t0 + 30)
        XCTAssertFalse(r.localChanged)
        XCTAssertEqual(ids(phone), ["a"])
        XCTAssertEqual(cloud, held, "and the deletion is not undone")
        phone.started = nil
        try sync(&phone, &cloud, at: t0 + 40)
        XCTAssertTrue(phone.trips.isEmpty)
    }

    func testAStartedTripStillSendsItsOwnNewConnection() throws {
        var cloud: Data?
        var phone = Device(trips: [trip("a", try route())], started: "a")
        var pad = Device()
        try sync(&phone, &cloud, at: t0)
        try sync(&pad, &cloud, at: t0 + 10)
        phone.trips[0].itinerary = try route(later: 1800)
        try sync(&phone, &cloud, at: t0 + 20)
        try sync(&pad, &cloud, at: t0 + 30)
        XCTAssertEqual(pad.trips[0].startTime, start + 1800)
    }

    func testTurningSyncOffAndOnDeletesNothing() throws {
        var cloud: Data?
        var pad = Device(trips: [trip("a", try route())])
        var phone = Device()
        try sync(&pad, &cloud, at: t0)
        try sync(&phone, &cloud, at: t0 + 10)
        pad.trips = []
        try sync(&pad, &cloud, at: t0 + 20)
        phone.ledger = [:]
        try sync(&phone, &cloud, at: t0 + 30)
        XCTAssertEqual(ids(phone), ["a"])
    }

    // MARK: Size

    func testWhenNotAllFitTheNearestGoFirstAndNothingIsLost() throws {
        var cloud: Data?
        #if canImport(Darwin)
        let budget = 12_000
        #else
        let budget = 60_000 // without zlib (CloudTrips.swift) a trip takes several times the space
        #endif
        // Saved in reverse, so the newest entries are not the nearest.
        let many = try (0..<30).reversed().map { trip("t\($0)", try route(later: Double($0) * 86_400)) }
        var pad = Device(trips: many)
        try sync(&pad, &cloud, at: t0, maxBytes: budget)
        XCTAssertEqual(pad.trips.count, 30)
        XCTAssertLessThanOrEqual(try XCTUnwrap(cloud).count, budget)
        let sent = Set(try XCTUnwrap(CloudMerge.decode(cloud, as: CloudTrip.self)).map(\.id))
        XCTAssertGreaterThan(sent.count, 1)
        XCTAssertEqual(sent, Set((0..<sent.count).map { "t\($0)" }))

        var phone = Device()
        try sync(&phone, &cloud, at: t0 + 10, maxBytes: budget)
        XCTAssertEqual(Set(ids(phone)), sent)
        XCTAssertFalse(try sync(&pad, &cloud, at: t0 + 20, maxBytes: budget).remoteChanged, "no writing in turn")
        XCTAssertEqual(pad.trips.count, 30)
        // The next ones move up once the first are over.
        let later = start + 3 * 86_400
        try sync(&pad, &cloud, at: later, maxBytes: budget)
        try sync(&phone, &cloud, at: later + 10, maxBytes: budget)
        XCTAssertGreaterThan(phone.trips.count, sent.count)
    }

    func testRealTripsAreSmallInICloud() throws {
        let fixtures = ["plan", "plan_muc", "plan_roma", "plan_rental", "plan_park_ride", "plan_park_ride_krems", "plan_walk_steps",
                        "plan_paris_shape_detours"]
        for name in fixtures {
            let size = try XCTUnwrap(CloudMerge.encode([CloudEntry(id: "x", at: t0, value: CloudTrip(trip("x", try route(name))))])).count
            #if canImport(Darwin)
            XCTAssertLessThan(size, 8_000, name)
            #endif
        }
    }

    // MARK: Store

    @MainActor
    func testTheStoreTakesTheMergedListAndKeepsWhatIsItsOwn() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TripStore(directory: dir)
        let ahead = Date.now.timeIntervalSince(start) + 86_400
        let a = store.save(try route(later: ahead), from: "A", to: "B")
        let b = store.save(try route("plan_roma", later: ahead), from: "A", to: "B")
        XCTAssertNotEqual(a.id, b.id)
        store.markForRemoval(a.id)
        store.applyCloud([b])
        XCTAssertEqual(store.trips.map(\.id), [b.id])
        XCTAssertFalse(store.isPendingRemoval(a.id))
        XCTAssertEqual(TripStore(directory: dir).trips.map(\.id), [b.id])
    }
}

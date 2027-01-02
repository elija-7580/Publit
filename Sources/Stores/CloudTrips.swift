// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

// Upcoming trips in the iCloud sync (#498): planned on the iPad, there on the iPhone. The merge is `CloudMerge`; what
// is particular about trips is here. A trip changes by itself (live times) and ends by itself, and neither is an edit:
// only its rides by the timetable count as its content, and a trip that is over leaves the sync on every device
// without being deleted on any.

/// A trip as it goes to iCloud: by the timetable, without what belongs to one device or is fetched again, compressed.
struct CloudTrip: Codable {
    let trip: SavedTrip
    /// The form it came in from iCloud, sent back unchanged (no second loss, no work).
    private let wire: Wire?

    private struct Wire: Codable {
        /// JSON of the trip, zlib (Apple platforms).
        var z: Data?
        /// The same uncompressed, where there is no zlib.
        var j: Data?
    }

    private struct Unreadable: Error {}

    init(_ trip: SavedTrip) {
        self.trip = trip
        wire = nil
    }

    init(from decoder: Decoder) throws {
        let wire = try Wire(from: decoder)
        guard let json = wire.j ?? wire.z.flatMap(Self.inflate) else { throw Unreadable() }
        trip = try JSONDecoder().decode(SavedTrip.self, from: json)
        self.wire = wire
    }

    func encode(to encoder: Encoder) throws {
        if let wire { return try wire.encode(to: encoder) }
        let json = try CloudMerge.encoder.encode(trip.forCloud())
        let packed = Self.deflate(json)
        try Wire(z: packed, j: packed == nil ? json : nil).encode(to: encoder)
    }

    private static func deflate(_ data: Data) -> Data? {
        #if canImport(Darwin)
        return try? (data as NSData).compressed(using: .zlib) as Data
        #else
        return nil
        #endif
    }

    private static func inflate(_ data: Data) -> Data? {
        #if canImport(Darwin)
        return try? (data as NSData).decompressed(using: .zlib) as Data
        #else
        return nil
        #endif
    }
}

/// What a sync changed in this device's trips: reminders and Live Activities follow (`TripSession.follow(cloud:in:)`).
struct CloudTripChanges {
    var removed: [SavedTrip] = []
    var replaced: [(old: SavedTrip, new: SavedTrip)] = []
    var added: [SavedTrip] = []

    var isEmpty: Bool { removed.isEmpty && replaced.isEmpty && added.isEmpty }
}

enum CloudTrips {
    /// Deletions matter until the trip would be over, also for a trip planned months ahead and a device that was
    /// off for as long: forgotten earlier, that device would bring the trip back.
    static let tombstoneLife: TimeInterval = 365 * 24 * 3600

    struct Result {
        /// All of this device's trips after the sync, past ones included.
        var trips: [SavedTrip]
        var remote: [CloudEntry<CloudTrip>]
        var ledger: [String: CloudMark]
        var changes: CloudTripChanges
        var localChanged: Bool
        var remoteChanged: Bool
    }

    static let kind = CloudKind<CloudTrip>(
        id: { key($0.trip) },
        fingerprint: { fingerprint($0.trip) },
        adopt: { remote, local in CloudTrip(adopted(remote.trip, over: local?.trip)) },
        goesFirst: { a, b in
            let x = plannedStart(a.trip), y = plannedStart(b.trip)
            return x == y ? key(a.trip) < key(b.trip) : x < y
        },
        tombstoneLife: tombstoneLife)

    /// The trip's ID in iCloud.
    static func key(_ trip: SavedTrip) -> String { trip.cloudId ?? trip.id }

    /// What the person planned: the rides by the timetable. Delays, platforms, notices, the server's route ID (it
    /// changes with every delay) and everything kept per device stay out, so a live refresh is not a change.
    static func fingerprint(_ trip: SavedTrip) -> String {
        func minute(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 / 60).rounded(.down)) }
        let rides = trip.itinerary.transitLegs.map { leg in
            "\(leg.mode)|\(leg.routeShortName ?? leg.displayName ?? "")|\(minute(leg.scheduledStartTime))|\(minute(leg.scheduledEndTime))"
        }
        guard rides.isEmpty else { return rides.joined(separator: ">") }
        // On foot, by bike or by car all the way: nothing here is refreshed.
        return "street|\(trip.itinerary.legs.first?.mode ?? "")|\(minute(trip.startTime))|\(trip.itinerary.legs.last?.to.coordinate.apiValue ?? "")"
    }

    /// Changes only when a sync is due: trips to come, by content.
    static func watched(_ trips: [SavedTrip], now: Date = .now) -> [String] {
        trips.filter { !isOver($0, at: now) }.map { $0.id + "|" + fingerprint($0) }
    }

    /// Arrived by the timetable: the same moment on every device, whatever live times each one knows.
    static func isOver(_ trip: SavedTrip, at now: Date) -> Bool { LostTime.scheduledArrival(trip.itinerary) < now }

    static func plannedStart(_ trip: SavedTrip) -> Date {
        trip.itinerary.startTime.addingTimeInterval(-departureDelay(trip.itinerary.firstTransitLeg))
    }

    /// The same rides between the same places (two saved trips of one route).
    static func sameRoute(_ a: SavedTrip, _ b: SavedTrip) -> Bool {
        let near = 1_000.0 // another platform or entrance of the same station
        guard fingerprint(a) == fingerprint(b) else { return false }
        return zip(a.itinerary.transitLegs, b.itinerary.transitLegs).allSatisfy {
            $0.from.coordinate.distance(to: $1.from.coordinate) < near && $0.to.coordinate.distance(to: $1.to.coordinate) < near
        }
    }

    // MARK: Merge

    /// - Parameter startedId: the trip under way here. Another device neither changes nor deletes it; what it did
    ///   waits in iCloud until the trip is no longer started (or over).
    static func merge(trips: [SavedTrip], startedId: String?, remote: [CloudEntry<CloudTrip>], ledger: [String: CloudMark],
                      now: Date = .now, maxBytes: Int? = nil) -> Result {
        // Over by the timetable: out of the sync without a deletion. iCloud's copy goes with the next write (a write
        // only for that would come from every device).
        let over = Set(remote.filter { $0.value.map { isOver($0.trip, at: now) } ?? false }.map(\.id))
        var cloud = remote.filter { !over.contains($0.id) }
        var marks = ledger.filter { !over.contains($0.key) }

        let live = cloud.filter { $0.value != nil }
        let liveIds = Set(live.map(\.id))
        var synced: [SavedTrip] = []
        for trip in trips {
            let id = key(trip)
            if liveIds.contains(id) {
                synced.append(trip) // also one over here that got a later connection on another device
            } else if isOver(trip, at: now) {
                marks[id] = nil
            } else if !isAccountCopy(trip) || marks[id] != nil || live.contains(where: { sameRoute($0.value!.trip, trip) }) {
                synced.append(trip)
            }
        }

        let joined = joinSameRoutes(synced, live: live)
        let twins = joined.twins
        cloud = cloud.map { twins.contains($0.id) ? CloudEntry(id: $0.id, at: $0.at, value: nil) : $0 }

        var merged = CloudMerge.merge(local: joined.trips.map(CloudTrip.init), remote: cloud, ledger: marks, kind: kind,
                                      now: now, maxBytes: maxBytes)
        if let startedId, let started = joined.trips.first(where: { $0.id == startedId }),
           merged.local.first(where: { $0.trip.id == startedId }).map({ fingerprint($0.trip) != fingerprint(started) }) ?? true {
            merged = holding(started, in: joined.trips, cloud: cloud, marks: marks, now: now, maxBytes: maxBytes)
        }
        return result(merged, trips: trips, synced: joined.trips, twinsRemoved: !twins.isEmpty)
    }

    /// The merge without the started trip: its copy here, iCloud's entry and the ledger's mark all stay as they are.
    private static func holding(_ started: SavedTrip, in trips: [SavedTrip], cloud: [CloudEntry<CloudTrip>], marks: [String: CloudMark],
                                now: Date, maxBytes: Int?) -> CloudMergeResult<CloudTrip> {
        let id = key(started)
        let entry = cloud.filter { $0.id == id }
        let size = CloudMerge.encode(entry)?.count ?? 0
        var merged = CloudMerge.merge(local: trips.filter { key($0) != id }.map(CloudTrip.init), remote: cloud.filter { $0.id != id },
                                      ledger: marks.filter { $0.key != id }, kind: kind, now: now, maxBytes: maxBytes.map { $0 - size })
        merged.local += trips.filter { key($0) == id }.map(CloudTrip.init)
        merged.remote += entry
        merged.ledger[id] = marks[id]
        return merged
    }

    /// The same route saved on two devices is one trip: this device's copy joins iCloud's and keeps its own ID.
    /// `twins`: entries that are in iCloud a second time (both devices sent theirs at once).
    private static func joinSameRoutes(_ trips: [SavedTrip], live: [CloudEntry<CloudTrip>]) -> (trips: [SavedTrip], twins: Set<String>) {
        let byId = Dictionary(live.compactMap { e in e.value.map { (e.id, $0.trip) } }, uniquingKeysWith: { a, _ in a })
        let liveIds = byId.keys.sorted()
        var taken: [String: SavedTrip] = [:]
        let joined = trips.map { trip -> SavedTrip in
            let own = taken[key(trip)] == nil ? key(trip) : trip.id
            var id = own
            // Changed on one side since the last sync: that is an edit of this entry, not another trip.
            if byId[own].map({ sameRoute($0, trip) }) ?? true {
                id = liveIds.first { sameRoute(byId[$0]!, trip) } ?? own
            }
            if taken[id] == nil { taken[id] = trip }
            var out = trip
            out.cloudId = id == trip.id ? nil : id
            return out
        }
        var twins: Set<String> = []
        for id in liveIds where taken[id] == nil {
            let isTwin = liveIds.contains { other in
                guard other != id, !twins.contains(other), sameRoute(byId[other]!, byId[id]!) else { return false }
                return taken[other].map { sameRoute($0, byId[id]!) } ?? (other < id)
            }
            if isTwin { twins.insert(id) }
        }
        return (joined, twins)
    }

    private static func result(_ merged: CloudMergeResult<CloudTrip>, trips: [SavedTrip], synced: [SavedTrip], twinsRemoved: Bool) -> Result {
        let before = Set(trips.map(\.id)), inSync = Set(synced.map(\.id))
        var after: [String: SavedTrip] = [:]
        var new: [SavedTrip] = []
        for item in merged.local {
            if inSync.contains(item.trip.id), after[item.trip.id] == nil { after[item.trip.id] = item.trip } else { new.append(item.trip) }
        }
        var changes = CloudTripChanges()
        var joined = false
        var out: [SavedTrip] = []
        for trip in trips {
            guard inSync.contains(trip.id) else { out.append(trip); continue }
            guard let now = after[trip.id] else { changes.removed.append(trip); continue }
            if fingerprint(now) != fingerprint(trip) { changes.replaced.append((trip, now)) }
            if now.cloudId != trip.cloudId { joined = true }
            out.append(now)
        }
        changes.added = new.map { trip in
            guard before.contains(trip.id) else { return trip }
            return copy(trip, id: UUID().uuidString, cloudId: key(trip)) // never two trips with one ID
        }
        out += changes.added
        return Result(trips: out, remote: merged.remote, ledger: merged.ledger, changes: changes,
                      localChanged: !changes.isEmpty || joined, remoteChanged: merged.remoteChanged || twinsRemoved)
    }

    // MARK: Forms

    /// iCloud's trip as it is kept here: this device's ID, reminder and ticket links stay.
    private static func adopted(_ remote: SavedTrip, over local: SavedTrip?) -> SavedTrip {
        guard let local else { return copy(remote, id: key(remote), cloudId: nil) }
        var trip = copy(remote, id: local.id, cloudId: local.cloudId)
        trip.followLive = local.followLive
        return trip
    }

    fileprivate static func copy(_ trip: SavedTrip, id: String, cloudId: String?) -> SavedTrip {
        SavedTrip(id: id, itinerary: trip.itinerary, fromName: trip.fromName, toName: trip.toName, savedAt: trip.savedAt,
                  plannedArrival: trip.plannedArrival, cloudId: cloudId)
    }

    /// Rebuilt from the Publit account's short form (`AccountSyncMapper.trip(from:)`): the device that planned it has
    /// the full one and sends that.
    private static func isAccountCopy(_ trip: SavedTrip) -> Bool { trip.itinerary.id == AccountSyncMapper.tripId(trip) }

    fileprivate static func departureDelay(_ ride: Leg?) -> TimeInterval {
        guard let ride, ride.realTime else { return 0 }
        return ride.startTime.timeIntervalSince(ride.scheduledStartTime)
    }

    fileprivate static func arrivalDelay(_ ride: Leg) -> TimeInterval {
        ride.realTime ? ride.endTime.timeIntervalSince(ride.scheduledEndTime) : 0
    }
}

private extension SavedTrip {
    func forCloud() -> SavedTrip {
        var trip = CloudTrips.copy(self, id: CloudTrips.key(self), cloudId: nil)
        trip.itinerary = itinerary.forCloud()
        return trip
    }
}

private extension Itinerary {
    /// By the timetable: a delay from the moment of planning says nothing days later on another device.
    func forCloud() -> Itinerary {
        // Walking directions come back with the live times; a route without an ID cannot be fetched again.
        let keepsSteps = id.isEmpty && builtFrom == nil
        var it = self
        it.startTime = startTime.addingTimeInterval(-CloudTrips.departureDelay(firstTransitLeg))
        it.endTime = LostTime.scheduledArrival(self)
        it.duration = max(0, Int(it.endTime.timeIntervalSince(it.startTime)))
        it.legs = legs.indices.map { i in
            if legs[i].isTransit { return legs[i].forCloud(shift: 0, keepsSteps: keepsSteps) }
            // Walks follow the ride before them, the first one the ride it leads to.
            let shift = legs[..<i].last(where: \.isTransit).map(CloudTrips.arrivalDelay) ?? CloudTrips.departureDelay(firstTransitLeg)
            return legs[i].forCloud(shift: shift, keepsSteps: keepsSteps)
        }
        return it
    }
}

private extension Leg {
    func forCloud(shift: TimeInterval, keepsSteps: Bool) -> Leg {
        var leg = self
        leg.startTime = isTransit ? scheduledStartTime : startTime.addingTimeInterval(-shift)
        leg.endTime = isTransit ? scheduledEndTime : endTime.addingTimeInterval(-shift)
        if !isTransit {
            leg.scheduledStartTime = leg.startTime
            leg.scheduledEndTime = leg.endTime
        }
        leg.duration = max(0, Int(leg.endTime.timeIntervalSince(leg.startTime)))
        leg.realTime = false
        leg.cancelled = nil
        leg.alerts = nil
        leg.alternatives = nil
        leg.liveSource = nil
        leg.from = from.forCloud()
        leg.to = to.forCloud()
        leg.intermediateStops = intermediateStops?.map { $0.forCloud() }
        if !keepsSteps { leg.steps = nil }
        leg.legGeometry = legGeometry.forCloud()
        return leg
    }
}

private extension Place {
    func forCloud() -> Place {
        var place = self
        place.arrival = scheduledArrival ?? arrival
        place.departure = scheduledDeparture ?? departure
        place.track = scheduledTrack ?? track
        place.cancelled = nil
        place.alerts = nil
        place.arrivalTimestampReason = nil
        place.departureTimestampReason = nil
        return place
    }
}

private extension EncodedPolyline {
    /// A line good enough for the map until the first refresh brings the full one: coarser the longer the ride.
    func forCloud() -> EncodedPolyline {
        guard let first = coordinates.first, let last = coordinates.last, coordinates.count > 2 else { return self }
        let tolerance = max(8, first.distance(to: last) / 3000)
        return EncodedPolyline(coordinates: Polyline.simplify(coordinates, toleranceMeters: tolerance), precision: 5)
    }
}

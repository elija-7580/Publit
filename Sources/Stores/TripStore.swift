import Foundation
import Observation

@MainActor
@Observable
final class TripStore {
    private(set) var trips: [SavedTrip] = []
    @ObservationIgnored private let file: JSONFile<[SavedTrip]>
    @ObservationIgnored private let activeFile: JSONFile<String>
    private(set) var activeTripId: String?
    /// Unsaved on the open trip screen: still on the device until that screen closes,
    /// so an accidental tap can be undone. Not persisted: after a relaunch the trip is simply still saved.
    private(set) var pendingRemoval: Set<String> = []
    /// "Lost time" (#321): planned and real arrival of every trip that is over, on the device only.
    /// Kept when a past trip is deleted, so the totals stay.
    private(set) var lostTime: [LostTime.Entry] = []
    @ObservationIgnored private let lostTimeFile: JSONFile<[LostTime.Entry]>
    /// "Your statistics": every trip that is over (rides, distance, country), on the device only.
    /// Kept when a past trip is deleted, like `lostTime`.
    private(set) var travelLog: [TravelLog.Entry] = []
    @ObservationIgnored private let travelLogFile: JSONFile<[TravelLog.Entry]>

    init(directory: URL? = nil) {
        file = JSONFile(name: "trips.json", directory: directory)
        activeFile = JSONFile(name: "active-trip.json", directory: directory)
        lostTimeFile = JSONFile(name: LostTime.fileName, directory: directory)
        travelLogFile = JSONFile(name: TravelLog.fileName, directory: directory)
        trips = file.loadList() ?? []
        let active = activeFile.load() ?? ""
        activeTripId = trips.contains { $0.id == active } ? active : nil
        lostTime = lostTimeFile.loadList() ?? []
        travelLog = travelLogFile.loadList() ?? []
        recordLostTime()
    }

    /// Notes the arrival of every saved trip that is over (launch, past trips opened, before a delete).
    /// Also notes the trip for "Your statistics".
    func recordLostTime(now: Date = .now) {
        if let log = TravelLog.merged(travelLog, with: trips, now: now) {
            travelLog = log
            travelLogFile.saveInBackground(log)
        }
        guard let next = LostTime.merged(lostTime, with: trips, now: now) else { return }
        lostTime = next
        lostTimeFile.saveInBackground(next)
    }

    #if DEBUG
    /// Design screenshots only: sample statistics in memory (nothing written).
    func showSampleStatistics(log: [TravelLog.Entry], lost: [LostTime.Entry]) {
        travelLog = log
        lostTime = lost
    }
    #endif

    /// "Reset statistics": forgets the travel log and the lost time (the trips themselves stay).
    /// Trips still saved are counted again the next time.
    func resetStatistics() {
        travelLog = []
        travelLogFile.saveInBackground([])
        resetLostTime()
    }

    /// "Reset lost time": forgets all entries (the trips themselves stay).
    func resetLostTime() {
        guard !lostTime.isEmpty else { return }
        lostTime = []
        lostTimeFile.saveInBackground([])
    }

    var activeTrip: SavedTrip? {
        guard let id = activeTripId, let trip = trip(id), trip.endTime.addingTimeInterval(15 * 60) >= .now else { return nil }
        return trip
    }

    /// Only one manually started trip is active at a time. Returns the previous ID.
    @discardableResult
    func start(_ id: String) -> String? {
        guard trips.contains(where: { $0.id == id }) else { return nil }
        let previous = activeTripId
        if let previous, previous != id { setFollowLive(previous, false) }
        activeTripId = id
        setFollowLive(id, true)
        activeFile.saveInBackground(id)
        return previous
    }

    func stop(_ id: String) {
        guard activeTripId == id else { return }
        activeTripId = nil
        setFollowLive(id, false)
        activeFile.saveInBackground("")
    }

    /// Lead time before departure from which a saved trip shows in the live bar.
    static let liveLead: TimeInterval = 30 * 60

    /// The trip for the live bar: the one started by hand, otherwise a saved trip that is under way
    /// or leaves within `liveLead`. Up to 5 min after arrival it still shows "Arrived".
    func current(now: Date = .now) -> SavedTrip? {
        // A trip started by hand stays in the bar however far ahead it leaves (feedback 2026-11-17:
        // a trip planned for a later day was started and then vanished from the bar, which only took
        // started trips leaving within 3 h).
        if let id = activeTripId, let t = trip(id), t.endTime.addingTimeInterval(5 * 60) >= now,
           !pendingRemoval.contains(id) { return t }
        return trips
            .filter { !pendingRemoval.contains($0.id) && $0.startTime.addingTimeInterval(-Self.liveLead) <= now
                && $0.endTime.addingTimeInterval(5 * 60) >= now }
            .min { $0.startTime < $1.startTime }
    }

    /// Not yet arrived, soonest first.
    func upcoming(now: Date = .now) -> [SavedTrip] {
        trips.filter { $0.endTime >= now }.sorted { $0.startTime < $1.startTime }
    }

    /// Already arrived, most recent first.
    func past(now: Date = .now) -> [SavedTrip] {
        trips.filter { $0.endTime < now }.sorted { $0.startTime > $1.startTime }
    }

    func trip(_ id: String) -> SavedTrip? { trips.first { $0.id == id } }

    /// The saved trip for a route shown in the planner, matched by its vehicles and times.
    /// Walking-only routes come with an empty server ID: matching on it found the first walk ever
    /// saved (a walk in Annenheim opened instead of the one just planned).
    func saved(_ itinerary: Itinerary) -> SavedTrip? {
        let key = Self.matchKey(itinerary)
        return trips.first {
            (!itinerary.id.isEmpty && $0.itinerary.id == itinerary.id) || Self.matchKey($0.itinerary) == key
        }
    }

    @discardableResult
    func save(_ itinerary: Itinerary, from: String, to: String, now: Date = .now) -> SavedTrip {
        if let existing = saved(itinerary) { return existing }
        let t = SavedTrip(id: UUID().uuidString, itinerary: itinerary, fromName: from, toName: to, savedAt: now,
                          plannedArrival: LostTime.scheduledArrival(itinerary))
        trips.append(t)
        persist()
        return t
    }

    /// A trip saved on the other device (iPhone and Apple Watch) keeps the ID it was saved with.
    /// The same route saved twice stays one trip.
    @discardableResult
    func insert(_ trip: SavedTrip) -> SavedTrip {
        if let i = trips.firstIndex(where: { $0.id == trip.id }) {
            let cloudId = trips[i].cloudId // only this device knows it
            trips[i] = trip
            trips[i].cloudId = cloudId
        } else if let same = saved(trip.itinerary) {
            return same
        } else {
            trips.append(trip)
        }
        persist()
        return trip
    }

    func wantsLiveActivity(_ id: String) -> Bool { trip(id)?.followLive == true }

    func setFollowLive(_ id: String, _ on: Bool) {
        guard let i = trips.firstIndex(where: { $0.id == id }) else { return }
        trips[i].followLive = on
        persist()
    }

    func isPendingRemoval(_ id: String) -> Bool { pendingRemoval.contains(id) }

    /// "Saved" tapped again: mark only; `discardPending` deletes when the screen closes.
    func markForRemoval(_ id: String) {
        guard trip(id) != nil else { return }
        pendingRemoval.insert(id)
    }

    /// Saved again (or used for a reminder, calendar or ticket) before the screen closed.
    func keep(_ id: String) {
        if pendingRemoval.contains(id) { pendingRemoval.remove(id) }
    }

    /// Trips unsaved on a screen that has now closed. Returns their IDs for clean-up.
    @discardableResult
    func removePending() -> [String] {
        // Assigning, even an empty set, would redraw every screen that shows a Saved button.
        guard !pendingRemoval.isEmpty else { return [] }
        let ids = pendingRemoval.filter { trip($0) != nil }.sorted()
        pendingRemoval.removeAll()
        for id in ids { remove(id) }
        return ids
    }

    /// Saved trips after a sync with the Publit account. The trip under way stays, whatever another phone did.
    func applySync(_ newTrips: [SavedTrip]) {
        var next = newTrips
        if let active = activeTripId, let trip = trip(active), !next.contains(where: { $0.id == active }) { next.append(trip) }
        guard next != trips else { return }
        trips = next
        persist()
    }

    /// Saved trips after an iCloud sync (`ICloudSync`, #498); the merge has left the started trip and past ones alone.
    func applyCloud(_ newTrips: [SavedTrip]) {
        let kept = Set(newTrips.map(\.id))
        if !pendingRemoval.isSubset(of: kept) { pendingRemoval = pendingRemoval.intersection(kept) }
        trips = newTrips
        persist()
    }

    func remove(_ id: String) {
        recordLostTime()
        if pendingRemoval.contains(id) { pendingRemoval.remove(id) }
        if activeTripId == id { stop(id) }
        trips.removeAll { $0.id == id }
        persist()
    }

    /// A new connection for a trip under way (missed, cancelled, off the path): same trip, new route
    /// from where you are. The guide goes on with it.
    func reroute(_ id: String, with itinerary: Itinerary, from name: String, at date: Date = .now) {
        guard let i = trips.firstIndex(where: { $0.id == id }) else { return }
        trips[i].itinerary = itinerary
        trips[i].fromName = name
        trips[i].refreshedAt = date
        persist()
    }

    /// Other screens can refresh the very same vehicle while a request is in flight.
    @discardableResult
    func update(_ requested: SavedTrip, with itinerary: Itinerary, at date: Date = .now) -> Bool {
        guard let current = trip(requested.id), current.refreshedAt == requested.refreshedAt,
              current.itinerary.id == requested.itinerary.id else { return false }
        return update(requested.id, with: itinerary, replacing: requested.itinerary, at: date)
    }

    /// Replace the stored route with a fresh real-time version.
    /// - Parameter old: the route the refresh was asked for. When the trip holds another route by now
    ///   (switched to a new connection while the request ran), the answer belongs to the old route and
    ///   is dropped: it used to write the old route back over the new one, for good.
    /// - Returns: false when nothing was stored.
    @discardableResult
    func update(_ id: String, with itinerary: Itinerary, replacing old: Itinerary? = nil, at date: Date = .now) -> Bool {
        guard let i = trips.firstIndex(where: { $0.id == id }) else { return false }
        if let old, Self.matchKey(old) != Self.matchKey(trips[i].itinerary) { return false }
        trips[i].itinerary = Self.keepingSteps(of: trips[i].itinerary,
                                               in: Self.keepingFares(of: trips[i].itinerary, in: itinerary))
        trips[i].refreshedAt = date
        persistSoon()
        return true
    }

    /// Equal leg counts can hide a changed transfer. Compare endpoints before carrying
    /// details forward, including the coordinates of walks without stop IDs.
    private nonisolated static func sameLeg(_ a: Leg, _ b: Leg) -> Bool {
        func sameStop(_ x: Place, _ y: Place) -> Bool {
            if let first = x.stopId, let second = y.stopId { return first == second }
            return x.coordinate == y.coordinate
        }
        return a.mode == b.mode && a.tripId == b.tripId && sameStop(a.from, b.from) && sameStop(a.to, b.to)
    }

    /// Live refreshes come without fares (smaller answers); the fares saved with the trip stay.
    nonisolated static func keepingFares(of old: Itinerary, in new: Itinerary) -> Itinerary {
        guard new.fareTransfers == nil, old.fareTransfers != nil, old.legs.count == new.legs.count,
              new.legs.indices.allSatisfy({ sameLeg(old.legs[$0], new.legs[$0]) }) else { return new }
        var fresh = new
        fresh.fareTransfers = old.fareTransfers
        for j in fresh.legs.indices {
            fresh.legs[j].fareTransferIndex = old.legs[j].fareTransferIndex
            fresh.legs[j].effectiveFareLegIndex = old.legs[j].effectiveFareLegIndex
        }
        return fresh
    }

    /// Walking directions and the walk's path stay when a refresh comes without them. Live refreshes
    /// often bring walks without their shape: the map then drew a straight line from start to end,
    /// right across rivers and blocks.
    nonisolated static func keepingSteps(of old: Itinerary, in new: Itinerary) -> Itinerary {
        guard old.legs.count == new.legs.count else { return new }
        var fresh = new
        for j in fresh.legs.indices where !fresh.legs[j].isTransit && sameLeg(old.legs[j], fresh.legs[j]) {
            if fresh.legs[j].steps == nil { fresh.legs[j].steps = old.legs[j].steps }
            if fresh.legs[j].legGeometry.mapPoints.count < 2, old.legs[j].legGeometry.mapPoints.count >= 2,
               !old.legs[j].isTransit {
                fresh.legs[j].legGeometry = old.legs[j].legGeometry
            }
        }
        return fresh
    }

    /// Same vehicles from the same stops on the same scheduled times.
    nonisolated static func matchKey(_ it: Itinerary) -> String {
        let legs = it.transitLegs.map { "\($0.tripId ?? $0.lineName)@\($0.from.name)@\(Int64($0.scheduledStartTime.timeIntervalSince1970))" }
        return legs.isEmpty ? "walk@\(Int64(it.startTime.timeIntervalSince1970))@\(it.legs.last?.to.name ?? "")" : legs.joined(separator: ">")
    }

    private func persist() {
        pendingSave?.cancel(); pendingSave = nil
        file.saveInBackground(trips)
    }

    /// Live refreshes arrive for every open trip and the Live Activity: written once after they settle.
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    private func persistSoon() {
        guard pendingSave == nil else { return }
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            self.pendingSave = nil
            self.file.saveInBackground(self.trips)
        }
    }

    /// Writes a pending live refresh now (app going to the background).
    func flushPendingSave() {
        guard pendingSave != nil else { return }
        persist()
    }
}

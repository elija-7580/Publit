// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

// The "Next departure" complication on the Apple Watch (#222). Pure data and rules, shared by the watch app
// (which writes what the complication may read), the complication extension and the tests.
//
// The extension runs in a process of its own and cannot read the watch app's files. What it needs from the
// iPhone's snapshot (saved stops, the trip under way) the watch app leaves in the App Group
// `ComplicationStore.group`. Without the group (a build signed without it) the complication still works for
// the nearest stop; the saved stops and the trip are then simply not there.

/// One line and direction seen at a stop, for the preset complications ("Hauptbahnhof · S1 → Airport").
struct ComplicationLine: Codable, Hashable, Sendable {
    var line: String
    /// The direction as the board shows it; nil: any direction.
    var direction: String?

    /// The pairs that run most often in `seen` (the next departures at a stop), most frequent first,
    /// ties in the order they come. Empty line names are left out.
    static func top(_ seen: [(line: String, direction: String?)], limit: Int) -> [ComplicationLine] {
        var counts: [ComplicationLine: Int] = [:]
        var order: [ComplicationLine] = []
        for pair in seen {
            let line = pair.line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let direction = pair.direction.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            let key = ComplicationLine(line: line, direction: direction)
            if counts[key] == nil { order.append(key) }
            counts[key, default: 0] += 1
        }
        let ranked = order.enumerated().sorted { a, b in
            let ca = counts[a.element] ?? 0, cb = counts[b.element] ?? 0
            return ca == cb ? a.offset < b.offset : ca > cb
        }
        return Array(ranked.map(\.element).prefix(limit))
    }
}

/// A saved stop the complication can be set to.
struct ComplicationStop: Codable, Hashable, Sendable, Identifiable {
    var stopId: String
    var name: String
    var lat: Double
    var lon: Double
    /// Lines and directions seen there lately (for the presets), most frequent first.
    var lines: [ComplicationLine] = []

    var id: String { stopId }
}

/// One ride of the trip under way, as the complication counts down to it.
struct ComplicationLeg: Codable, Hashable, Sendable {
    var line: String
    var mode: String
    var headsign: String?
    /// Where you get on.
    var fromName: String
    var departure: Date
    var arrival: Date
    var tz: String?
}

/// A saved trip with its rides, for the complication's countdown to the next ride.
struct ComplicationTrip: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var toName: String
    var start: Date
    var end: Date
    var legs: [ComplicationLeg]

    /// The next ride to board at `date`: the first one that has not left yet (half a minute of grace,
    /// as the board keeps a train that is just leaving). Nil once the last ride has left.
    func nextLeg(at date: Date) -> ComplicationLeg? {
        legs.first { $0.departure > date.addingTimeInterval(-30) }
    }
}

/// What the watch app leaves for the complication.
struct ComplicationData: Codable, Hashable, Sendable {
    static let currentVersion = 1
    /// Saved stops the complication offers (the order chosen on the iPhone).
    static let stopLimit = 12
    /// Lines remembered per stop.
    static let lineLimit = 3
    /// Trips carried: the one started and the next few.
    static let tripLimit = 4

    var version = ComplicationData.currentVersion
    var stops: [ComplicationStop] = []
    var trips: [ComplicationTrip] = []
    var activeTripId: String?

    static let empty = ComplicationData()

    /// The trip the complication counts down for at `now`: the one started by hand (until it has arrived),
    /// otherwise a saved trip under way or leaving within half an hour. Same rule as the live tile.
    func tripUnderWay(now: Date, lead: TimeInterval = 30 * 60) -> ComplicationTrip? {
        if let id = activeTripId, let t = trips.first(where: { $0.id == id }), t.end >= now,
           t.start.addingTimeInterval(-3 * 3600) <= now {
            return t
        }
        return trips.filter { $0.start.addingTimeInterval(-lead) <= now && $0.end >= now }.min { $0.start < $1.start }
    }
}

/// Which departures a complication shows: one line, optionally one direction (#222).
enum ComplicationFilter {
    /// Same line (case and spaces do not count) and, when a direction is set, a direction that names it.
    static func matches(line: String, direction: String?, wantLine: String?, wantDirection: String?) -> Bool {
        if let want = normalized(wantLine), normalized(line) != want { return false }
        if let want = normalized(wantDirection) {
            guard let have = normalized(direction) else { return false }
            return have == want || have.contains(want)
        }
        return true
    }

    static func normalized(_ s: String?) -> String? {
        guard let s else { return nil }
        let folded = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return folded.isEmpty ? nil : folded
    }
}

/// One departure the complication links to: `publit://departure/<trip id>?stop=…&name=…&lat=…&lon=…&t=…`.
/// The watch opens the vehicle's whole trip from that stop on (`WatchVehicleTripView`), with the stop's
/// board one step back. Everything is in the link, so the extension needs nothing from the app for it.
struct DepartureRef: Hashable, Sendable {
    static let host = "departure"

    var tripId: String
    var stopId: String?
    var stopName: String
    var lat: Double
    var lon: Double
    /// When it leaves the stop (to tell two calls of a loop line at the same stop apart).
    var time: Date?

    var url: URL {
        var c = URLComponents()
        c.scheme = DeepLink.scheme
        c.host = Self.host
        c.path = "/" + tripId
        var items = [URLQueryItem(name: "name", value: stopName),
                     URLQueryItem(name: "lat", value: String(lat)), URLQueryItem(name: "lon", value: String(lon))]
        if let stopId { items.append(URLQueryItem(name: "stop", value: stopId)) }
        if let time { items.append(URLQueryItem(name: "t", value: String(Int64(time.timeIntervalSince1970)))) }
        c.queryItems = items
        return c.url!
    }

    init(tripId: String, stopId: String?, stopName: String, lat: Double, lon: Double, time: Date?) {
        self.tripId = tripId; self.stopId = stopId; self.stopName = stopName
        self.lat = lat; self.lon = lon; self.time = time
    }

    init?(url: URL) {
        guard url.scheme?.lowercased() == DeepLink.scheme, url.host?.lowercased() == Self.host,
              let trip = url.pathComponents.dropFirst().first.flatMap({ $0.removingPercentEncoding }), !trip.isEmpty else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ n: String) -> String? { items.first { $0.name == n }?.value.flatMap { $0.isEmpty ? nil : $0 } }
        guard let lat = value("lat").flatMap(Double.init), let lon = value("lon").flatMap(Double.init),
              lat.isFinite, lon.isFinite, abs(lat) <= 90, abs(lon) <= 180 else { return nil }
        // A time between 1970 and 2100, as in shared routes.
        let time = value("t").flatMap(Double.init).flatMap { $0.isFinite && $0 >= 0 && $0 < 4_102_444_800 ? Date(timeIntervalSince1970: $0) : nil }
        self.init(tripId: trip, stopId: value("stop"), stopName: value("name") ?? trip, lat: lat, lon: lon, time: time)
    }

    /// Where on the vehicle's stops this departure is: the stop with this ID, else with this name;
    /// of several (a loop line), the one leaving closest to `time`. Nil when the stop is not on the trip.
    static func boardingIndex(stops: [Place], stopId: String?, name: String, time: Date?) -> Int? {
        let byId = stopId.map { id in stops.indices.filter { stops[$0].stopId == id } } ?? []
        let key = StopGrouping.normalizedName(name)
        let candidates = byId.isEmpty ? stops.indices.filter { StopGrouping.normalizedName(stops[$0].name) == key } : byId
        guard let time else { return candidates.first }
        return candidates.min { a, b in
            abs(leaves(stops[a]).timeIntervalSince(time)) < abs(leaves(stops[b]).timeIntervalSince(time))
        }
    }

    private static func leaves(_ p: Place) -> Date { p.departure ?? p.arrival ?? p.scheduledDeparture ?? .distantPast }
}

/// The shared place where the watch app leaves `ComplicationData` and the complication reads it.
enum ComplicationStore {
    /// App Group of the watch app and its complications (both entitlements, project.yml).
    static let group = "group.io.github.elija7580.publit.watch"
    static let key = "publit.complication.v1"

    /// The group's defaults, or nil when this build has no access to the group.
    static func shared() -> UserDefaults? {
        #if canImport(Darwin)
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil else { return nil }
        return UserDefaults(suiteName: group)
        #else
        return nil
        #endif
    }

    // MARK: Where the watch was last (wish #55 follow-up: "the widget does not work")

    /// The watch's last position, left by the watch app and by the complication itself. A complication often
    /// gets no fix of its own in the few seconds it has (indoors, wrist down, no permission prompt possible),
    /// and then showed "Location needed" though the app had found the watch a minute before.
    static let positionKey = "publit.complication.position.v1"
    /// Older than this, the last position is not trusted for "the stop nearest to you".
    static let positionMaxAge: TimeInterval = 3 * 3600

    static func notePosition(_ p: LatLon, at time: Date = .now, to defaults: UserDefaults? = shared()) {
        guard let defaults, p.isValidCoordinate else { return }
        defaults.set([p.lat, p.lon, time.timeIntervalSince1970], forKey: positionKey)
    }

    static func lastPosition(now: Date = .now, from defaults: UserDefaults? = shared()) -> LatLon? {
        guard let v = defaults?.array(forKey: positionKey) as? [Double], v.count == 3 else { return nil }
        let age = now.timeIntervalSince(Date(timeIntervalSince1970: v[2]))
        let p = LatLon(lat: v[0], lon: v[1])
        guard age >= -60, age <= positionMaxAge, p.isValidCoordinate else { return nil }
        return p
    }

    static func read(from defaults: UserDefaults? = shared()) -> ComplicationData {
        guard let data = defaults?.data(forKey: key),
              let decoded = try? decoder.decode(ComplicationData.self, from: data) else { return .empty }
        return decoded
    }

    /// Writes `data` when it differs from what is there. Returns true when something changed.
    @discardableResult
    static func write(_ data: ComplicationData, to defaults: UserDefaults? = shared()) -> Bool {
        guard let defaults, let encoded = try? encoder.encode(data) else { return false }
        if defaults.data(forKey: key) == encoded { return false }
        defaults.set(encoded, forKey: key)
        return true
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        e.outputFormatting = .sortedKeys
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()
}

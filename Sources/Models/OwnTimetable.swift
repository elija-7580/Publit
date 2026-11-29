// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// A GTFS timetable the user added (Settings → Own timetables, #171), as the list shows it.
struct OwnFeed: Codable, Identifiable, Hashable, Sendable {
    let id: String
    /// The operator (`agency_name`), or the file name when the timetable has none.
    let name: String
    /// Where it came from: the https address, or the file name.
    let source: String
    let importedAt: Date
    let stopCount: Int
    let routeCount: Int
    let tripCount: Int
    /// First and last service day (yyyymmdd) from `calendar.txt` and `calendar_dates.txt`.
    let validFrom: Int?
    let validUntil: Int?
    /// The operator's time zone (`agency_timezone`): GTFS times are local times there.
    let timeZone: String

    /// True when the last service day is before `now`: the timetable has run out.
    func hasExpired(now: Date = .now) -> Bool {
        guard let until = validUntil, let tz = TimeZone(identifier: timeZone) else { return false }
        return OwnFeedIndex.day(of: now, in: tz) > until
    }
}

/// What Publit keeps of an own timetable: only what a departure board needs, compact, in
/// Application Support (one JSON file per timetable).
struct OwnFeedIndex: Codable, Sendable {
    struct Stop: Codable, Hashable, Sendable {
        let id: String
        let name: String
        let lat: Double
        let lon: Double
        let parent: String?
        let platform: String?
    }

    struct Route: Codable, Hashable, Sendable {
        let id: String
        let shortName: String?
        let longName: String?
        let mode: String
        let color: String?
        let textColor: String?
        let agency: String?
    }

    /// When a service runs: weekdays (bit 0 Monday … bit 6 Sunday) from `start` to `end`, plus the
    /// exceptions of `calendar_dates.txt`.
    struct Service: Codable, Hashable, Sendable {
        let weekdays: Int
        let start: Int?
        let end: Int?
        let added: [Int]
        let removed: [Int]

        func runs(on day: Int, weekday: Int) -> Bool {
            if removed.contains(day) { return false }
            if added.contains(day) { return true }
            guard let start, let end, day >= start, day <= end else { return false }
            return weekdays & (1 << weekday) != 0
        }
    }

    struct Trip: Codable, Hashable, Sendable {
        let id: String
        let route: Int
        let service: Int
        let headsign: String?
        let shortName: String?
        let direction: String?
        /// Index of the trip's last stop.
        let last: Int
    }

    var feed: OwnFeed
    let stops: [Stop]
    let routes: [Route]
    let services: [Service]
    let trips: [Trip]
    /// Per stop: pairs of trip index and departure (seconds after the service day began), by time.
    let departures: [[Int32]]
    /// The latest departure time in the timetable (over 24 h for trips after midnight).
    let maxSeconds: Int

    /// Stops within `radius` metres of `center`, nearest first.
    func stops(near center: LatLon, radius: Double) -> [Int] {
        // A quick box first: most stops of a big timetable are far away.
        let dLat = radius / 111_000
        let dLon = radius / max(1, 111_000 * cos(center.lat * .pi / 180))
        return stops.indices.filter { i in
            abs(stops[i].lat - center.lat) <= dLat && abs(stops[i].lon - center.lon) <= dLon
                && LatLon(lat: stops[i].lat, lon: stops[i].lon).distance(to: center) <= radius
        }
        .sorted { LatLon(lat: stops[$0].lat, lon: stops[$0].lon).distance(to: center) < LatLon(lat: stops[$1].lat, lon: stops[$1].lon).distance(to: center) }
    }

    /// Departures from `stopIndices` between `from` and `until`, by time, at most `perStop` from each stop.
    func departures(at stopIndices: [Int], from: Date, until: Date, perStop: Int) -> [StopTime] {
        guard let tz = TimeZone(identifier: feed.timeZone), from < until else { return [] }
        let days = serviceDays(from: from, until: until, tz: tz)
        var result: [StopTime] = []
        for s in stopIndices where s < departures.count {
            var found: [StopTime] = []
            for day in days {
                let pairs = departures[s]
                var p = 0
                while p + 1 < pairs.count {
                    let t = Int(pairs[p]), secs = Int(pairs[p + 1])
                    p += 2
                    let time = day.start.addingTimeInterval(TimeInterval(secs))
                    guard time >= from, time < until, t < trips.count else { continue }
                    let trip = trips[t]
                    guard trip.service < services.count, services[trip.service].runs(on: day.day, weekday: day.weekday) else { continue }
                    found.append(stopTime(stop: s, trip: trip, at: time))
                }
            }
            result += found.sorted { $0.departureTime < $1.departureTime }.prefix(perStop)
        }
        return result.sorted { $0.departureTime < $1.departureTime }
    }

    /// The service days whose trips can leave in the window: today, and the days before for trips
    /// that run past midnight ("25:10").
    private func serviceDays(from: Date, until: Date, tz: TimeZone) -> [(day: Int, weekday: Int, start: Date)] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let back = maxSeconds / 86_400 + 1
        guard var date = cal.date(byAdding: .day, value: -back, to: cal.startOfDay(for: from)) else { return [] }
        var list: [(Int, Int, Date)] = []
        while date <= until {
            let c = cal.dateComponents([.year, .month, .day, .weekday], from: date)
            if let y = c.year, let m = c.month, let d = c.day, let wd = c.weekday,
               // GTFS: times count from noon minus 12 hours, so a day with a clock change still works.
               let noon = cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12)) {
                list.append((y * 10_000 + m * 100 + d, (wd + 5) % 7, noon.addingTimeInterval(-43_200)))
            }
            guard let next = cal.date(byAdding: .day, value: 1, to: date) else { break }
            date = next
        }
        return list
    }

    private func stopTime(stop s: Int, trip: Trip, at time: Date) -> StopTime {
        let stop = stops[s]
        let route = trip.route < routes.count ? routes[trip.route] : nil
        let last = trip.last >= 0 && trip.last < stops.count ? stops[trip.last] : nil
        let prefix = OwnTimetables.idPrefix + feed.id + ":"
        let place = Place(name: stop.name, stopId: prefix + stop.id, parentId: stop.parent.map { prefix + $0 },
                          lat: stop.lat, lon: stop.lon, tz: feed.timeZone, departure: time,
                          scheduledArrival: nil, scheduledDeparture: time, track: stop.platform, scheduledTrack: stop.platform)
        return StopTime(place: place, mode: route?.mode ?? "BUS", realTime: false,
                        headsign: trip.headsign ?? last?.name ?? "", agencyName: route?.agency,
                        routeId: route.map { prefix + $0.id }, tripId: prefix + trip.id,
                        routeShortName: route?.shortName ?? route?.longName, displayName: nil,
                        routeColor: route?.color, routeTextColor: route?.textColor, cancelled: nil, tripCancelled: nil,
                        directionId: trip.direction,
                        tripTo: last.map { SegmentStop(name: $0.name, stopId: prefix + $0.id, lat: $0.lat, lon: $0.lon) },
                        tripShortName: trip.shortName, routeLongName: route?.longName, ownTimetable: feed.name)
    }

    /// The service day (yyyymmdd) of `date` in `tz`.
    static func day(of date: Date, in tz: TimeZone) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return (c.year ?? 0) * 10_000 + (c.month ?? 0) * 100 + (c.day ?? 0)
    }
}

/// Own timetables next to the network's departures.
enum OwnTimetables {
    /// Stop, trip and route IDs of own timetables start with this, so they never clash with the network's.
    static let idPrefix = "own:"

    static func isOwn(stopId: String) -> Bool { stopId.hasPrefix(idPrefix) }

    /// Own departures that belong to the station `name` (or the stop `stopId`): same name, or one
    /// name the start of the other ("Bahnhof" / "Bahnhof Nord" do not mix, "Hbf" and "Hbf Gleis 2" do).
    static func atStation(_ list: [StopTime], stopId: String, name: String) -> [StopTime] {
        let n = StopGrouping.normalizedName(name)
        return list.filter { st in
            if st.place.stopId == stopId || st.place.parentId == stopId { return true }
            let m = StopGrouping.normalizedName(st.place.name)
            return m == n || m.hasPrefix(n + " ") || n.hasPrefix(m + " ")
        }
    }

    /// A stop group that holds network departures opens with a network ID: its board then asks the
    /// server too (a group named after an own stop would only show the own timetable).
    static func networkFirst(_ groups: [StopGroup]) -> [StopGroup] {
        var seen = Set(groups.map(\.id))
        return groups.enumerated().map { i, g in
            guard isOwn(stopId: g.id), let st = g.departures.first(where: { $0.ownTimetable == nil }) else { return g }
            var id = g.isPole ? (st.place.stopId ?? st.place.stationId) : st.place.stationId
            // List IDs stay unique.
            if seen.contains(id) { id += "#\(i)" }
            seen.insert(id)
            return StopGroup(id: id, name: g.name, coordinate: g.coordinate, stopIds: g.stopIds, departures: g.departures,
                             distance: g.distance, isPole: g.isPole, directions: g.directions)
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// "Anywhere within N km of a place" as start or destination (#223): someone picks you up by car near X,
/// so any stop in that area will do.
///
/// MOTIS has no "area" destination, but it routes the last (or first) street leg by car to the exact place
/// and picks the stop that gets there best (checked 2026-11-29 against api.transitous.org, v2.11.4:
/// `postTransitModes=CAR&maxPostTransitTime=300` to a field near Aying ends with a 5 min drive from Aying
/// station). The car leg stands for the person picking you up: it is dropped, and the route ends at the stop.
/// A short drive budget keeps the stops near; a second search on foot finds the stops right next to the
/// place that driving passes over. Stops beyond the radius (as the crow flies) are left out.
enum AreaPlan {
    /// The radius choices in the Plan form (km).
    static let radiusChoices = [1, 2, 5, 10]
    /// Driving speed the drive budget assumes (m/s, 60 km/h): a stop that far by road is about the radius away.
    static let carSpeed = 16.7
    /// Walking speed for the search on foot (m/s), with the usual detours of a footpath.
    static let walkSpeed = 1.2
    /// The server's limit for the first and last street leg (`maxPrePostTransitTimeLimit`, 2 h).
    static let maxStreetSeconds = 7200
    /// At least this long a drive, so a 1 km area still reaches the stop round the corner.
    static let minCarSeconds = 120
    /// Routes listed at most.
    static let maxResults = 10

    /// One end of the search as an area: its centre and radius.
    struct Area: Hashable, Sendable {
        let center: LatLon
        let radiusKm: Int
        var radiusMeters: Double { Double(radiusKm) * 1000 }
        func contains(_ point: LatLon) -> Bool { center.distance(to: point) <= radiusMeters }
    }

    /// The street leg settings of one search for the area ends; the other end keeps the usual walk.
    struct StreetLegs: Hashable, Sendable {
        var preModes: [String]? = nil
        var preSeconds: Int? = nil
        var postModes: [String]? = nil
        var postSeconds: Int? = nil
    }

    static func carSeconds(radiusKm: Int) -> Int {
        min(maxStreetSeconds, max(minCarSeconds, Int((Double(radiusKm) * 1000 / carSpeed).rounded())))
    }

    static func walkSeconds(radiusKm: Int) -> Int {
        min(maxStreetSeconds, Int((Double(radiusKm) * 1000 / walkSpeed).rounded()))
    }

    /// The two searches: driving (pick-up / drop-off) and walking, each for whichever ends are areas.
    static func searches(from: Area?, to: Area?) -> [StreetLegs] {
        func legs(_ mode: String, seconds: (Int) -> Int) -> StreetLegs {
            StreetLegs(preModes: from.map { _ in [mode] }, preSeconds: from.map { seconds($0.radiusKm) },
                       postModes: to.map { _ in [mode] }, postSeconds: to.map { seconds($0.radiusKm) })
        }
        guard from != nil || to != nil else { return [] }
        return [legs("CAR", seconds: carSeconds), legs("WALK", seconds: walkSeconds)]
    }

    /// The query of a plan search with the area ends' street legs in place of the usual ones.
    static func query(_ base: [URLQueryItem], legs: StreetLegs) -> [URLQueryItem] {
        var replaced: [String: String] = [:]
        if let m = legs.preModes { replaced["preTransitModes"] = m.joined(separator: ",") }
        if let s = legs.preSeconds { replaced["maxPreTransitTime"] = String(s) }
        if let m = legs.postModes { replaced["postTransitModes"] = m.joined(separator: ",") }
        if let s = legs.postSeconds { replaced["maxPostTransitTime"] = String(s) }
        return base.filter { replaced[$0.name] == nil }
            + replaced.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
    }

    /// The route from the first stop or to the last one: the street legs on the area sides are dropped
    /// (the drive is the other person's, the walk there is not needed). Nil when a stop lies outside its area
    /// or the route rides nothing.
    static func trimmed(_ it: Itinerary, from: Area?, to: Area?) -> Itinerary? {
        guard let firstRide = it.legs.firstIndex(where: \.isTransit),
              let lastRide = it.legs.lastIndex(where: \.isTransit) else { return nil }
        if let from, !from.contains(it.legs[firstRide].from.coordinate) { return nil }
        if let to, !to.contains(it.legs[lastRide].to.coordinate) { return nil }
        var out = it
        let start = from == nil ? 0 : firstRide
        let end = to == nil ? it.legs.count - 1 : lastRide
        out.legs = Array(it.legs[start...end])
        if let first = out.legs.first { out.startTime = first.startTime }
        if let last = out.legs.last { out.endTime = last.endTime }
        out.duration = max(0, Int(out.endTime.timeIntervalSince(out.startTime)))
        return out
    }

    /// All searches' routes, trimmed to the stops in the areas, each ride once, best first. Of the routes via
    /// the same stop, the ones another beats on both times and changes are left out; another stop stays,
    /// even when it is reached later: it may be nearer to the place (a shorter drive for the one picking up).
    static func merge(_ lists: [[Itinerary]], from: Area?, to: Area?, arriveBy: Bool) -> [Itinerary] {
        let routes = lists.flatMap { $0 }.compactMap { Self.trimmed($0, from: from, to: to) }.uniqueRides
        func stops(_ it: Itinerary) -> String {
            [from.flatMap { _ in stop(of: it, side: .start)?.stationId },
             to.flatMap { _ in stop(of: it, side: .destination)?.stationId }].map { $0 ?? "-" }.joined(separator: "|")
        }
        let kept = routes.filter { a in !routes.contains { stops($0) == stops(a) && dominates($0, a) } }
        return Array(ranked(kept, arriveBy: arriveBy, from: from, to: to).prefix(maxResults))
    }

    /// `a` is at least as good as `b` in leaving, arriving and changes, and better in one.
    static func dominates(_ a: Itinerary, _ b: Itinerary) -> Bool {
        let notWorse = a.startTime >= b.startTime && a.endTime <= b.endTime && a.transfers <= b.transfers
        let better = a.startTime > b.startTime || a.endTime < b.endTime || a.transfers < b.transfers
        return notWorse && better
    }

    /// Best first: by departure searches the earliest arrival, "Arrive by" the latest departure; then the
    /// other time, fewer changes and the stop nearer to the place.
    static func ranked(_ list: [Itinerary], arriveBy: Bool, from: Area? = nil, to: Area? = nil) -> [Itinerary] {
        func nearness(_ it: Itinerary) -> Double {
            (from.map { stop(of: it, side: .start)?.coordinate.distance(to: $0.center) ?? 0 } ?? 0)
                + (to.map { stop(of: it, side: .destination)?.coordinate.distance(to: $0.center) ?? 0 } ?? 0)
        }
        return list.enumerated().sorted { a, b in
            let (x, y) = (a.element, b.element)
            let main = arriveBy ? (y.startTime, x.startTime) : (x.endTime, y.endTime)
            if main.0 != main.1 { return main.0 < main.1 }
            let other = arriveBy ? (x.endTime, y.endTime) : (y.startTime, x.startTime)
            if other.0 != other.1 { return other.0 < other.1 }
            if x.transfers != y.transfers { return x.transfers < y.transfers }
            let (nx, ny) = (nearness(x), nearness(y))
            if nx != ny { return nx < ny }
            return a.offset < b.offset
        }.map(\.element)
    }

    enum Side: Sendable { case start, destination }

    /// Where you get on (start area) or off (destination area).
    static func stop(of it: Itinerary, side: Side) -> Place? {
        switch side {
        case .start: return it.firstTransitLeg?.from
        case .destination: return it.transitLegs.last?.to
        }
    }

    /// The stop of a route in an area, how far it is from the place and when you are there.
    struct Meeting: Hashable, Sendable {
        let side: Side
        let stopName: String
        let coordinate: LatLon
        let meters: Double
        let time: Date
        let tz: String?
    }

    static func meeting(_ it: Itinerary, side: Side, area: Area) -> Meeting? {
        guard let place = stop(of: it, side: side) else { return nil }
        let leg = side == .start ? it.firstTransitLeg : it.transitLegs.last
        guard let leg else { return nil }
        return Meeting(side: side, stopName: place.name, coordinate: place.coordinate,
                       meters: place.coordinate.distance(to: area.center),
                       time: side == .start ? leg.startTime : leg.endTime, tz: place.tz)
    }

    /// "Get off at Aying · 3.1 km from Kirchheim" under a route.
    static func line(_ m: Meeting, placeName: String) -> String {
        let distance = Fmt.distance(meters: m.meters)
        return m.side == .start ? L10n.f("Get on at %@ · %@ from %@", m.stopName, distance, placeName)
            : L10n.f("Get off at %@ · %@ from %@", m.stopName, distance, placeName)
    }

    /// The text to send the person who picks you up (or drops you off), with a map link to the stop.
    static func shareText(_ m: Meeting, placeName: String) -> String {
        let time = Fmt.time(m.time, tz: m.tz)
        let text = m.side == .start ? L10n.f("Drop me off at %@ by %@ (%@ from %@).", m.stopName, time,
                                              Fmt.distance(meters: m.meters), placeName)
            : L10n.f("Pick me up at %@ at %@ (%@ from %@).", m.stopName, time, Fmt.distance(meters: m.meters), placeName)
        guard let url = mapURL(m) else { return text }
        return text + "\n" + url.absoluteString
    }

    static func mapURL(_ m: Meeting) -> URL? {
        var c = URLComponents(string: "https://maps.apple.com/")
        c?.queryItems = [URLQueryItem(name: "ll", value: String(format: "%.6f,%.6f", m.coordinate.lat, m.coordinate.lon)),
                         URLQueryItem(name: "q", value: m.stopName)]
        return c?.url
    }
}

extension AreaPlan {
    /// Both searches side by side (`searches`); one that fails leaves the other's routes. Throws only when
    /// every search failed.
    static func search(from f: LatLon, to t: LatLon, time: Date?, arriveBy: Bool, start: Area?, end: Area?,
                       options: RouteOptions, client: TransitousClient = .shared) async throws -> [[Itinerary]] {
        var lists: [[Itinerary]] = []
        var failure: Error?
        await withTaskGroup(of: Result<[Itinerary], Error>.self) { group in
            for legs in searches(from: start, to: end) {
                group.addTask {
                    do {
                        return .success(try await client.planArea(from: f, to: t, time: time, arriveBy: arriveBy,
                                                                  legs: legs, options: options).itineraries)
                    } catch {
                        return .failure(error)
                    }
                }
            }
            for await result in group {
                switch result {
                case .success(let list): lists.append(list)
                case .failure(let error): failure = failure ?? error
                }
            }
        }
        if lists.isEmpty, let failure { throw failure }
        return lists
    }
}

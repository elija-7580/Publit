// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich

import Foundation

/// One departure as widgets and complications show it (iPhone widgets, Apple Watch complications).
struct WidgetDeparture: Identifiable, Hashable, RouteStyled {
    let id: String
    let lineName: String
    let mode: String
    let background: String
    let foreground: String
    let service: String?
    var routeShortName: String? { lineName }
    var displayName: String? { service }
    var routeColor: String? { background }
    var routeTextColor: String? { foreground }
    let headsign: String
    let circular: Bool
    let time: Date
    let delayMinutes: Int
    let realTime: Bool
    let cancelled: Bool
    let tz: String?
    /// The vehicle's trip and the stop it leaves from: a tap on the watch complication opens that trip (#222).
    let tripId: String
    let stopId: String?
    let stopName: String

    init(_ st: StopTime) {
        id = st.id
        tripId = st.tripId
        stopId = st.place.stopId
        stopName = st.place.name
        lineName = st.lineName
        mode = st.mode
        background = st.lineColors.background
        foreground = st.lineColors.text
        service = st.serviceDetail
        headsign = st.shownDirection ?? ""
        circular = st.isCircular
        time = st.departureTime
        delayMinutes = st.delayMinutes
        realTime = st.realTime
        cancelled = st.isCancelled
        tz = st.place.tz
    }

    /// Widgets keep a just-departing vehicle for 30 seconds. Apply this before the row limit too.
    var expiresAt: Date { time.addingTimeInterval(30) }

    static func upcoming(_ times: [StopTime], at date: Date) -> [WidgetDeparture] {
        StopTime.upcoming(times, now: date).map(WidgetDeparture.init).filter { $0.expiresAt > date }
    }

    /// When each row must leave the timeline, even if WidgetKit delays the next fetch.
    static func expiries(_ rows: [WidgetDeparture], after now: Date) -> [Date] {
        Set(rows.map(\.expiresAt)).filter { $0 > now }.sorted()
    }
}

/// Which departures a complication shows: one line, optionally one direction (#222).
struct ComplicationFilter {
    let line: String?
    let direction: String?
    let showsCancellations: Bool

    func includes(_ d: WidgetDeparture) -> Bool {
        // Only a rectangular slot can mark a cancellation. A small slot counts down to its first row.
        guard showsCancellations || !d.cancelled else { return false }
        return Self.matches(line: d.lineName, direction: d.headsign, wantLine: line, wantDirection: direction)
    }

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

/// One stop of the nearby widget and complication (#18, #19): its name, how far, its next departures.
struct NearbyBoardStop: Identifiable, Hashable {
    let id: String
    let name: String
    let lat: Double
    let lon: Double
    /// Metres from where the phone or watch is.
    let distance: Double?
    /// A saved stop the user picked for the widget.
    let favorite: Bool
    let departures: [WidgetDeparture]

    var deepLink: URL { DeepLink.stop(id: id, name: name, lat: lat, lon: lon).url }
}

/// A saved stop that goes first when it is close (`NearbyBoard.favoriteRadius`).
struct NearbyFavorite: Hashable, Sendable {
    let stopId: String
    let name: String
    let coordinate: LatLon
}

/// Departures around a place for widgets: saved stops close by first, then the nearest stations.
enum NearbyBoard {
    /// A favourite stop within this many metres comes first (a few minutes on foot).
    static let favoriteRadius = 600.0
    /// More than a widget shows at once: its timeline moves on through them between two loads
    /// (with four, a busy stop was through them in minutes and the widget showed trains long gone).
    static let perStop = 10

    /// Which favourites are close enough to go first, nearest first.
    static func closeFavorites(_ favorites: [NearbyFavorite], at here: LatLon) -> [NearbyFavorite] {
        favorites.filter { $0.coordinate.distance(to: here) <= favoriteRadius }
            .sorted { $0.coordinate.distance(to: here) < $1.coordinate.distance(to: here) }
    }

    /// Stops to show: close favourites (in that order), then the nearest groups not already shown.
    static func merge(favorites: [NearbyBoardStop], nearby: [StopGroup], here: LatLon, limit: Int,
                      now: Date = .now, keep: (WidgetDeparture) -> Bool = { _ in true }) -> [NearbyBoardStop] {
        var result = favorites.filter { !$0.departures.isEmpty }
        for g in nearby where result.count < limit {
            let taken = result.contains { f in
                StopGrouping.normalizedName(f.name) == StopGrouping.normalizedName(g.name)
                    && LatLon(lat: f.lat, lon: f.lon).distance(to: g.coordinate) < StopGrouping.mergeRadius
            }
            if taken { continue }
            let list = WidgetDeparture.upcoming(g.departures, at: now)
            guard !list.isEmpty else { continue }
            // Select the nearest stop before filtering lines. A nameless countdown must not
            // silently switch to a different stop if this one has only cancelled departures.
            result.append(NearbyBoardStop(id: g.stopIds.first ?? g.id, name: g.name, lat: g.coordinate.lat,
                                          lon: g.coordinate.lon, distance: g.distance ?? g.coordinate.distance(to: here),
                                          favorite: false, departures: Array(list.filter(keep).prefix(perStop))))
        }
        return Array(result.prefix(limit))
    }

    /// A stop the widget was told to leave out: by one of its stop IDs, else by name close by.
    static func isLeftOut(_ group: StopGroup, _ leaveOut: [NearbyFavorite]) -> Bool {
        leaveOut.contains { f in
            f.stopId == group.id || group.stopIds.contains(f.stopId)
                || (StopGrouping.normalizedName(f.name) == StopGrouping.normalizedName(group.name)
                    && f.coordinate.distance(to: group.coordinate) < StopGrouping.mergeRadius)
        }
    }

    /// Loads the board at `here`: one request per close favourite (at most two) and one for the area.
    /// - Parameter byStation: both directions of a street stop as one stop (wish #41), not one per side of the road.
    /// - Parameter leaveOut: stops not to show (wish #38), by stop ID or name.
    static func load(at here: LatLon, favorites: [NearbyFavorite], limit: Int, byStation: Bool = false,
                     leaveOut: [NearbyFavorite] = [], now: Date = .now,
                     keep: (WidgetDeparture) -> Bool = { _ in true }) async throws -> [NearbyBoardStop] {
        var fav: [NearbyBoardStop] = []
        for f in closeFavorites(favorites, at: here).prefix(2) {
            guard let res = try? await TransitousClient.shared.departures(stopId: f.stopId, count: 20, radius: 150) else { continue }
            let list = WidgetDeparture.upcoming(res.stopTimes, at: now).filter(keep).prefix(perStop)
            guard !list.isEmpty else { continue }
            fav.append(NearbyBoardStop(id: f.stopId, name: f.name, lat: f.coordinate.lat, lon: f.coordinate.lon,
                                       distance: f.coordinate.distance(to: here), favorite: true, departures: Array(list)))
        }
        var res = StopTimesResponse(stopTimes: [], place: nil, nextPageCursor: nil)
        for r in Reach.nearbyRadii.prefix(2) where res.stopTimes.isEmpty && fav.count < limit {
            res = try await TransitousClient.shared.departures(near: here, radius: r, count: 40)
        }
        let groups = StopGrouping.group(StopTime.upcoming(res.stopTimes, now: now), around: here, separatePoles: !byStation)
            .filter { !isLeftOut($0, leaveOut) }
        return merge(favorites: fav, nearby: groups, here: here, limit: limit, now: now, keep: keep)
    }
}

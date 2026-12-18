// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import Foundation

/// "Your statistics" (Dec 2026, idea from Julian's feedback): what the user's own trips add up to.
/// Every saved trip that is over leaves a small entry here (when, the rides with line, mode,
/// distance and country). Like "Lost time" (#321) it is kept when the trip itself is deleted,
/// computed and stored on the device only, and nothing of it is sent anywhere.
enum TravelLog {
    static let fileName = "travel-log.json"
    /// About ten trips a day for a year; the oldest go first.
    static let maxEntries = 4000

    /// One ride of a finished trip.
    struct Ride: Codable, Equatable, Sendable {
        var line: LostTime.Ride
        /// Along the ride's shape; the straight line between its ends when the feed sends no shape.
        var meters: Double
        var seconds: Double
        /// "at", "de" … from the feed the ride came from (nil when unknown).
        var country: String?

        var group: ModeGroup { ModeGroup.of(line.mode) }
    }

    /// One trip that is over.
    struct Entry: Codable, Equatable, Sendable, Identifiable {
        /// The saved trip's ID (the same as in "Lost time").
        var id: String
        var start: Date
        var end: Date
        var rides: [Ride]
        var walkMeters: Double
        /// Where the trip began and ended (Smart Commute #444 learns regular trips from them; older entries have none).
        var from: End? = nil
        var to: End? = nil

        var meters: Double { rides.reduce(0) { $0 + $1.meters } }
        var rideSeconds: Double { rides.reduce(0) { $0 + $1.seconds } }
    }

    /// One end of a trip: its name as planned and where it is.
    struct End: Codable, Equatable, Sendable {
        var name: String
        var lat: Double
        var lon: Double
        var stopId: String?

        var coordinate: LatLon { LatLon(lat: lat, lon: lon) }
    }

    /// The ends of a trip. A start at "Current location" is named after the stop where the first ride begins.
    static func ends(_ trip: SavedTrip) -> (from: End, to: End)? {
        let it = trip.itinerary
        guard let first = it.legs.first, let last = it.legs.last else { return nil }
        let here = L10n.t("Current location")
        let fromName = trip.fromName == here ? (it.firstTransitLeg?.from.name ?? first.from.name) : trip.fromName
        let toName = trip.toName == here ? (it.transitLegs.last?.to.name ?? last.to.name) : trip.toName
        return (End(name: fromName, lat: first.from.lat, lon: first.from.lon, stopId: first.isTransit ? first.from.stopId : nil),
                End(name: toName, lat: last.to.lat, lon: last.to.lon, stopId: last.isTransit ? last.to.stopId : nil))
    }

    static func meters(_ leg: Leg) -> Double {
        if let d = leg.distance, d > 0 { return d }
        let path = leg.legGeometry.coordinates
        if path.count >= 2 { return PathGeometry.length(path) }
        return LatLon(lat: leg.from.lat, lon: leg.from.lon).distance(to: LatLon(lat: leg.to.lat, lon: leg.to.lon))
    }

    static func country(_ leg: Leg) -> String? {
        guard let c = DelayHistory.country(ofId: leg.from.stopId ?? leg.tripId), c.count == 2, c != "eu" else { return nil }
        return c
    }

    /// The entry for a trip that is over, or nil: not arrived yet, a walk only, or its last ride cancelled.
    static func entry(for trip: SavedTrip, now: Date = .now) -> Entry? {
        let it = trip.itinerary
        let rides = it.transitLegs.filter { $0.cancelled != true }
        guard it.endTime < now, !rides.isEmpty, it.transitLegs.last?.cancelled != true else { return nil }
        let walks = it.legs.filter { !$0.isTransit }.reduce(0) { $0 + meters($1) }
        return Entry(id: trip.id, start: it.startTime, end: it.endTime,
                     rides: rides.map { Ride(line: LostTime.Ride($0), meters: meters($0),
                                             seconds: max(0, $0.endTime.timeIntervalSince($0.startTime)), country: country($0)) },
                     walkMeters: walks, from: ends(trip)?.from, to: ends(trip)?.to)
    }

    /// Adds or refreshes the entries of trips that are over. Returns nil when nothing changed.
    static func merged(_ entries: [Entry], with trips: [SavedTrip], now: Date = .now) -> [Entry]? {
        var result = entries
        var index = Dictionary(result.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        var changed = false
        for trip in trips {
            guard let e = entry(for: trip, now: now) else { continue }
            if let i = index[e.id] {
                if result[i] != e { result[i] = e; changed = true }
            } else {
                index[e.id] = result.count
                result.append(e)
                changed = true
            }
        }
        guard changed else { return nil }
        result.sort { $0.start < $1.start }
        if result.count > maxEntries { result.removeFirst(result.count - maxEntries) }
        return result
    }
}

/// The numbers and charts of "Your statistics", for one period.
enum TravelStats {
    enum Period: String, CaseIterable, Sendable { case month, year, all }

    /// Greenhouse gases per passenger kilometre, grams CO₂e, Umweltbundesamt (TREMOD 6.16, table
    /// "Treibhausgas-Emissionen und Auslastung des Personenverkehrs 2019", average occupancy):
    /// car 154, long-distance rail 29, long-distance coach 29, local rail 54, city bus 83,
    /// tram and metro 54. Ferries, planes and lifts are not counted as savings.
    static let carGramsPerKm = 154.0
    static func gramsPerKm(_ mode: String) -> Double? {
        switch mode {
        case "HIGHSPEED_RAIL", "LONG_DISTANCE", "NIGHT_RAIL", "COACH": return 29
        case "BUS", "FLEX": return 83
        case "FERRY", "AIRPLANE", "ODM", "RIDE_SHARING", "OTHER": return nil
        default: return 54
        }
    }

    /// Grams of CO₂ the ride saved against the same distance by car (0 for modes not counted).
    static func savedGrams(_ ride: TravelLog.Ride) -> Double {
        guard let g = gramsPerKm(ride.line.mode) else { return 0 }
        return max(0, carGramsPerKm - g) * ride.meters / 1000
    }

    struct Bar: Equatable, Sendable, Identifiable {
        var id: Int { index }
        /// Month 1…12 (year), day 1…31 (month) or the year (all time).
        var index: Int
        var trips: Int
        var isCurrent: Bool
    }

    struct ModeShare: Equatable, Sendable, Identifiable {
        var id: ModeGroup { group }
        var group: ModeGroup
        var meters: Double
    }

    struct LineCount: Equatable, Sendable, Identifiable {
        var id: String { key }
        var key: String
        var ride: LostTime.Ride
        var rides: Int
        /// Measured arrivals with this line as the last ride, and how many were on time.
        var measured: Int
        var onTime: Int
        /// On-time share, only from three measured arrivals on.
        var punctuality: Double? { measured >= 3 ? Double(onTime) / Double(measured) : nil }
    }

    struct CountryCount: Equatable, Sendable, Identifiable {
        var id: String { code }
        var code: String
        var trips: Int
    }

    /// Arrivals with live times: on time (under 1 min late, as for "Lost time"), up to 10 min, more.
    struct Punctuality: Equatable, Sendable {
        var onTime = 0, slightlyLate = 0, late = 0
        var measured: Int { onTime + slightlyLate + late }
        var share: Double? { measured == 0 ? nil : Double(onTime) / Double(measured) }
    }

    struct Summary: Equatable, Sendable {
        var trips = 0
        var meters: Double = 0
        var rideSeconds: Double = 0
        var savedGrams: Double = 0
        var lostSeconds: Double = 0
        var punctuality = Punctuality()
        var bars: [Bar] = []
        var modes: [ModeShare] = []
        var lines: [LineCount] = []
        var countries: [CountryCount] = []
        /// Trips by weekday (0 Monday … 6 Sunday) and part of day (0 6–9, 1 9–16, 2 16–19, 3 evening and night).
        var heat: [[Int]] = Array(repeating: Array(repeating: 0, count: 7), count: 4)
        var isEmpty: Bool { trips == 0 }
        var heatMax: Int { heat.flatMap { $0 }.max() ?? 0 }
    }

    static func partOfDay(hour h: Int) -> Int {
        switch h {
        case 6..<9: return 0
        case 9..<16: return 1
        case 16..<19: return 2
        default: return 3
        }
    }

    static func includes(_ date: Date, _ period: Period, now: Date, calendar: Calendar) -> Bool {
        switch period {
        case .month: return calendar.isDate(date, equalTo: now, toGranularity: .month)
        case .year: return calendar.isDate(date, equalTo: now, toGranularity: .year)
        case .all: return true
        }
    }

    static func summary(_ log: [TravelLog.Entry], lost: [LostTime.Entry], period: Period,
                        now: Date = .now, calendar: Calendar = .current) -> Summary {
        var s = Summary()
        let measured = Dictionary(lost.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let entries = log.filter { includes($0.start, period, now: now, calendar: calendar) }
        var modes: [ModeGroup: Double] = [:]
        var lines: [String: LineCount] = [:]
        var countries: [String: Int] = [:]
        var barCounts: [Int: Int] = [:]
        for e in entries {
            s.trips += 1
            s.meters += e.meters
            s.rideSeconds += e.rideSeconds
            for r in e.rides {
                s.savedGrams += savedGrams(r)
                modes[r.group, default: 0] += r.meters
                let key = "\(r.line.mode)|\(r.line.lineName)"
                var l = lines[key] ?? LineCount(key: key, ride: r.line, rides: 0, measured: 0, onTime: 0)
                l.rides += 1
                lines[key] = l
            }
            for c in Set(e.rides.compactMap(\.country)) { countries[c, default: 0] += 1 }
            if let m = measured[e.id] {
                let lostSeconds = m.lostSeconds
                s.lostSeconds += lostSeconds
                if lostSeconds == 0 { s.punctuality.onTime += 1 }
                else if lostSeconds <= 10 * 60 { s.punctuality.slightlyLate += 1 }
                else { s.punctuality.late += 1 }
                if let last = e.rides.last {
                    let key = "\(last.line.mode)|\(last.line.lineName)"
                    lines[key]?.measured += 1
                    if lostSeconds == 0 { lines[key]?.onTime += 1 }
                }
            }
            let weekday = (calendar.component(.weekday, from: e.start) + 5) % 7   // Monday 0
            s.heat[partOfDay(hour: calendar.component(.hour, from: e.start))][weekday] += 1
            let bar: Int
            switch period {
            case .month: bar = calendar.component(.day, from: e.start)
            case .year: bar = calendar.component(.month, from: e.start)
            case .all: bar = calendar.component(.year, from: e.start)
            }
            barCounts[bar, default: 0] += 1
        }
        s.bars = bars(barCounts, period: period, now: now, calendar: calendar)
        s.modes = ModeGroup.allCases.compactMap { g in modes[g].map { ModeShare(group: g, meters: $0) } }.filter { $0.meters > 0 }
        s.lines = lines.values.sorted { $0.rides != $1.rides ? $0.rides > $1.rides : $0.ride.lineName < $1.ride.lineName }
        s.countries = countries.map { CountryCount(code: $0.key, trips: $0.value) }
            .sorted { $0.trips != $1.trips ? $0.trips > $1.trips : $0.code < $1.code }
        return s
    }

    /// Every month of the year, every day of the month so far, or every year since the first trip.
    static func bars(_ counts: [Int: Int], period: Period, now: Date, calendar: Calendar) -> [Bar] {
        let current: Int
        let range: ClosedRange<Int>
        switch period {
        case .month:
            current = calendar.component(.day, from: now)
            range = 1...(calendar.range(of: .day, in: .month, for: now)?.count ?? 31)
        case .year:
            current = calendar.component(.month, from: now)
            range = 1...12
        case .all:
            current = calendar.component(.year, from: now)
            // Clamped both ways: a clock set back after trips were logged must not give lower > upper.
            range = min(counts.keys.min() ?? current, current)...max(counts.keys.max() ?? current, current)
        }
        return range.map { Bar(index: $0, trips: counts[$0] ?? 0, isCurrent: $0 == current) }
    }

    /// "🇦🇹" from "at".
    static func flag(_ code: String) -> String {
        code.uppercased().unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }.map(String.init).joined()
    }
}

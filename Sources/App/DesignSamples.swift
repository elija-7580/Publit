#if DEBUG
import SwiftUI

/// A longer trip for design screenshots (route preview and live trip): walk, U6, change, S8 with a
/// delay and a platform change, walk. Times are minutes from launch; marked as a demo.
enum DesignSamples {
    static let base = Date()

    static var itinerary: Itinerary { DesignSampleTrip.itinerary(DesignSampleTrip.munich, base: base) }

    /// "Your statistics" for screenshots: a year of commuting in Vienna (U6, S45, 13A), trips to Graz and
    /// Salzburg on the Railjet, a weekend in Munich and one in Venice. Deterministic, marked nowhere because it
    /// never leaves the screenshot run.
    static func statistics(now: Date = Date()) -> (log: [TravelLog.Entry], lost: [LostTime.Entry]) {
        let cal = Calendar.current
        func ride(_ mode: String, _ name: String, _ color: String, km: Double, min: Double, _ country: String = "at") -> TravelLog.Ride {
            TravelLog.Ride(line: LostTime.Ride(mode: mode, name: name, color: color), meters: km * 1000, seconds: min * 60, country: country)
        }
        var log: [TravelLog.Entry] = [], lost: [LostTime.Entry] = []
        var seed: UInt64 = 7
        func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
        let startOfYear = cal.date(from: cal.dateComponents([.year], from: now)) ?? now
        var day = cal.date(byAdding: .day, value: -420, to: startOfYear) ?? now
        while day < now {
            let weekday = cal.component(.weekday, from: day)
            var rides: [(Int, [TravelLog.Ride])] = []
            if (2...6).contains(weekday), next(10) < 8 {
                rides.append((7 * 60 + 40, [ride("SUBWAY", "U6", "BF8F4B", km: 6.2, min: 14), ride("SUBURBAN", "S45", "0A6AB4", km: 4.8, min: 9)]))
                rides.append((17 * 60 + 10, [ride("SUBURBAN", "S45", "0A6AB4", km: 4.8, min: 9), ride("SUBWAY", "U6", "BF8F4B", km: 6.2, min: 14)]))
            }
            if next(10) < 3 { rides.append((12 * 60 + 30, [ride("BUS", "13A", "D7001D", km: 3.1, min: 12)])) }
            if (weekday == 6 || weekday == 7), next(12) == 0 {
                rides.append((9 * 60, [ride("LONG_DISTANCE", "RJ", "E2001A", km: next(2) == 0 ? 211 : 298, min: 160)]))
            }
            if next(90) == 0 { rides.append((8 * 60, [ride("LONG_DISTANCE", "RJX", "E2001A", km: 433, min: 240, "de")])) }
            if next(160) == 0 { rides.append((10 * 60, [ride("HIGHSPEED_RAIL", "FR", "C8102E", km: 610, min: 420, "it")])) }
            for (i, r) in rides.enumerated() {
                let start = day.addingTimeInterval(TimeInterval(r.0 * 60 + next(20) * 60))
                let end = start.addingTimeInterval(r.1.reduce(0) { $0 + $1.seconds } + 300)
                let id = "sample-\(log.count)-\(i)"
                log.append(TravelLog.Entry(id: id, start: start, end: end, rides: r.1, walkMeters: 600))
                let late = next(10) < 7 ? 0 : next(10) < 7 ? Double(2 + next(8)) : Double(11 + next(25))
                lost.append(LostTime.Entry(id: id, title: "Zuhause → Arbeit", plannedArrival: end,
                                           actualArrival: end.addingTimeInterval(late * 60), ride: r.1.last?.line))
            }
            day = cal.date(byAdding: .day, value: 1, to: day) ?? now
        }
        return (log, lost)
    }

    /// A trip through Carinthia, where data is missing (the warning on the route).
    static var carinthia: Itinerary { DesignSampleTrip.itinerary(DesignSampleTrip.carinthia, base: base.addingTimeInterval(40 * 60)) }
}

/// The real trip screens on the sample trip: `PUBLIT_UI_SAMPLE=route` (preview) or `live` (started),
/// `route-gap` for the trip through Carinthia, `live-missed` for the live trip four minutes later
/// (the U6 has left; standing at Münchner Freiheit shows "Missed it?" with a new route from here),
/// `live-board` five minutes earlier (walking to the U6) and `live-change` ten minutes later (walking to the S8).
struct DesignSampleView: View {
    let kind: String
    @Environment(TripStore.self) private var trips
    @Environment(PassStore.self) private var passes
    @State private var tripId: String?

    var body: some View {
        NavigationStack {
            if kind == "stats" {
                PastTripsView()
            } else if kind == "review" {
                let sample = DesignSamples.statistics()
                YearReviewView(review: YearReview.make(sample.log, lost: sample.lost,
                                                       year: Calendar.current.component(.year, from: Date()))) {}
            } else if kind == "route-gap" {
                ItineraryDetailView(itinerary: DesignSamples.carinthia, fromName: "Zuhause", toName: "Villach")
            } else if kind.hasPrefix("route") {
                ItineraryDetailView(itinerary: DesignSamples.itinerary, fromName: "Zuhause", toName: "Flughafen München")
            } else if let tripId {
                SavedTripView(tripId: tripId)
            } else {
                ProgressView()
            }
        }
        .task {
            if kind == "stats" {
                let sample = DesignSamples.statistics()
                trips.showSampleStatistics(log: sample.log, lost: sample.lost)
                return
            }
            guard kind.hasPrefix("live"), tripId == nil else { return }
            // Phases of the live trip (Ink & Dot 2.0 screenshots): walking to the U6 (`live-board`), on the U6
            // (`live`), on the walk across Marienplatz to the S8 (`live-change`), the U6 gone (`live-missed`).
            let shift: TimeInterval? = kind == "live-missed" ? -240 : kind == "live-board" ? 300 : kind == "live-change" ? -600 : nil
            let it = shift.map { DesignSampleTrip.itinerary(DesignSampleTrip.munich, base: Date().addingTimeInterval($0)) }
                ?? DesignSamples.itinerary
            let saved = trips.save(it, from: "Zuhause", to: "Flughafen München")
            trips.update(saved.id, with: it)
            _ = trips.start(saved.id)
            if kind == "live-undated-ticket" {
                for pass in passes.passes { passes.remove(pass.id) }
                passes.insert(TicketPass(id: "demo-undated-climate", title: "DEMO KlimaTicket — no dates", category: .subscription))
            }
            tripId = saved.id
        }
    }
}
extension LostTime.Ride {
    /// A line for sample statistics.
    init(mode: String, name: String, color: String) {
        self.mode = mode; routeColor = color; routeTextColor = "FFFFFF"; routeShortName = name; displayName = name
        routeLongName = nil; routeId = nil; tripShortName = nil; agency = nil; trip = nil
    }
}
#endif

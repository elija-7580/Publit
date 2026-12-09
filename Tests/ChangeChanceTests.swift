import XCTest
@testable import Publit

/// Change chances (SmartRouting.chance, the rule of thumb).
final class ChangeChanceTests: XCTestCase {
    private let t0 = 1_791_360_000.0   // Wednesday 7 Oct 2026, 10:00 in Vienna (stops carry that zone)

    private func leg(_ mode: String, from: String, to: String, start: Int, end: Int, delay: Int = 0, realTime: Bool = false,
                     route: String? = "de-T_R1", trip: String? = nil, fromTrack: String? = nil, toTrack: String? = nil,
                     toScheduledTrack: String? = nil, cancelled: Bool = false) throws -> Leg {
        func iso(_ m: Int, _ d: Int = 0) -> String { DateParsing.format(Date(timeIntervalSince1970: t0 + Double(m) * 60 + Double(d))) }
        func opt(_ k: String, _ v: String?) -> String { v.map { ",\"\(k)\":\"\($0)\"" } ?? "" }
        let json = """
        {"mode":"\(mode)","from":{"name":"\(from)","stopId":"de-T_\(from)","lat":48,"lon":11,"tz":"Europe/Vienna"\(opt("track", fromTrack))\(opt("scheduledTrack", fromTrack))},
         "to":{"name":"\(to)","stopId":"de-T_\(to)","lat":48,"lon":11,"tz":"Europe/Vienna"\(opt("track", toTrack))\(opt("scheduledTrack", toScheduledTrack ?? toTrack))},
         "duration":\((end - start) * 60),"startTime":"\(iso(start, delay))","endTime":"\(iso(end, delay))",
         "scheduledStartTime":"\(iso(start))","scheduledEndTime":"\(iso(end))","cancelled":\(cancelled),
         "realTime":\(realTime)\(opt("routeId", route)),"tripId":"\(trip ?? "\(mode)-\(from)-\(start)")","legGeometry":{"points":"","precision":6,"length":0}}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    private func change(_ a: Leg, _ b: Leg, walk: TransferWalk = TransferWalk(plannedSeconds: 120)) -> (chance: Double, source: SmartRouting.Change.Source) {
        SmartRouting.chance(incoming: a, outgoing: b, walk: walk, at: Date(timeIntervalSince1970: t0 - 7200))
    }

    /// Without measured delays (they came from publit.eu) every change is the rule of thumb, an estimate.
    func testEveryChanceIsAnEstimate() throws {
        let feeder = try leg("REGIONAL_RAIL", from: "A", to: "B", start: 0, end: 30)
        let tight = change(feeder, try leg("BUS", from: "B", to: "C", start: 33, end: 50, route: "de-T_R2"))
        let loose = change(feeder, try leg("BUS", from: "B", to: "C", start: 45, end: 50, route: "de-T_R3"))
        XCTAssertEqual(tight.source, .estimate)
        XCTAssertEqual(loose.source, .estimate)
        XCTAssertLessThan(tight.chance, loose.chance)
    }

    func testTimeWindows() {
        let utc = TimeZone(identifier: "UTC")!
        func d(_ day: Int, _ h: Int) -> Date { Date(timeIntervalSince1970: 1_794_787_200 + Double(day * 86400 + h * 3600)) } // Mon 16 Nov 2026 00:00 UTC
        XCTAssertEqual(TripLearning.timeWindow(d(0, 7), timeZone: utc), "p")
        XCTAssertEqual(TripLearning.timeWindow(d(0, 12), timeZone: utc), "w")
        XCTAssertEqual(TripLearning.timeWindow(d(5, 12), timeZone: utc), "e")
        XCTAssertEqual(TripLearning.timeWindow(d(5, 23), timeZone: utc), "n")
    }

    func testPlatformChangeAndLiftsMakeItHarder() throws {
        let feeder = try leg("REGIONAL_RAIL", from: "A", to: "B", start: 0, end: 30, toTrack: "5", toScheduledTrack: "2")
        let same = try leg("REGIONAL_RAIL", from: "A", to: "B", start: 0, end: 30, toTrack: "2")
        let next = try leg("BUS", from: "B", to: "C", start: 34, end: 50, route: "de-T_R2")
        let moved = TransferWalk(incoming: feeder, walks: [], outgoing: next)
        XCTAssertTrue(moved.platformChanged)
        XCTAssertFalse(moved.stationChange)
        XCTAssertLessThan(change(feeder, next, walk: moved).chance, change(same, next, walk: TransferWalk(incoming: same, walks: [], outgoing: next)).chance)
        let plain = TransferWalk(plannedSeconds: 120)
        var lifts = plain; lifts.elevators = 2; lifts.levels = 3; lifts.bigStation = true
        XCTAssertGreaterThan(WalkModel.prior.expectedSeconds(lifts), WalkModel.prior.expectedSeconds(plain) + 60)
    }

    func testThroughRunCancellationAndFallback() throws {
        let a = try leg("REGIONAL_RAIL", from: "A", to: "B", start: 0, end: 30, trip: "T1")
        let b = try leg("REGIONAL_RAIL", from: "B", to: "C", start: 31, end: 50, trip: "T1")
        XCTAssertEqual(change(a, b).source, .throughRun)
        XCTAssertEqual(change(a, b).chance, 1)
        let gone = try leg("BUS", from: "B", to: "C", start: 40, end: 50, route: "de-T_R2", cancelled: true)
        XCTAssertLessThan(change(a, gone).chance, 0.05)
        // The rule of thumb, marked as estimate: 4 min minus the 2 min walk and what the walk model adds.
        let x = try leg("TRAM", from: "A", to: "B", start: 0, end: 10, route: "at-X_1")
        let y = try leg("TRAM", from: "B", to: "C", start: 14, end: 20, route: "at-X_2")
        let est = change(x, y)
        XCTAssertEqual(est.source, .estimate)
        let walk = TransferWalk(plannedSeconds: 120)
        let extras = (WalkModel.prior.expectedSeconds(walk) - WalkModel.prior.factor * 120) / 60
        XCTAssertEqual(est.chance, SmartRouting.chance(spareMinutes: 2 - extras, walkSeconds: 120, incoming: x), accuracy: 0.0001)
    }
}

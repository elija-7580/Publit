// SPDX-License-Identifier: AGPL-3.0-only
// SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
import XCTest
@testable import Publit

/// Proactive rerouting (#446): why to look, where from, which way, and the cooldown.
final class RerouteTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_797_000_000)
    private func at(_ min: Double) -> Date { t0.addingTimeInterval(min * 60) }

    private func place(_ name: String, _ id: String, lat: Double, arr: Double? = nil, late: Double = 0) -> String {
        let a = arr.map { ",\"arrival\":\"\(DateParsing.format(at($0 + late)))\",\"scheduledArrival\":\"\(DateParsing.format(at($0)))\"" } ?? ""
        return "{\"name\":\"\(name)\",\"stopId\":\"\(id)\",\"lat\":\(lat),\"lon\":16.3\(a)}"
    }

    private func ride(_ line: String, trip: String, from: (String, String, Double), to: (String, String, Double),
                      dep: Double, arr: Double, late: Double = 0, stops: [(String, String, Double, Double)] = [],
                      cancelled: Bool = false) throws -> Leg {
        func iso(_ m: Double) -> String { DateParsing.format(at(m)) }
        let inter = stops.map { place($0.0, $0.1, lat: $0.2, arr: $0.3, late: late) }.joined(separator: ",")
        let json = """
        {"mode":"SUBWAY","from":\(place(from.0, from.1, lat: from.2)),"to":\(place(to.0, to.1, lat: to.2)),
         "duration":\(Int((arr - dep) * 60)),"startTime":"\(iso(dep + late))","endTime":"\(iso(arr + late))",
         "scheduledStartTime":"\(iso(dep))","scheduledEndTime":"\(iso(arr))","realTime":true,"routeShortName":"\(line)",
         "tripId":"\(trip)","cancelled":\(cancelled),"intermediateStops":[\(inter)],"legGeometry":{"points":"","precision":6,"length":0}}
        """
        return try TransitousClient.makeDecoder().decode(Leg.self, from: Data(json.utf8))
    }

    private func trip(_ id: String, _ legs: [Leg]) -> Itinerary {
        Itinerary(id: id, duration: Int(legs.last!.endTime.timeIntervalSince(legs[0].startTime)), startTime: legs[0].startTime,
                  endTime: legs.last!.endTime, transfers: max(0, legs.count - 1), legs: legs)
    }

    private let a = ("A", "a", 48.20), b = ("B", "b", 48.21), c = ("C", "c", 48.22), m = ("M", "m", 48.215), z = ("Z", "z", 48.30)

    func testLateTripIsAReasonAndOnTimeIsNot() throws {
        let onTime = trip("1", [try ride("U1", trip: "t1", from: a, to: z, dep: 0, arr: 30)])
        XCTAssertNil(Reroute.reason(onTime, changes: [], now: at(5)))
        let late = trip("2", [try ride("U1", trip: "t1", from: a, to: z, dep: 0, arr: 30, late: 7)])
        XCTAssertEqual(Reroute.reason(late, changes: [], now: at(5))?.0, .late(minutes: 7))
        XCTAssertNil(Reroute.reason(late, changes: [], now: at(40)), "arrived: nothing to do")
        let gone = trip("3", [try ride("U1", trip: "t1", from: a, to: z, dep: 10, arr: 30, cancelled: true)])
        XCTAssertEqual(Reroute.reason(gone, changes: [], now: at(0))?.0, .cancelled(stop: "A"))
    }

    func testShakyChangeSearchesFromTheChangeStopAndStopsBefore() throws {
        let feeder = try ride("U1", trip: "t1", from: a, to: b, dep: 0, arr: 20, late: 4, stops: [("M1", "m1", 48.205, 8), ("M2", "m2", 48.207, 12), ("M3", "m3", 48.209, 16)])
        let next = try ride("S2", trip: "t2", from: b, to: z, dep: 22, arr: 40)
        let change = SmartRouting.Change(stopName: "B", incoming: feeder, outgoing: next, outgoingIndex: 1, walkSeconds: 60,
                                         spareMinutes: -3, chance: 0.2)
        let it = trip("1", [feeder, next])
        let r = Reroute.reason(it, changes: [change], now: at(5))
        XCTAssertEqual(r?.0, .atRisk(stop: "B"))
        let origins = Reroute.origins(it, problem: change, here: nil, now: at(5))
        XCTAssertEqual(origins.first?.name, "B")
        XCTAssertEqual(origins.first?.time, at(24 + 2), "live arrival plus the way to another platform")
        XCTAssertEqual(origins.filter(\.getOff).map(\.name), ["M1", "M2"], "the next stop and one halfway")
    }

    func testPickTakesTheEarliestWayThatIsNotTheFailingRide() throws {
        let feeder = try ride("U1", trip: "t1", from: a, to: b, dep: 0, arr: 20)
        let planned = try ride("S2", trip: "t2", from: b, to: z, dep: 22, arr: 40)
        let current = trip("cur", [feeder, planned])
        let atB = Reroute.Origin(name: "B", lat: 48.21, lon: 16.3, stopId: "b", time: at(22))
        let atM = Reroute.Origin(name: "M", lat: 48.215, lon: 16.3, stopId: "m", time: at(12), getOff: true)
        let same = trip("x", [try ride("S2", trip: "t2", from: b, to: z, dep: 22, arr: 40)])
        let slow = trip("y", [try ride("S3", trip: "t3", from: b, to: z, dep: 25, arr: 50)])
        let viaM = trip("w", [try ride("17", trip: "t4", from: m, to: z, dep: 14, arr: 44)])
        let gone = trip("v", [try ride("S4", trip: "t5", from: b, to: z, dep: 23, arr: 35, cancelled: true)])
        let p = Reroute.pick([(atB, [same, slow, gone]), (atM, [viaM])], current: current, reason: .atRisk(stop: "B"),
                             avoid: planned, now: at(5))
        XCTAssertEqual(p?.option.id, "w", "the failing S2 and the cancelled S4 are out; getting off at M arrives first")
        XCTAssertTrue(p?.origin.getOff == true)

        // A late trip: only a way that saves at least 3 minutes.
        let lateCurrent = trip("cur2", [try ride("U1", trip: "t1", from: a, to: z, dep: 0, arr: 30, late: 8)])
        let saves2 = trip("s2", [try ride("U2", trip: "t6", from: b, to: z, dep: 10, arr: 36)])
        XCTAssertNil(Reroute.pick([(atB.with(time: at(8)), [saves2])], current: lateCurrent, reason: .late(minutes: 8), avoid: nil, now: at(5)))
        let saves5 = trip("s5", [try ride("U2", trip: "t6", from: b, to: z, dep: 10, arr: 33)])
        XCTAssertEqual(Reroute.pick([(atB.with(time: at(8)), [saves2, saves5])], current: lateCurrent, reason: .late(minutes: 8), avoid: nil, now: at(5))?.option.id, "s5")
    }

    func testCooldown() {
        XCTAssertTrue(Reroute.shouldOffer(arrival: at(40), key: "k", memory: nil, now: at(0)))
        let m = Reroute.Memory(arrival: at(40), at: at(0), key: "k")
        XCTAssertFalse(Reroute.shouldOffer(arrival: at(40), key: "k", memory: m, now: at(20)), "the same way never twice")
        XCTAssertFalse(Reroute.shouldOffer(arrival: at(38), key: "k2", memory: m, now: at(5)), "a bit better, too soon")
        XCTAssertTrue(Reroute.shouldOffer(arrival: at(34), key: "k2", memory: m, now: at(5)), "clearly better")
        XCTAssertTrue(Reroute.shouldOffer(arrival: at(41), key: "k2", memory: m, now: at(11)), "another way after 10 minutes")
        var d = m
        d.dismissedAt = at(1)
        XCTAssertFalse(Reroute.shouldOffer(arrival: at(30), key: "k2", memory: d, now: at(10)), "quiet after Keep my trip")
        XCTAssertFalse(Reroute.shouldOffer(arrival: at(38), key: "k2", memory: d, now: at(20)), "after the quiet time only clearly better")
        XCTAssertTrue(Reroute.shouldOffer(arrival: at(34), key: "k2", memory: d, now: at(20)))
    }
}

private extension Reroute.Origin {
    func with(time: Date) -> Self { var o = self; o.time = time; return o }
}
